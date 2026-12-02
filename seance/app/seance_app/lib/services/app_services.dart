import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ghost_keystore/app_lock.dart';
import 'package:ghost_keystore/device_authenticator.dart'
    show LocalDeviceAuthenticator;
import 'package:path_provider/path_provider.dart';
import 'package:seance_core/catalog.dart'
    show
        ConflictAwareHostKeyStore,
        FileVaultStore,
        HostKeyConflict,
        PersistentLocalRecordStore,
        StagedVaultRekey,
        SyncAccountScope,
        VaultRecovery,
        VaultRekeyJournal,
        VaultRekeyOutcome;
import 'package:seance_core/seance_core.dart';

import 'atomic_file.dart';
import 'app_lock_vault.dart';
import 'app_settings.dart';
import 'assistant_settings_sync.dart';
import 'command_stats.dart';
import 'external_file_opener.dart';
import 'file_stores.dart';
import 'identity_bookmarks.dart';
import 'inbox_stores.dart';
import 'local_shell_service.dart';
import 'macos_sandbox.dart';
import 'managed_remote_file_store.dart';
import 'pin_verdicts.dart';
import 'sandbox_migration.dart';
import 'secrets_recovery.dart';
import 'secure_master_key.dart';

/// A "reference, don't store" identity file couldn't be read at connect time.
/// [toString] is the user-facing connection-failure message, so it names the
/// resolved path (after `~` expansion) and, when the macOS sandbox denied the
/// read, says how to get a readable key instead of surfacing a bare EPERM.
class IdentityFileException implements Exception {
  final String path;
  final FileSystemException cause;
  // Injectable so the hint branch is unit-testable off-macOS (CI runs Linux).
  final bool isMacOS;

  /// Whether the sandbox is actually in force. Séance ships unsandboxed on
  /// macOS, where an EPERM is ordinary filesystem permissions and the sandbox
  /// advice below would send the user to fix something that isn't wrong.
  final bool isSandboxed;

  IdentityFileException(
    this.path,
    this.cause, {
    bool? isMacOS,
    bool? isSandboxed,
  }) : isMacOS = isMacOS ?? Platform.isMacOS,
       isSandboxed =
           isSandboxed ?? macOsSandboxed(isMacOS: isMacOS ?? Platform.isMacOS);

  @override
  String toString() {
    final os = cause.osError?.message;
    final detail = (os == null || os.isEmpty) ? cause.message : os;
    // errno 1 = EPERM. Only worth blaming the sandbox when there is one:
    // Séance ships unsandboxed on macOS, so this is normally ordinary
    // filesystem permissions and the advice below would be a wild goose
    // chase. Inside a sandbox the entitlement covered only files physically
    // under ~/.ssh, so it also fired for a ~/.ssh entry that was a symlink
    // elsewhere (the resolved path is what was checked) — which is why the
    // wording has to fit that case too.
    final sandboxHint = isMacOS && isSandboxed && cause.osError?.errorCode == 1
        ? ' The macOS sandbox lets Séance read keys only from ~/.ssh or '
              'files granted via Browse… — store the key in ~/.ssh as a real '
              'file (a symlink to another folder won\'t open), re-pick it with '
              'Browse…, or paste it into the server settings instead of '
              'referencing a file.'
        : '';
    return 'Could not read identity file $path — $detail.$sandboxHint';
  }
}

/// A vault without its key: the OS keystore was unavailable at bootstrap, so
/// no key exists this session. Reads and writes fail with a clear message
/// instead of decrypting with a wrong key (which would look like corruption)
/// or fabricating an ephemeral one (which would silently orphan anything saved
/// now on the next launch). Deleting stays legal — it needs no key.
class LockedSecretVault extends SecretVault {
  LockedSecretVault(VaultStore store) : super(store, const <int>[]);

  @override
  Future<Secret?> getSecret(String id) async =>
      throw const VaultLockedException();

  /// Throws too, rather than inheriting the "unreadable reads as absent" base.
  /// Nothing here is damaged — there is no key to try — and a caller that took
  /// the silent null would read a locked vault as an empty one and overwrite
  /// the entries it cannot currently see.
  @override
  Future<Secret?> readableSecret(String id) async =>
      throw const VaultLockedException();

  @override
  Future<void> putSecret(Secret secret) async =>
      throw const VaultLockedException();

  @override
  Future<void> putSecrets(Iterable<Secret> secrets) async =>
      throw const VaultLockedException();
}

/// The line the device-authentication prompt shows. Séance is English
/// only, so it is a constant rather than a catalog lookup.
const String _appLockReason = 'Authenticate to access Séance saved secrets.';

/// Wires together the seance_core services with the app's file-backed stores
/// and the OS keystore. Created once at startup.
class AppServices {
  final ConfigStore configStore;
  final SnippetStore snippetStore;

  /// Durable record of deletions awaiting sync (see [TombstoneStore]). Without
  /// it a deletion made before the durable mirror was staged could be lost
  /// before reaching the server.
  final TombstoneStore tombstoneStore;
  // Mutable so sync enrolment can re-key the vault to the shared encryption key.
  SecretVault vault;

  /// Crash recovery for [_rekeyVault]. This is the same object as
  /// [SecretVault.store] behind [vault]; it is held separately because
  /// surviving a crash is a property of the file-backed store, not something
  /// every [VaultStore] can offer.
  final VaultRekeyJournal _rekeyJournal;
  final ConflictAwareHostKeyStore hostKeyStore;
  final TofuVerifier tofu;
  final ProbeService probe;
  final MasterKeyManager masterKeys;
  final AppLock appLock;
  final SettingsStore settingsStore;
  final CommandStatsStore commandStatsStore;
  final CommandStats commandStats;
  final ManagedRemoteFileStore managedRemoteFiles;
  final IdentityFileBookmarks identityBookmarks;

  /// The command inbox's connected apps (keys in [vault]), handled statuses
  /// and this device's copy of the server queue. See docs/INBOX.md.
  final InboxAppStore inboxApps;
  final InboxStatusStore inboxStatuses;
  InboxCacheStore get inboxCache => _inboxCache;
  InboxCacheStore _inboxCache;
  final IdentityAuditLog identityAudit;
  final LocalShellService localShell;

  final String _syncRecordsPath;
  final File _inboxCacheFile;
  PersistentLocalRecordStore? _syncRecords;
  SyncAccountScope? _syncScope;

  /// Null while the vault is locked (keystore unavailable at bootstrap — see
  /// [LockedSecretVault] and [unlockVaultFromKeystore]).
  List<int>? vaultKey;
  AppSettings settings;

  /// Whether the last [runSync] adopted a pulled assistant configuration. The
  /// chat provider is built once per configuration version, so a new model or
  /// key only takes effect if somebody rebuilds it.
  ///
  /// True from the end of a round that adopted until the start of the next
  /// one, which resets it first thing. Code that needs a particular round's
  /// answer must use [runSync]'s `onAssistantSettingsChanged` callback: it is
  /// invoked before the serialized account operation is released, whereas a
  /// reader of this compatibility getter can see a following round's reset.
  ///
  /// Raised in a `finally`, so a round that applied the record and *then*
  /// failed still reports the adoption — which is the case it was put there
  /// for.
  /// Read-only to everything but [runSync], which owns both writes. The
  /// field was public and settable, and its whole correctness argument is
  /// about *when* it is written relative to the round — so a second writer
  /// anywhere would not fail to compile, would not fail a test, and would
  /// cost an adopted provider its rebuild in exactly the silent way this
  /// flag exists to prevent.
  bool get assistantSettingsChanged => _assistantSettingsChanged;

  /// The pulled host keys the last sync round that applied anything held
  /// back because they disagree with this device's pins (Séance #56). A
  /// round that failed before applying keeps the previous list.
  List<HostKeyConflict> get pinConflicts => _pinConflicts;
  List<HostKeyConflict> _pinConflicts = const [];

  late final _pinVerdicts = SettingsPinVerdictStore(
    settings: () => settings,
    save: saveSettings,
  );
  late final _pinResolver = PulledPinResolver(
    hostKeys: hostKeyStore,
    verdicts: _pinVerdicts,
  );

  /// Keeps this device's pin ([keepLocal]) or trusts the pulled key, then
  /// drops the conflict from [pinConflicts]; a stale one is dropped too, and
  /// the next round raises whatever is left. Queued behind a running round,
  /// so a choice never races the apply that might be re-deriving it.
  Future<PulledPinResolution> resolvePinConflict(
    HostKeyConflict conflict, {
    required bool keepLocal,
    SyncLocalRunner? runLocal,
  }) => _serializeSyncOperation(
    () => _runSyncLocal(runLocal, () async {
      final resolution = keepLocal
          ? await _pinResolver.keepLocal(conflict)
          : await _pinResolver.acceptPulled(conflict);
      _pinConflicts = [
        for (final other in _pinConflicts)
          if (other.locator != conflict.locator) other,
      ];
      return resolution;
    }),
  );
  bool _assistantSettingsChanged = false;

  AppServices._({
    required this.configStore,
    required this.snippetStore,
    required this.tombstoneStore,
    required this.vault,
    required this.hostKeyStore,
    required this.tofu,
    required this.probe,
    required this.masterKeys,
    required this.appLock,
    required this.settingsStore,
    required this.commandStatsStore,
    required this.commandStats,
    required this.managedRemoteFiles,
    required this.identityBookmarks,
    required this.inboxApps,
    required this.inboxStatuses,
    required InboxCacheStore inboxCache,
    required String syncRecordsPath,
    required File inboxCacheFile,
    required this.identityAudit,
    required this.localShell,
    required this.vaultKey,
    required this.settings,
    required this._rekeyJournal,
  }) : // Keep the constructor's internal parameter names readable at its
       // single bootstrap call site.
       // ignore: prefer_initializing_formals
       _inboxCache = inboxCache,
       // ignore: prefer_initializing_formals
       _syncRecordsPath = syncRecordsPath,
       // ignore: prefer_initializing_formals
       _inboxCacheFile = inboxCacheFile;

  /// [masterKeyManager] is for tests that need the OS keystore to misbehave
  /// (a locked keyring refusing the re-key's install, say); production passes
  /// nothing and gets the real one.
  static Future<AppServices> initialize({
    @visibleForTesting MasterKeyManager? masterKeyManager,
    @visibleForTesting DeviceAuthenticator? deviceAuthenticator,
    @visibleForTesting Duration Function()? appLockElapsed,
  }) async {
    final dir = await getApplicationSupportDirectory();
    String p(String name) => '${dir.path}/$name';

    // Before anything reads or creates a store: an install made by a
    // sandboxed build keeps its data inside a container this build no longer
    // looks in. Running first means the stores below open the migrated files
    // rather than creating empty ones beside them.
    //
    // A failure here ends startup. Everything below this line writes — the
    // deviceId mint alone creates settings.json — and any one of those writes
    // makes the next launch see a directory in use and skip the migration for
    // good. Carrying on would therefore convert a recoverable failure into
    // permanent stranding, while showing the user an app that looks wiped.
    final migration = SandboxMigration.forSupportDirectory(dir);
    if (migration != null) {
      final outcome = await migration.run();
      if (outcome == SandboxMigrationOutcome.failed) {
        throw SandboxMigrationFailure(
          migration.legacySupport,
          migration.error ?? 'unknown error',
        );
      }
    }

    final vaultFile = File(p('vault.json'));
    final settingsStore = SettingsStore(File(p('settings.json')));
    final settings = await settingsStore.load();
    final appLock = AppLock(
      authenticator:
          deviceAuthenticator ??
          LocalDeviceAuthenticator(reason: () => _appLockReason),
      mode: settings.appLock,
      elapsed: appLockElapsed,
    );
    await appLock.refreshAvailability();
    final masterKeys = masterKeyManager ?? MasterKeyManager();
    masterKeys.protectCredentialReads(appLock);
    // May be null when the OS keystore is locked or unavailable (locked login
    // keyring on auto-login systems, no Secret Service daemon on minimal
    // desktops): the app then starts with a locked vault — secrets unreadable
    // and unwritable with a clear error, retry offered in the UI — instead of
    // crashing before the shell exists.
    //
    // A keystore that *answers* but holds no key while a vault already sits on
    // disk is the other refusal: minting a fresh key over it would strand
    // every saved secret, so probeKeystore throws rather than guess.
    // Locked launches defer both keystore access and journal settlement.
    // Cancelling device auth must leave startup and vault recovery retryable.
    var vaultKey = settings.appLock == AppLockMode.on
        ? null
        : await masterKeys.probeKeystore(
            hasExistingVault: await _holdsSecrets(vaultFile),
          );

    final configStore = FileConfigStore(File(p('servers.json')));
    final snippetStore = FileSnippetStore(File(p('snippets.json')));
    final tombstoneStore = FileTombstoneStore(File(p('deleted_records.json')));
    final vaultStore = FileVaultStore(vaultFile);
    final hostKeyStore = FileHostKeyStore(File(p('known_hosts.json')));
    final commandStatsStore = CommandStatsStore(File(p('command_stats.json')));
    final managedRemoteFiles = ManagedRemoteFileStore(
      indexFile: File(p('managed_remote_files.json')),
      checkoutRoot: Directory(p('sftp-checkouts')),
    );
    var settingsChanged = false;
    if (settings.deviceId.isEmpty) {
      settings.deviceId = uuidV4();
      settingsChanged = true;
    }
    if ((Platform.isAndroid || Platform.isIOS) &&
        settings.editorRegistry.defaultEditorId ==
            EditorRegistry.systemDefaultId) {
      settings.editorRegistry.defaultEditorId = EditorRegistry.builtInId;
      settingsChanged = true;
    }
    if (settingsChanged) await settingsStore.save(settings);

    // A re-key stages both vault generations before it changes the OS
    // keystore, so a process that died between the two left them disagreeing.
    // Settle that against the key the keystore actually holds, before anything
    // can read a secret. A settle that fails starts the vault locked, which
    // the retry affordance already covers, rather than opening it on a
    // generation this key cannot read.
    final probed = vaultKey;
    if (probed != null) {
      try {
        await _settleRekey(vaultStore.settleRekey(probed));
      } catch (error, stackTrace) {
        developer.log(
          'Could not settle a pending vault re-key; starting with a locked '
          'vault so the next unlock can try again',
          name: 'seance.app',
          level: 1000,
          error: error,
          stackTrace: stackTrace,
        );
        vaultKey = null;
      }
    }

    late final AppServices services;
    services = AppServices._(
      configStore: configStore,
      snippetStore: snippetStore,
      tombstoneStore: tombstoneStore,
      vault: vaultKey == null
          ? LockedSecretVault(vaultStore)
          : SecretVault(vaultStore, vaultKey),
      hostKeyStore: hostKeyStore,
      tofu: TofuVerifier(hostKeyStore),
      probe: ProbeService(),
      masterKeys: masterKeys,
      appLock: appLock,
      settingsStore: settingsStore,
      commandStatsStore: commandStatsStore,
      commandStats: await commandStatsStore.load(),
      managedRemoteFiles: managedRemoteFiles,
      identityBookmarks: IdentityFileBookmarks(),
      inboxApps: FileInboxAppStore(
        File(p('inbox_apps.json')),
        () => services.vault,
      ),
      inboxStatuses: FileInboxStatusStore(File(p('inbox_statuses.json'))),
      inboxCache: InMemoryInboxCacheStore(),
      syncRecordsPath: p('sync_records.json'),
      inboxCacheFile: File(p('inbox_cache.json')),
      identityAudit: IdentityAuditLog(
        File(p('identity_reads.jsonl')),
        rewriteOwnerOnly: writeOwnerOnlyAtomically,
      ),
      localShell: LocalShellService(),
      vaultKey: vaultKey,
      settings: settings,
      rekeyJournal: vaultStore,
    );
    services.vault = services._credentialVault(
      AppLockVaultStore(vaultStore, appLock),
      vaultKey,
    );
    final syncScope = services._configuredSyncScope();
    if (syncScope != null) {
      await services._activateSyncStores(syncScope, adoptLegacy: true);
    }
    return services;
  }

  SecretVault _credentialVault(VaultStore store, List<int>? key) {
    if (key == null && settings.appLock == AppLockMode.off) {
      return LockedSecretVault(store);
    }
    return AppLockSecretVault(
      store,
      key ?? const <int>[],
      appLock,
      _resolveCredentialVault,
    );
  }

  Future<SecretVault> _resolveCredentialVault() async {
    await appLock.requireUnlocked();
    if (vaultKey == null) await unlockVaultFromKeystore();
    final key = vaultKey;
    if (key == null) throw const VaultLockedException();
    return SecretVault(vault.store, key);
  }

  /// The mutation queue owns this transition; a rejected auth writes nothing.
  Future<void> setAppLock(AppLockMode mode) async {
    await appLock.changeMode(
      mode,
      persist: () async {
        final previous = settings.appLock;
        settings.appLock = mode;
        try {
          await saveSettings();
        } catch (_) {
          settings.appLock = previous;
          rethrow;
        }
      },
    );
    vault = _credentialVault(vault.store, vaultKey);
  }

  Future<bool>? _vaultUnlock;

  /// Re-probe the OS keystore and, if it's back, unlock the vault in place
  /// (existing references to [vault] keep working — the key is swapped into a
  /// fresh instance). Returns whether the vault has a key afterwards.
  Future<bool> unlockVaultFromKeystore() async {
    final pending = _vaultUnlock;
    if (pending != null) return pending;

    // Share the probe too: two first reads must not mint competing keys.
    final started = _unlockVaultFromKeystore();
    _vaultUnlock = started;
    try {
      return await started;
    } finally {
      _vaultUnlock = null;
    }
  }

  Future<bool> _unlockVaultFromKeystore() async {
    await appLock.requireUnlocked();
    if (vaultKey != null) return true;
    // The vault file a retry must not mint a key over, when it is a real
    // file. A keystore that is back but answers "no key" while a vault sits
    // on disk is the same refusal startup enforces; surfacing it as "still
    // locked" is the honest answer a retry can give.
    final journal = _rekeyJournal;
    final vaultFile = journal is FileVaultStore ? journal.file : null;
    final List<int>? key;
    try {
      key = await masterKeys.probeKeystore(
        hasExistingVault: vaultFile != null && await _holdsSecrets(vaultFile),
      );
    } on MasterKeyUnavailableException catch (error) {
      // Distinguish a missing key from a temporarily unavailable keystore.
      // Retrying after key restoration remains valid.
      developer.log(
        'Refused a replacement key for an existing vault: $error',
        name: 'seance.app',
      );
      return false;
    }
    if (key == null) return false;
    await appLock.requireUnlocked();
    // A keystore that is back is also the first chance to finish a re-key the
    // last run left staged, and it has to happen before the key is adopted:
    // the generation the vault opens with has to be the one this key seals.
    try {
      await _settleRekey(_rekeyJournal.settleRekey(key));
    } catch (error, stackTrace) {
      developer.log(
        'Could not settle a pending vault re-key; the vault stays locked and '
        'the next unlock tries again',
        name: 'seance.app',
        level: 1000,
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
    vault = _credentialVault(vault.store, key);
    vaultKey = key;
    return true;
  }

  /// The outcome of [settling], a staged re-key settled against the key the
  /// OS keystore holds.
  ///
  /// A discarded journal is the outcome worth logging: the vault survives, but
  /// a staged generation was dropped because no key on offer opened it, and
  /// nothing else would explain the credentials that went with it.
  static Future<VaultRekeyOutcome> _settleRekey(
    Future<VaultRekeyOutcome> settling,
  ) async {
    final outcome = await settling;
    if (outcome == VaultRekeyOutcome.discarded) {
      developer.log(
        'A staged vault re-key matched neither generation the OS keyring '
        'could open; the journal was moved aside and the stored vault kept',
        name: 'seance.app',
        level: 1000,
      );
    }
    return outcome;
  }

  /// Whether [file] is a vault that actually holds something. An absent or
  /// empty vault is a first run; an unreadable one is treated as holding
  /// secrets, because the safe reading of "cannot tell" is "do not overwrite".
  /// A file that parses into a shape no vault can be — a list, a scalar —
  /// reads the same way: only a well-formed object can prove it is empty.
  /// Zero-length or whitespace-only files remain unrecognized. Atomic vault
  /// writes produce valid JSON; do not mint over foreign or corrupt states.
  ///
  /// The app's own entries ([isReservedVaultId]) are not secrets: a vault
  /// holding only the recovery wrap key has nothing a fresh key would
  /// strand, and counting it would turn a lost keystore entry, which a new
  /// key heals, into a vault that refuses every key forever.
  static Future<bool> _holdsSecrets(File file) async {
    if (!await file.exists()) return false;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return true;
      return decoded.keys.any((id) => id is! String || !isReservedVaultId(id));
    } catch (_) {
      return true;
    }
  }

  /// True when the settings file could not be parsed at startup and was moved
  /// aside. The UI surfaces this once, because a silent reset of the sync
  /// account, provider configuration and editor registry is not something the
  /// user should be left to discover on their own.
  bool get settingsWereRecovered => settingsStore.recoveredFromCorruptFile;

  Future<void> saveSettings() => settingsStore.save(settings);

  Future<void> saveCommandStats() => commandStatsStore.save(commandStats);

  /// Whether sync enrolment has happened on this device.
  /// The bearer token check in [runSync] is the authoritative gate; this is the
  /// cheap synchronous check the auto-sync scheduler uses.
  bool get isSyncConfigured => _configuredSyncScope() != null;

  SyncAccountScope? _configuredSyncScope() {
    final baseUrl = settings.syncBaseUrl;
    final username = settings.syncUsername;
    if (baseUrl == null ||
        baseUrl.trim().isEmpty ||
        username == null ||
        username.trim().isEmpty) {
      return null;
    }
    return SyncAccountScope(
      baseUrl: HttpSyncClient.normalizeBaseUrl(baseUrl),
      username: username,
    );
  }

  Future<void> _activateSyncStores(
    SyncAccountScope scope, {
    bool adoptLegacy = false,
    bool resetExisting = false,
  }) async {
    final records = PersistentLocalRecordStore(
      path: _syncRecordsPath,
      scope: scope,
      adoptLegacy: adoptLegacy,
      resetExisting: resetExisting,
    );
    final inbox = FileInboxCacheStore(
      _inboxCacheFile,
      scope: scope,
      resetExisting: resetExisting,
    );
    await records.initialize();
    await inbox.initialize();
    _syncRecords = records;
    _inboxCache = inbox;
    _syncScope = scope;
  }

  Future<SyncAccountScope> _requireSyncStores() async {
    final scope = _configuredSyncScope();
    if (scope == null) throw StateError('Sync is not set up');
    if (_syncScope != scope || _syncRecords == null) {
      // A setting changed outside enrollment (tests, recovery, or an older
      // build). Never claim an unscoped legacy file for that newly observed
      // account; only startup with a durable configured account may adopt it.
      await _activateSyncStores(scope);
    }
    return scope;
  }

  /// Re-key the vault to [newKey], the shared key sync enrolment derives from
  /// the encryption passphrase, so the OS keystore and the vault file agree on
  /// it afterwards.
  ///
  /// Both stores have to change and no operation spans them; the staged
  /// journal is what makes the gap between them survivable, including a crash
  /// (see [VaultRekeyJournal]). Staging re-seals every stored entry rather
  /// than only the ones current configs reference, because it rewrites the
  /// whole map anyway, so an orphan credential keeps opening instead of
  /// quietly retiring with the key nothing holds any more.
  Future<void> _rekeyVault(List<int> newKey) async {
    await appLock.requireUnlocked();
    if (vaultKey == null) await unlockVaultFromKeystore();
    // An attempt that could not get a verdict out of the keyring left its
    // journal staged rather than guess, and staging a second one over it is
    // refused. This is the retry, and the keyring may be back by now: settle
    // first, so the affordance the previous attempt counted on actually
    // exists. A no-op when nothing is staged.
    await _adoptInstalledKey();
    final currentKey = vaultKey;
    // Staging reads every entry to re-seal it, which a locked vault cannot do.
    // Enrolment waits for the keyring rather than stage a generation built
    // from a vault it could not read.
    if (currentKey == null) throw const VaultLockedException();
    await appLock.requireUnlocked();
    // Until this re-key settles or is released, another settle in this
    // process (an unlock retry) leaves the journal alone.
    final staged = await _rekeyJournal.stageRekey(
      currentKey: currentKey,
      newKey: newKey,
    );
    try {
      try {
        // The keystore is the only place the new key survives a restart, and
        // it can refuse outright: a locked keyring throws here, which is why
        // the rest of this class treats that as a state to recover from
        // rather than a crash. Nothing needs rolling back if it does: staging
        // left the vault file on the generation the installed key still
        // opens.
        await masterKeys.setKeystoreKey(newKey);
      } catch (_) {
        await _adoptInstalledKey(staged);
        rethrow;
      }
      await _settleRekey(staged.settle(newKey));
    } finally {
      staged.release();
    }
    vault = _credentialVault(vault.store, newKey);
    vaultKey = newKey;
  }

  /// Drive a vault re-key directly.
  ///
  /// Enrolment reaches [_rekeyVault] through [registerSync]/[loginSync], which
  /// need a live sync server; what this has to get right is the order of the
  /// two local stores it changes, which no server is party to.
  @visibleForTesting
  Future<void> rekeyVaultForTesting(List<int> newKey) => _rekeyVault(newKey);

  /// The CRED-05 operations over the credential vault's blob store. This
  /// class keeps the app-lock gate, the locked-vault checks and the sync
  /// serialization; the store-level work is seance_core's [VaultRecovery],
  /// shared with the sibling apps.
  VaultRecovery get _recovery => VaultRecovery(vault.store);

  /// Whether this device has a recovery code an export can use (CRED-05).
  ///
  /// With the vault locked, whether the entry exists, which is all anyone
  /// can tell. Unlocked, whether it also opens: an entry sealed under a key
  /// the vault no longer holds (a lost keystore healed with a fresh key)
  /// belongs to a code that exports nothing any more.
  Future<bool> recoveryConfigured() async {
    await appLock.requireUnlocked();
    if (vaultKey == null) await unlockVaultFromKeystore();
    return _recovery.configured(vaultKey);
  }

  /// A new recovery code, formatted, to be shown once. Nothing is stored
  /// until [saveRecoveryCode]: a code the user never confirmed writing down
  /// must not replace one they did.
  String newRecoveryCode() => _recovery.newCode();

  /// Keeps what an export needs of [code] (never the code itself), replacing
  /// an earlier one; exports made with that one still open with it.
  /// Serialized with enrolment, whose re-key re-seals the entry.
  Future<void> saveRecoveryCode(String code, {SyncLocalRunner? runLocal}) =>
      _serializeSyncOperation(
        () => _runSyncLocal(runLocal, () async {
          await _resolveCredentialVault();
          final key = vaultKey;
          if (key == null) throw const VaultLockedException();
          await _recovery.saveCode(code, vaultKey: key);
        }),
      );

  /// The vault, encrypted, as an export the recovery code opens anywhere.
  Future<Uint8List> exportSecrets({SyncLocalRunner? runLocal}) =>
      _serializeSyncOperation(
        () => _runSyncLocal(runLocal, () => appLock.read(_exportSecrets)),
      );

  Future<Uint8List> _exportSecrets() async {
    await _resolveCredentialVault();
    final key = vaultKey;
    if (key == null) throw const VaultLockedException();
    return _recovery.exportSecrets(vaultKey: key);
  }

  /// Opens [export] with [code] and merges its credentials into this
  /// device's vault, re-sealed under this device's key, in one write.
  ///
  /// Nothing is written unless the export opens: a wrong code or an
  /// altered file throws [SecretsExportException] with the vault as it
  /// was. A credential this device holds but cannot read counts as absent
  /// and is replaced; one it can read follows [policy].
  Future<SecretsRestoreSummary> restoreSecrets(
    Uint8List export,
    String code, {
    required RestoreConflictPolicy policy,
    SyncLocalRunner? runLocal,
  }) => _serializeSyncOperation(
    () => _runSyncLocal(runLocal, () async {
      await _resolveCredentialVault();
      if (vaultKey == null) throw const VaultLockedException();
      return _recovery.restoreSecrets(vault, export, code, policy: policy);
    }),
  );

  /// Settle the staged re-key against the key the OS keystore really holds,
  /// and adopt it — after a failed install, and at the head of a retry.
  ///
  /// Reads the keystore back rather than assuming the throw meant nothing
  /// landed: a write that stores the value and then fails on the way out is
  /// the case this exists for. [MasterKeyManager.readKeystoreKey], never
  /// `probeKeystore`, because that one invents a key when it finds none and a
  /// key neither generation matches is the one thing this must not install.
  ///
  /// Settles nothing unless the keystore can actually testify. A null read is
  /// ambiguous — "holds none" and "locked, cannot answer" are the same answer
  /// here — and settling on a guess is how this reopens the window it closes:
  /// picking the old key finalizes the vault on that generation and clears the
  /// journal, so a keyring that *had* committed the new key is left holding
  /// one nothing on disk matches, with the other generation gone. Returning
  /// instead costs nothing, because staging never wrote `vault.json`: the
  /// stored vault and this session stay on the key that still opens it, and
  /// the journal survives for the next launch to settle against whichever key
  /// the keystore turns out to hold.
  ///
  /// Only an adopted outcome changes the key this session reads with, because
  /// only that one moved the stored vault to the generation [installed] opens.
  /// A discarded journal leaves the stored vault where it was, and so does a
  /// journal that was never staged, so taking the key in either case would
  /// wedge a session that can still read through the one it has.
  ///
  /// Only the caller's keystore error is worth reporting, so a failure here is
  /// logged and swallowed; it leaves the journal on disk, which is exactly
  /// what the next launch settles from.
  ///
  /// [staged] is the re-key this process staged and still owns, which only
  /// its own settle resolves; without one, this settles whatever journal an
  /// earlier attempt left.
  Future<void> _adoptInstalledKey([StagedVaultRekey? staged]) async {
    try {
      final installed = await masterKeys.readKeystoreKey();
      if (installed == null) return;
      final settling =
          staged?.settle(installed) ?? _rekeyJournal.settleRekey(installed);
      if (await _settleRekey(settling) != VaultRekeyOutcome.adopted) {
        return;
      }
      vault = _credentialVault(vault.store, installed);
      vaultKey = installed;
    } catch (error, stackTrace) {
      developer.log(
        'Vault re-key could not be settled after the OS keyring refused the '
        'new key; the staged journal stays for the next launch',
        name: 'seance.app',
        level: 1000,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<({List<int> authVerifier, List<int> vaultKey})> _deriveSyncKeys({
    required String password,
    required String encryptionPassphrase,
    required List<int> salt,
    required Argon2Params params,
  }) async {
    final authKeys = await VaultCrypto.deriveKeys(
      passphrase: password,
      salt: salt,
      params: params,
    );
    // Existing accounts used one passphrase for both purposes. Reusing that
    // derivation preserves their keys and avoids a second expensive KDF run.
    if (password == encryptionPassphrase) {
      return (authVerifier: authKeys.authVerifier, vaultKey: authKeys.vaultKey);
    }
    final encryptionKeys = await VaultCrypto.deriveKeys(
      passphrase: encryptionPassphrase,
      salt: salt,
      params: params,
    );
    return (
      authVerifier: authKeys.authVerifier,
      vaultKey: encryptionKeys.vaultKey,
    );
  }

  Future<void> _syncOperationTail = Future<void>.value();

  /// Enrollment changes the vault key and account together. A round already
  /// running must finish first, and a queued round must see the final account
  /// or the disconnected state left by a failed enrollment.
  Future<T> _serializeSyncOperation<T>(Future<T> Function() operation) {
    final result = _syncOperationTail.then((_) => operation());
    _syncOperationTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<T> _runSyncLocal<T>(
    SyncLocalRunner? runLocal,
    Future<T> Function() operation,
  ) => runLocal == null ? operation() : runLocal(operation);

  Future<T> _directSyncLocal<T>(Future<T> Function() operation) => operation();

  /// Publish an authenticated account only once its key and token are durable.
  /// A failed local step leaves sync disconnected; sign in to finish enrolling
  /// the account already accepted by the server. Clearing the old endpoint
  /// first also prevents a restart from using an old account with a newly
  /// installed account's vault key.
  Future<void> _completeSyncEnrollment({
    required String baseUrl,
    required String username,
    required String token,
    required List<int> key,
    required int recordEnvelopeFloor,
  }) async {
    if (recordEnvelopeFloor < kLegacyRecordEnvelopeVersion ||
        recordEnvelopeFloor > kCurrentRecordEnvelopeVersion) {
      throw FormatException(
        'Unsupported record envelope floor $recordEnvelopeFloor',
      );
    }
    final previousUrl = settings.syncBaseUrl;
    final previousUsername = settings.syncUsername;
    settings.syncBaseUrl = null;
    settings.syncUsername = null;
    try {
      await saveSettings();
    } catch (_) {
      // Nothing else changed yet, so retaining the previous account is safe.
      settings.syncBaseUrl = previousUrl;
      settings.syncUsername = previousUsername;
      rethrow;
    }

    await _rekeyVault(key);
    await masterKeys.putApiKey(syncTokenKeyName, token);
    await _activateSyncStores(
      SyncAccountScope(
        baseUrl: HttpSyncClient.normalizeBaseUrl(baseUrl),
        username: username,
      ),
      resetExisting: true,
    );
    await _syncRecords!.observeRecordEnvelopeFloor(recordEnvelopeFloor);
    settings.syncBaseUrl = baseUrl;
    settings.syncUsername = username;
    try {
      await saveSettings();
    } catch (_) {
      // The last durable endpoint is absent. Keep the live state absent too,
      // so another settings save cannot activate an enrollment reported failed.
      settings.syncBaseUrl = null;
      settings.syncUsername = null;
      rethrow;
    }
  }

  /// Whether this device holds sync records the server has not accepted
  /// yet: changes a sign-out would leave on this device only.
  Future<bool> hasUnsentSyncRecords() async {
    final records = _syncRecords;
    if (records == null) return false;
    return (await records.dirtyRecords()).isNotEmpty;
  }

  /// Sign this device out of the sync account: forget its session token,
  /// address and name, and close the account's sync state, as on a device
  /// that never enrolled. Servers, snippets, the vault and its key stay on
  /// this device, and the account keeps what it holds; signing in again
  /// enrolls like a new device. Queued behind a running account operation,
  /// like enrollment.
  ///
  /// All or nothing: the token goes first, so a keystore that refuses
  /// leaves everything as it was, and a settings write that fails puts the
  /// token back.
  Future<void> signOutSync({SyncLocalRunner? runLocal}) =>
      _serializeSyncOperation(
        () => _runSyncLocal(runLocal, () async {
          final token = await masterKeys.getApiKey(syncTokenKeyName);
          try {
            await masterKeys.deleteApiKey(syncTokenKeyName);
          } on KeystoreException {
            throw StateError(
              'Sign-out did not finish: the OS keyring did not remove the '
              'sync session (${masterKeys.lastKeystoreError ?? 'no details'}). '
              'This device is still signed in. Unlock the keyring and try '
              'again.',
            );
          }
          final previousUrl = settings.syncBaseUrl;
          final previousUsername = settings.syncUsername;
          settings.syncBaseUrl = null;
          settings.syncUsername = null;
          try {
            await saveSettings();
          } catch (_) {
            settings.syncBaseUrl = previousUrl;
            settings.syncUsername = previousUsername;
            if (token != null) {
              try {
                await masterKeys.putApiKey(syncTokenKeyName, token);
              } on KeystoreException catch (error, stackTrace) {
                // The settings write is why the sign-out failed, so that is
                // what the caller hears. Without its session the device
                // asks for a sign-in again at the next round.
                developer.log(
                  'The sync session could not be restored after a failed '
                  'sign-out',
                  name: 'seance.app',
                  level: 1000,
                  error: error,
                  stackTrace: stackTrace,
                );
              }
            }
            rethrow;
          }
          _syncRecords = null;
          _syncScope = null;
          _inboxCache = InMemoryInboxCacheStore();
          _pinConflicts = const [];
        }),
      );

  /// Create a sync account and adopt its separately protected vault key.
  Future<void> registerSync({
    required String baseUrl,
    required String username,
    required String password,
    required String encryptionPassphrase,
    SyncLocalRunner? runLocal,
  }) => _serializeSyncOperation(() async {
    final salt = secureRandomBytes(16);
    final keys = await _deriveSyncKeys(
      password: password,
      encryptionPassphrase: encryptionPassphrase,
      salt: salt,
      params: const Argon2Params(),
    );
    await _withSyncClient(baseUrl, (client) async {
      final registered = await client.register(
        RegisterRequest(
          username: username,
          authVerifier: base64.encode(keys.authVerifier),
          argonSalt: base64.encode(salt),
          argonParams: const Argon2Params(),
          vaultKeyCheck: await VaultKeyCheck.create(
            keys.vaultKey,
            username: username,
          ),
        ),
      );
      await VaultKeyCheck.verify(
        keys.vaultKey,
        registered.vaultKeyCheck ?? '',
        username: username,
      );
      await _runSyncLocal(
        runLocal,
        () => _completeSyncEnrollment(
          baseUrl: baseUrl,
          username: username,
          token: client.token!,
          key: keys.vaultKey,
          recordEnvelopeFloor: registered.recordEnvelopeFloor,
        ),
      );
    });
  });

  /// Enrol this device against an existing account and adopt its vault key.
  Future<void> loginSync({
    required String baseUrl,
    required String username,
    required String password,
    required String encryptionPassphrase,
    SyncLocalRunner? runLocal,
  }) => _serializeSyncOperation(() async {
    final sameEnrollment =
        settings.syncUsername == username &&
        settings.syncBaseUrl != null &&
        HttpSyncClient.normalizeBaseUrl(settings.syncBaseUrl!) ==
            HttpSyncClient.normalizeBaseUrl(baseUrl);
    final trustedExistingKey = sameEnrollment && vaultKey != null
        ? List<int>.of(vaultKey!)
        : null;
    return _withSyncClient(baseUrl, (client) async {
      final pre = await client.prelogin(username);
      // Refuse a KDF downgrade: the Argon2 parameters come from the server, so a
      // malicious/compromised one could return weak factors to make the vault key
      // cheap to brute-force. Never derive with anything weaker than the minimum.
      if (!pre.argonParams.meetsMinimum(Argon2Params.minimum)) {
        throw StateError(
          'The sync server returned weaker password-hashing parameters than '
          'Séance accepts — refusing to derive your key (possible downgrade '
          'attack).',
        );
      }
      final keys = await _deriveSyncKeys(
        password: password,
        encryptionPassphrase: encryptionPassphrase,
        salt: base64.decode(pre.argonSalt),
        params: pre.argonParams,
      );
      final login = await client.login(
        LoginRequest(
          username: username,
          authVerifier: base64.encode(keys.authVerifier),
        ),
      );
      if (sameEnrollment) {
        await _requireSyncStores();
        await _syncRecords!.observeRecordEnvelopeFloor(
          login.recordEnvelopeFloor,
        );
      }
      var recordEnvelopeFloor = login.recordEnvelopeFloor;
      final keyCheck = login.vaultKeyCheck;
      if (keyCheck != null) {
        try {
          await VaultKeyCheck.verify(
            keys.vaultKey,
            keyCheck,
            username: username,
          );
        } catch (_) {
          throw StateError(
            'The vault encryption passphrase could not decrypt this account. '
            'Check it and try again.',
          );
        }
      }
      // Authentication cannot prove that the separate encryption passphrase is
      // correct. Verify it against one remote payload before changing the local
      // vault or persisting enrollment, so a typo cannot overwrite synced data.
      if (keyCheck == null) {
        final remote = await client.pull(since: 0);
        if (remote.recordEnvelopeFloor < recordEnvelopeFloor) {
          throw RecordEnvelopeFloorDowngradeException(
            observed: recordEnvelopeFloor,
            advertised: remote.recordEnvelopeFloor,
          );
        }
        recordEnvelopeFloor = remote.recordEnvelopeFloor;
        var verified = false;
        for (final record in remote.records) {
          if (record.deleted || record.blob.isEmpty) continue;
          try {
            final codec = RecordCodec(keys.vaultKey);
            if (record.envelopeVersion == kLegacyRecordEnvelopeVersion) {
              // A v1 payload authenticates only kind and data. That is enough
              // to prove the vault key during enrollment, but never enough to
              // merge its public id or conflict tuple into local state.
              await codec.decryptLegacyForMigration(record);
            } else {
              await codec.decrypt(record);
            }
          } catch (_) {
            throw StateError(
              'The vault encryption passphrase could not decrypt this account. '
              'Check it and try again.',
            );
          }
          verified = true;
          break;
        }
        if (!verified) {
          if (trustedExistingKey != null) {
            if (!_sameBytes(trustedExistingKey, keys.vaultKey)) {
              throw StateError(
                'The vault encryption passphrase does not match this '
                'device’s existing enrollment.',
              );
            }
            final proposed = await VaultKeyCheck.create(
              trustedExistingKey,
              username: username,
            );
            final stored = await client.initializeVaultKeyCheck(proposed);
            await VaultKeyCheck.verify(
              trustedExistingKey,
              stored,
              username: username,
            );
          } else {
            throw StateError(
              'This empty legacy account or account containing only deleted '
              'records has no vault key check. Sign in '
              'from an already enrolled device to initialize it, or '
              'recreate the empty account.',
            );
          }
        }
      }
      await _runSyncLocal(
        runLocal,
        () => _completeSyncEnrollment(
          baseUrl: baseUrl,
          username: username,
          token: client.token!,
          key: keys.vaultKey,
          recordEnvelopeFloor: recordEnvelopeFloor,
        ),
      );
    });
  });

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }

  /// Run one synchronization round against the configured server.
  Future<SyncOutcome> runSync({
    SyncLocalRunner? runLocal,
    void Function(bool changed)? onAssistantSettingsChanged,
    void Function()? onAssistantSettingsApplied,
  }) => _serializeSyncOperation(
    () => _runSync(
      runLocal: runLocal ?? _directSyncLocal,
      onAssistantSettingsChanged: onAssistantSettingsChanged,
      onAssistantSettingsApplied: onAssistantSettingsApplied,
    ),
  );

  Future<SyncOutcome> _runSync({
    required SyncLocalRunner runLocal,
    void Function(bool changed)? onAssistantSettingsChanged,
    void Function()? onAssistantSettingsApplied,
  }) async {
    // First statement, above every guard. The guards below all throw today,
    // so nothing can read a stale answer — but placing the reset after them
    // means that stays true only while they keep throwing, and a guard that
    // is one day changed to return a failure outcome would hand the caller
    // the previous round's "adopted" answer with nothing to show for it.
    _assistantSettingsChanged = false;
    String? baseUrl;
    String? token;
    AssistantSettingsSync? assistant;
    SyncCoordinator? coordinator;
    var reportedApplications = 0;
    Future<T> trackLocal<T>(Future<T> Function() phase) => runLocal(() async {
      try {
        return await phase();
      } finally {
        final count = assistant?.applicationCount ?? 0;
        while (reportedApplications < count) {
          reportedApplications++;
          onAssistantSettingsApplied?.call();
        }
      }
    });
    try {
      await runLocal(() async {
        final configuredScope = _configuredSyncScope();
        final configuredBaseUrl = configuredScope?.baseUrl;
        final configuredToken = await masterKeys.getApiKey(syncTokenKeyName);
        if (configuredBaseUrl == null || configuredToken == null) {
          // A configured account that suddenly reads as "not set up" means the
          // keystore (which holds the token) is down — say that, not "set up sync".
          if (configuredBaseUrl != null &&
              masterKeys.keystoreStatus == KeystoreStatus.unavailable) {
            throw StateError(
              'Sync is configured, but the OS keyring is locked or unavailable '
              '(${masterKeys.lastKeystoreError ?? 'no details'}) — the sync token '
              'and the vault key live there. Unlock the keyring and sync again.',
            );
          }
          throw StateError('Sync is not set up');
        }
        baseUrl = configuredBaseUrl;
        token = configuredToken;
        await _requireSyncStores();
        // The keystore answered for the token; the vault key may still be missing
        // if the keystore was down at bootstrap — retry it now.
        if (vaultKey == null) await unlockVaultFromKeystore();
        final key = vaultKey;
        if (key == null) {
          throw StateError(
            'The vault is locked: the OS keyring is unavailable '
            '(${masterKeys.lastKeystoreError ?? 'no details'}). Unlock the keyring '
            'and sync again.',
          );
        }
        // Null unless opted in, which is what makes the assistant record neither
        // pushed nor applied on a device that has not asked for it.
        assistant = settings.syncAssistant
            ? AssistantSettingsSync(
                settings: settings,
                masterKeys: masterKeys,
                saveSettings: saveSettings,
              )
            : null;
        coordinator = SyncCoordinator(
          configStore: configStore,
          hostKeyStore: hostKeyStore,
          pinVerdicts: _pinVerdicts,
          snippetStore: snippetStore,
          assistantStore: assistant,
          codec: RecordCodec(key),
          local: _syncRecords!,
          deviceId: settings.deviceId,
          syncSecrets: settings.syncSecrets,
          secretVault: settings.syncSecrets ? vault : null,
          tombstoneStore: tombstoneStore,
          inboxAppStore: inboxApps,
          inboxStatusStore: inboxStatuses,
        );
      });
      final activeCoordinator = coordinator!;
      final outcome = await _withSyncClient(baseUrl!, (client) {
        client.token = token!;
        return activeCoordinator.runStaged(client, runLocal: trackLocal);
      });
      await runLocal(() async {
        _pinConflicts = activeCoordinator.pinConflicts;
      });
      return outcome;
    } on SyncRecordsRefused {
      // Thrown after everything else was applied.
      await runLocal(() async {
        _pinConflicts = coordinator!.pinConflicts;
      });
      rethrow;
    } on Object {
      // A push can fail after the pull applied and held keys back; those
      // conflicts still need the user. A round that failed before it held
      // anything back keeps the previous list.
      if (coordinator?.pinConflicts.isNotEmpty ?? false) {
        await runLocal(() async {
          _pinConflicts = coordinator!.pinConflicts;
        });
      }
      rethrow;
    } finally {
      // In a `finally`, because a round can apply the assistant record and
      // *then* fail — the pull happens first, and a push after it can still
      // throw. Assigned only on success, that adoption was invisible: the
      // failed round skipped `reloadLlmProvider`, and the next successful
      // round found the settings already adopted, so the fingerprint matched,
      // `applied` was false again, and the chat provider kept answering with
      // the old model and key until some unrelated edit happened to rebuild
      // it.
      await runLocal(() async {
        _assistantSettingsChanged = (assistant?.applicationCount ?? 0) > 0;
        try {
          onAssistantSettingsChanged?.call(_assistantSettingsChanged);
        } catch (error, stackTrace) {
          developer.log(
            'The sync adoption callback failed',
            name: 'seance.app',
            level: 1000,
            error: error,
            stackTrace: stackTrace,
          );
        }
      });
    }
  }

  /// Run [action] against the inbox with this account's session. Throws
  /// [StateError] when sync is not set up or the vault is locked, the same
  /// conditions [runSync] refuses on: the inbox rides the sync account, and
  /// app keys live in the vault.
  ///
  /// Local store phases use [runLocal]; inbox HTTP runs outside that queue.
  /// Account serialization is acquired first, preserving the shared lock order.
  Future<T> withInbox<T>(
    Future<T> Function(InboxService inbox) action, {
    SyncLocalRunner? runLocal,
  }) => _serializeSyncOperation(() => _withInbox(action, runLocal: runLocal));

  Future<T> _withInbox<T>(
    Future<T> Function(InboxService inbox) action, {
    SyncLocalRunner? runLocal,
  }) async {
    final connection = await _runSyncLocal(runLocal, () async {
      final scope = _configuredSyncScope();
      final token = await masterKeys.getApiKey(syncTokenKeyName);
      if (scope == null || token == null) {
        throw StateError('Sync is not set up');
      }
      await _requireSyncStores();
      if (vaultKey == null) await unlockVaultFromKeystore();
      if (vaultKey == null) {
        throw StateError(
          'The vault is locked: the OS keyring is unavailable. Unlock the '
          'keyring and try again.',
        );
      }
      return (scope: scope, token: token);
    });
    try {
      return await _withSyncClient(connection.scope.baseUrl, (client) {
        client.token = connection.token;
        return action(
          InboxService(
            api: client,
            apps: inboxApps,
            statuses: inboxStatuses,
            cache: inboxCache,
            localPhaseGate: runLocal ?? _directSyncLocal,
          ),
        );
      });
    } on ApiError catch (error) {
      // A plain 404 (not the server's own `not_found`) is a sync server
      // from before the inbox, which is worth saying in those words.
      if (error.code != _plainNotFound) rethrow;
      throw StateError(
        'The sync server answered "not found" for the command inbox. It is '
        'probably from before the inbox: update it (on the server: '
        './update.sh) and try again. If it is up to date, check what is in '
        'front of it (a reverse proxy) for the /v1/apps and /v1/inbox paths.',
      );
    }
  }

  /// Keep connections alive through response/persistence work, including errors.
  Future<T> _withSyncClient<T>(
    String baseUrl,
    Future<T> Function(HttpSyncClient client) action,
  ) async {
    final client = HttpSyncClient(
      baseUrl: baseUrl,
      deviceId: settings.deviceId,
      deviceName: 'Seance on ${Platform.operatingSystem}',
    );
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  /// Resolve connection credentials for [config] from the vault / on-disk key.
  ///
  /// The `draft…` arguments are the server editor's own fields, for testing a
  /// connection before saving. Material typed into the form is not in the
  /// vault yet, so resolving from storage alone would quietly test the *old*
  /// credential — or an empty one for a server being added. The editor also
  /// passes explicit keep, replace, or clear intent, plus the equivalent
  /// passphrase intent for a private key. Test and Save therefore resolve the
  /// same choice without assigning two meanings to an empty field. Null
  /// intent retains the older blank-field rules for callers that have not yet
  /// adopted the explicit editor model.
  ///
  /// Precedence, since it is not obvious from the branches: a configured
  /// [ServerConfig.identityFilePath] wins over [draftPrivateKey]. The editor
  /// cannot produce both — it sets the path only while the key is referenced
  /// from disk, and passes the draft PEM as null in exactly that case — so
  /// the order is unreachable from there today, and a caller that populates
  /// both is asking to test the file.
  ///
  /// [draftIdentityBookmark] plays the same role for a Browse…-picked identity
  /// file: its macOS security-scoped grant is keyed by server id and is not
  /// written to settings until save, so without it a key outside `~/.ssh`
  /// would fall back to the raw path and fail with EPERM.
  ///
  /// Saved private-key passphrases have separate slots for a pasted PEM and a
  /// referenced file. The latter is bound to its exact path; changing the
  /// source requires an explicit passphrase choice rather than silently
  /// applying the old file's passphrase to the new one.
  ///
  /// The decision table lives in the shared [CredentialResolver]; this app
  /// supplies only its vault and identity-file reads ([_AppCredentialSource]).
  Future<SshCredentials> resolveCredentials(
    ServerConfig config, {
    String? draftPassword,
    String? draftPrivateKey,
    String? draftKeyPassphrase,
    IdentityFileBookmark? draftIdentityBookmark,
    CredentialEditAction? draftCredentialAction,
    KeyPassphraseAction? draftPassphraseAction,
  }) => _credentialResolver.resolve(
    config,
    draft: CredentialDraft(
      password: draftPassword,
      privateKeyPem: draftPrivateKey,
      keyPassphrase: draftKeyPassphrase,
      identityBookmark: draftIdentityBookmark,
      credentialAction: draftCredentialAction,
      passphraseAction: draftPassphraseAction,
    ),
  );

  late final _credentialResolver = CredentialResolver(
    _AppCredentialSource(this),
  );

  /// Re-probe only for stored material. Typed drafts need no saved-key read.
  Future<Secret?> _readSavedSecret(String ref) async {
    if (vaultKey == null) await unlockVaultFromKeystore();
    return vault.getSecret(ref);
  }

  /// Resolves a saved jump host, optionally with this attempt's passphrase.
  Future<ResolvedSshHost?> resolveJumpHost(
    String id, {
    String? draftKeyPassphrase,
  }) async {
    final config = await configStore.getServer(id);
    if (config == null) return null;
    return ResolvedSshHost(
      config,
      await resolveCredentials(config, draftKeyPassphrase: draftKeyPassphrase),
    );
  }

  /// Read a "reference, don't store" identity file for [config], through the
  /// server's security-scoped bookmark when one exists (a Browse…-picked key
  /// outside ~/.ssh is only readable inside that grant), falling back to the
  /// plain expanded path. Every attempt lands in the audit log; audit failures
  /// never block connecting.
  Future<String> _readIdentityFile(
    ServerConfig config, {
    IdentityFileBookmark? bookmarkOverride,
  }) => appLock.read(
    () => _readIdentityFileNow(config, bookmarkOverride: bookmarkOverride),
  );

  Future<String> _readIdentityFileNow(
    ServerConfig config, {
    IdentityFileBookmark? bookmarkOverride,
  }) async {
    // Dart's File does not expand `~`, but the editor hint invites it.
    var readPath = _expandHome(config.identityFilePath!);
    ResolvedIdentityFile? scoped;
    final saved = settings.identityFileBookmarks[config.id];
    final entry = bookmarkOverride ?? saved;
    // The grant counts only while it was minted for the configured path: a
    // synced edit (say, a key rotation on another device) changes the path
    // without touching this device's bookmark map, and the new path must win
    // over the stale grant to the old file.
    if (entry != null && entry.path == config.identityFilePath) {
      scoped = await identityBookmarks.resolveAndStart(entry.bookmark);
      if (scoped != null) {
        readPath = scoped.path;
        // Only a grant that came *from* settings is refreshed back into
        // them. A draft override of a *newly picked* file is not persisted —
        // that would file a grant under a server that may never exist — but
        // an override that is simply the saved grant passed back in (which is
        // what the editor does for a server it did not re-Browse) may refresh
        // in place, or a stale bookmark would be re-minted on every attempt
        // and never kept.
        //
        // Compared with `==`, which `IdentityFileBookmark` overrides over the
        // path and the bookmark payload, so a grant reconstructed with the
        // same contents still counts — the editor is not obliged to hand back
        // the identical instance. Read once, above, rather than looked up
        // again here.
        final refreshable =
            bookmarkOverride == null || bookmarkOverride == saved;
        if (scoped.refreshedBookmark != null && refreshable) {
          // The stored bookmark went stale (key moved/replaced); persist the
          // re-minted one so the grant keeps surviving relaunches.
          settings.identityFileBookmarks[config.id] = IdentityFileBookmark(
            path: entry.path,
            bookmark: scoped.refreshedBookmark!,
          );
          try {
            await saveSettings();
          } catch (_) {
            // Best-effort: the connect must not fail (nor the live grant go
            // unbalanced) over a settings write; the stale bookmark still
            // resolves on the next attempt.
          }
        }
      }
    }
    try {
      final pem = await File(readPath).readAsString();
      await _auditIdentityRead(
        config,
        readPath,
        viaBookmark: scoped != null,
        ok: true,
      );
      return pem;
    } on FileSystemException catch (e, stackTrace) {
      await _auditIdentityRead(
        config,
        readPath,
        viaBookmark: scoped != null,
        ok: false,
        error: e.toString(),
      );
      // Keep the original I/O stack visible to crash reports/logs.
      Error.throwWithStackTrace(IdentityFileException(readPath, e), stackTrace);
    } finally {
      if (scoped != null) await identityBookmarks.stopAccess(scoped.token);
    }
  }

  Future<void> _auditIdentityRead(
    ServerConfig config,
    String path, {
    required bool viaBookmark,
    required bool ok,
    String? error,
  }) async {
    try {
      await identityAudit.record(
        IdentityReadEvent(
          at: DateTime.now().toUtc().toIso8601String(),
          serverId: config.id,
          serverLabel: config.label,
          path: path,
          viaBookmark: viaBookmark,
          ok: ok,
          error: error,
        ),
      );
    } catch (_) {
      // The audit trail is best-effort; a full disk must not break connecting.
    }
  }

  /// Expand a leading `~` to the user's home directory (Dart's [File] treats it
  /// as a literal path segment, so an identity path like `~/.ssh/id_ed25519`
  /// would otherwise never be found). [expandHomePath] also undoes the macOS
  /// sandbox's container `$HOME`, so `~` means the real home directory.
  static String _expandHome(String path) => expandHomePath(
    path,
    environment: Platform.environment,
    isMacOS: Platform.isMacOS,
  );

  /// Build the configured LLM provider, resolving its API key from the keystore.
  ///
  /// Each call returns a new provider. The caller must close it when it also
  /// implements [ClosableLlmProvider].
  Future<LlmProvider> buildLlmProvider() async {
    final apiKey = settings.llmApiKeyRef.isEmpty
        ? ''
        : (await masterKeys.getApiKey(settings.llmApiKeyRef) ?? '');
    switch (settings.llmKind) {
      case LlmProviderKind.anthropic:
        return AnthropicProvider(
          apiKey: apiKey,
          model: settings.llmModel,
          baseUrl: settings.llmBaseUrl,
        );
      case LlmProviderKind.openaiCompatible:
        return OpenAiCompatibleProvider(
          baseUrl: settings.llmBaseUrl,
          apiKey: apiKey,
          model: settings.llmModel,
        );
    }
  }

  /// A backend the user configured that this launch could not build.
  ///
  /// `CompositeSearch` logs a backend that fails mid-search "because this is
  /// the only record it happened"; one dropped before the search starts leaves
  /// exactly the same symptom — quietly worse results — and deserves the same
  /// record. Never the key or the ref, only which backend and why.
  static void _searchBackendUnavailable(String backend) {
    developer.log(
      '$backend search key unavailable (locked keyring or missing entry); '
      'backend skipped for this session',
      name: searchLoggerName,
      // Warning, like `CompositeSearch`'s record of a backend failing
      // mid-search: the two are halves of one signal, and a filter at
      // warning level should see both. Through the shared constant, which is
      // public so the halves cannot drift — restating the number here was the
      // drift it exists to prevent.
      level: searchWarningLogLevel,
    );
  }

  /// The chat tool's web search: every configured backend, merged.
  ///
  /// Configured means used, rather than a priority order that would quietly
  /// ignore a backend someone took the trouble to set up. Clearing a field is
  /// how you drop one; filling several is how you use them all (see
  /// [CompositeSearch]). Null when nothing is configured, which
  /// is what hides the search tool from the assistant.
  /// The caller owns a non-null result and must close it when it implements
  /// [ClosableSearchProvider].
  Future<SearchProvider?> buildSearchProvider() async {
    // Trimmed, like the key refs below it: a URL that is only whitespace has
    // nothing to resolve against — it would build a `SearxngSearch` whose
    // every request fails, and the only sign would be the mid-search failure
    // log. The settings screen already writes trimmed-or-null; a hand-edited
    // or synced `settings.json` need not.
    final searxngUrl = settings.searxngUrl?.trim() ?? '';
    // Trimmed for the reason the URL above is: these arrive from a
    // hand-edited `settings.json` or over sync, and a padded name addresses no
    // keystore entry. Untrimmed, it passes the emptiness check, misses its
    // lookup, and is reported as a locked keyring — sending the user to debug
    // a keystore that is working.
    final braveRef = settings.braveApiKeyRef?.trim() ?? '';
    String? braveKey;
    if (braveRef.isNotEmpty) {
      // getApiKey answers null on a locked keyring rather than throwing, so a
      // keystore that is down reads as "this backend is not available" and the
      // others still work.
      braveKey = await masterKeys.getApiKey(braveRef);
      if (braveKey == null) {
        _searchBackendUnavailable('Brave');
      }
    }
    final zaiRef = settings.zaiApiKeyRef?.trim() ?? '';
    String? zaiKey;
    if (zaiRef.isNotEmpty) {
      zaiKey = await masterKeys.getApiKey(zaiRef);
      if (zaiKey == null) {
        _searchBackendUnavailable('Z.AI');
      }
    }

    // Resolve every credential before allocating a client. App Lock may
    // reject either read; if it does, there is no partially-built backend to
    // leak while the error returns to the caller.
    final backends = <SearchProvider>[
      if (searxngUrl.isNotEmpty) SearxngSearch(baseUrl: searxngUrl),
      if (braveKey != null) BraveSearch(apiKey: braveKey),
      if (zaiKey != null) ZaiSearch(apiKey: zaiKey),
    ];
    if (backends.isEmpty) return null;
    return backends.length == 1 ? backends.single : CompositeSearch(backends);
  }
}

/// [AppServices]' own reads as the shared resolver's seam: the vault read
/// unlocks from the keystore on demand, and the identity-file read keeps
/// [AppLock], security-scoped bookmarks and the audit log.
final class _AppCredentialSource implements CredentialSource {
  const _AppCredentialSource(this._services);

  final AppServices _services;

  @override
  Future<Secret?> storedSecret(String secretRef) =>
      _services._readSavedSecret(secretRef);

  /// [AppServices.resolveCredentials] builds every draft, so the opaque
  /// bookmark is always an [IdentityFileBookmark] or null.
  @override
  Future<String> identityFile(ServerConfig config, CredentialDraft? draft) =>
      _services._readIdentityFile(
        config,
        bookmarkOverride: draft?.identityBookmark as IdentityFileBookmark?,
      );
}

const String _plainNotFound = 'http_404';
