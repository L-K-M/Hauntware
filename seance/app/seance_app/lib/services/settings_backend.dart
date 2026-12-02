import 'package:flutter/foundation.dart';
import 'package:ghost_keystore/app_lock.dart';
import 'package:planchette_editor/planchette_editor.dart' show EditorLigatures;
import 'package:seance_core/catalog.dart' show HostKeyConflict;
import 'package:seance_core/seance_core.dart';

import '../theme/app_appearance.dart';
import '../theme/theme_palette.dart';
import '../ui/terminal_appearance.dart';
import 'app_settings.dart';
import 'external_file_opener.dart';
import 'local_shell_service.dart';
import 'secrets_recovery.dart';

/// The Settings screen's tabs, in the order the screen shows them. Here
/// rather than beside the screen because the settings window's opener names
/// one across the isolate boundary.
enum SettingsTab { general, appearance, assistant, files, sync, inbox }

/// Everything the Settings screen reads and does, apart from where it runs.
///
/// On a phone or tablet the screen is a route in the app's own isolate and
/// talks to [LocalSettingsBackend] directly. On desktop it is a window of its
/// own, which Flutter runs on a second engine — a second isolate that shares
/// no memory with the app — so there it talks to a proxy that forwards each
/// call to the app's isolate and waits for the answer. Both sides run the
/// same logic, the one in `local_settings_backend.dart`: the proxy only
/// carries the arguments and the result.
///
/// That is why every write is a method rather than an edit to [settings]:
/// the object the window holds is a copy, and the rules each write has to
/// keep (the assistant's adoption guards, the sync switches' rollbacks) need
/// the app's live state to be kept against.
///
/// Notifies whenever [settings], [llmConfigVersion] or [syncStatus] change.
abstract class SettingsBackend implements Listenable {
  /// The settings as of the last change. Read-only: the screen loads its
  /// fields from here and writes through the methods below.
  AppSettings get settings;

  /// [AppState.llmConfigVersion]: bumped by every rebuild of the assistant's
  /// provider, including one caused by a sync round adopting another
  /// device's configuration. The assistant save compares against it.
  int get llmConfigVersion;

  /// The app-wide sync status, which background rounds move too.
  SyncStatus get syncStatus;

  Future<void> setCheckForUpdates(bool enabled);

  AppLockAvailability get appLockAvailability;

  /// Both transitions require device authentication on this app's engine.
  Future<void> setAppLock(AppLockMode mode);

  /// What the local-shell section shows: whether this platform can host a
  /// shell, what it would run, or why it cannot — and, inside the macOS App
  /// Sandbox, that it is confined. Static for the process's life, and the
  /// settings window's engine runs in the same process, so each side reads
  /// the same answer with no link round-trip.
  LocalShellInfo get localShell;

  /// The running build's version as the platform reports it, or null when
  /// it cannot tell. Static for the process's life like [localShell]; the
  /// settings window's engine registers no plugins, so it arrives there in
  /// the snapshot.
  String? get appVersion;

  /// Persists the local-shell opt-in and applies it: off closes every open
  /// local tab, so a hidden row cannot strand live shells.
  Future<void> setLocalShellEnabled(bool enabled);

  /// Persists and applies the Android keep-alive switch. Throws when the
  /// write fails, after putting the in-memory setting back — unless a newer
  /// call has set it meanwhile, which then stands.
  Future<void> setKeepSessionsAlive(bool enabled);

  Future<void> setCommandSuggestions(bool enabled);

  /// Persists the terminal appearance and repaints every live session. A
  /// no-op when nothing changed.
  Future<void> setTerminalAppearance({
    required double fontSize,
    required String fontFamily,
    required TerminalPalette palette,
    required TerminalLigatures ligatures,
  });

  /// Persists the built-in editor's text size and resizes every open
  /// editor. A no-op when nothing changed.
  Future<void> setEditorFontSize(int size);

  /// Persists the built-in editor's family ('' for its default) and
  /// ligatures, and redraws every open editor. A no-op when nothing
  /// changed.
  Future<void> setEditorFont({
    required String fontFamily,
    required EditorLigatures ligatures,
  });

  /// Persists the theme and re-themes the app — and an open settings
  /// window, through its next snapshot. A no-op when nothing changed.
  Future<void> setAppearance(ThemePalette palette, ThemeModePreference mode);

  Future<void> setEditorRegistry(EditorRegistry registry);

  /// The platform's application picker, for adding an external editor. Null
  /// when the user cancels.
  Future<ExternalEditorDefinition?> pickEditor();

  /// Asks the endpoint in [query] which models it offers. Uses the key typed
  /// into the form if there is one, otherwise the stored one.
  Future<List<String>> fetchModels(ModelQuery query);

  Future<AssistantSaveResult> saveAssistant(AssistantDraft draft);

  Future<SyncPrefsResult> setSyncPrefs({
    required bool autoSync,
    required bool syncSecrets,
    required bool syncAssistant,
  });

  /// Registers or logs in to a sync account and schedules periodic sync.
  /// Does not run a round: the screen follows it with [syncNow] so it can
  /// say which step it is on.
  Future<void> enrollSync(SyncEnrollment enrollment);

  Future<SyncCounts> syncNow();

  /// Whether changes made on this device may not have reached the sync
  /// server: what [signOutSync] would leave on this device only.
  Future<bool> syncHasUnsentChanges();

  /// Signs this device out of the sync account. Everything on the device
  /// stays, and so does what the account holds. Throws, changing nothing,
  /// when it could not finish.
  Future<void> signOutSync();

  /// Settles one of [SyncStatus.pinConflicts]: keeps this device's pin
  /// ([keepLocal]) or trusts the pulled key.
  Future<PulledPinResolution> resolvePinConflict(
    HostKeyConflict conflict, {
    required bool keepLocal,
  });

  /// The Inbox tab's state: connected apps and the servers they may target.
  Future<InboxAppsView> inboxApps();

  /// Connects a producer and returns its pairing string, which the screen
  /// shows once.
  Future<String> addInboxApp(InboxAppDraft draft);

  Future<void> updateInboxApp(String appId, InboxAppDraft draft);

  /// Revokes the app's token on the server and its key on every device.
  Future<void> removeInboxApp(String appId);

  /// Whether this device has a recovery code (CRED-05).
  Future<bool> recoveryConfigured();

  /// A new recovery code, formatted, for the screen to show once. Nothing is
  /// stored until [saveRecoveryCode].
  Future<String> newRecoveryCode();

  /// Keeps [code] as this device's recovery code, replacing any earlier one,
  /// once the user has confirmed writing it down.
  Future<void> saveRecoveryCode(String code);

  /// Saves the vault, encrypted, where the user chooses; the save panel runs
  /// in the app's engine. Where it went, or null when the user cancelled.
  Future<String?> exportSecrets();

  /// Asks for an export file, opens it with [code] and merges it per
  /// [policy]; the file panel runs in the app's engine. Null when the user
  /// cancelled. A failure throws, printing the sentence to show.
  Future<SecretsRestoreSummary?> restoreSecrets({
    required String code,
    required RestoreConflictPolicy policy,
  });
}

/// Thrown by a backend whose work failed in the app's isolate, carrying the
/// message the original error printed. Its [toString] is that message, so a
/// screen that shows `'Failed: $e'` reads the same through either backend.
class SettingsBackendException implements Exception {
  const SettingsBackendException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The platform's answer for a local shell, as the Settings switch's section
/// shows it: what would run, or the sentence that says why nothing can.
///
/// Crosses no boundary: a [LocalShellService] computes it from the platform
/// and environment, which the settings window's second engine shares with
/// the app.
@immutable
class LocalShellInfo {
  const LocalShellInfo({
    required this.supported,
    required this.sandboxed,
    required this.shellName,
    required this.unavailableReason,
  });

  LocalShellInfo.of(LocalShellService service)
    : supported = service.supported,
      sandboxed = service.sandboxed,
      shellName = service.shellName,
      unavailableReason = service.unavailableReason;

  /// A local shell can be opened here at all — Linux and macOS today.
  final bool supported;

  /// The shell would run inside the macOS App Sandbox: confined to Séance's
  /// own container, without job control. Said before the switch is flipped,
  /// not after.
  final bool sandboxed;

  /// What would run — `zsh`, `bash` — for the copy under the switch.
  final String shellName;

  /// One sentence saying why this platform has no local shell; empty when
  /// [supported].
  final String unavailableReason;
}

/// The sync status line's inputs.
@immutable
class SyncStatus {
  const SyncStatus({
    this.syncing = false,
    this.lastSyncAt,
    this.lastSyncError,
    this.pinConflicts = const [],
    this.username,
    this.baseUrl,
  });

  /// The account this device is signed in to, or both null.
  final String? username;
  final String? baseUrl;

  /// Whether this device is signed in to a sync account.
  bool get enrolled => username != null && baseUrl != null;

  final bool syncing;
  final DateTime? lastSyncAt;
  final String? lastSyncError;

  /// Pulled host keys held back because they disagree with this device's
  /// pins (Séance #56), each waiting for the user's choice.
  final List<HostKeyConflict> pinConflicts;

  factory SyncStatus.fromJson(Map<String, dynamic> json) => SyncStatus(
    syncing: json['syncing'] == true,
    lastSyncAt: json['lastSyncAt'] is int
        ? DateTime.fromMillisecondsSinceEpoch(json['lastSyncAt'] as int)
        : null,
    lastSyncError: json['lastSyncError'] as String?,
    pinConflicts: [
      for (final conflict in json['pinConflicts'] as List? ?? const [])
        hostKeyConflictFromJson((conflict as Map).cast<String, dynamic>()),
    ],
    username: json['username'] as String?,
    baseUrl: json['baseUrl'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'syncing': syncing,
    if (lastSyncAt != null) 'lastSyncAt': lastSyncAt!.millisecondsSinceEpoch,
    if (lastSyncError != null) 'lastSyncError': lastSyncError,
    if (pinConflicts.isNotEmpty)
      'pinConflicts': [for (final c in pinConflicts) hostKeyConflictToJson(c)],
    'username': ?username,
    'baseUrl': ?baseUrl,
  };
}

/// [HostKeyConflict] across the settings window's link.
Map<String, dynamic> hostKeyConflictToJson(HostKeyConflict conflict) => {
  'locator': conflict.locator,
  'local': conflict.local.toJson(),
  'pulled': conflict.pulled.toJson(),
};

HostKeyConflict hostKeyConflictFromJson(Map<String, dynamic> json) =>
    HostKeyConflict(
      locator: json['locator'] as String,
      local: HostKey.fromJson((json['local'] as Map).cast<String, dynamic>()),
      pulled: HostKey.fromJson((json['pulled'] as Map).cast<String, dynamic>()),
    );

/// The assistant half of the settings, as the screen's fields show it.
@immutable
class AssistantFields {
  const AssistantFields({
    required this.kind,
    required this.baseUrl,
    required this.model,
    required this.searxngUrl,
    required this.zaiEnabled,
    required this.redactionEnabled,
  });

  factory AssistantFields.of(AppSettings s) => AssistantFields(
    kind: s.llmKind,
    baseUrl: s.llmBaseUrl,
    model: s.llmModel,
    searxngUrl: s.searxngUrl ?? '',
    // Only whether it is on — never the key itself, which stays in the OS
    // keystore and is not something a settings screen should be able to show.
    // Trimmed, like `buildSearchProvider` reads it: a hand-edited or synced
    // `settings.json` holding `"   "` would otherwise show the switch on for
    // a backend every search silently skips.
    zaiEnabled: (s.zaiApiKeyRef ?? '').trim().isNotEmpty,
    redactionEnabled: s.redactionEnabled,
  );

  final LlmProviderKind kind;
  final String baseUrl;
  final String model;
  final String searxngUrl;
  final bool zaiEnabled;
  final bool redactionEnabled;

  factory AssistantFields.fromJson(Map<String, dynamic> json) =>
      AssistantFields(
        kind: LlmProviderKind.values.byName(json['kind'] as String),
        baseUrl: json['baseUrl'] as String,
        model: json['model'] as String,
        searxngUrl: json['searxngUrl'] as String,
        zaiEnabled: json['zaiEnabled'] as bool,
        redactionEnabled: json['redactionEnabled'] as bool,
      );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'baseUrl': baseUrl,
    'model': model,
    'searxngUrl': searxngUrl,
    'zaiEnabled': zaiEnabled,
    'redactionEnabled': redactionEnabled,
  };
}

/// What Save sends: the assistant fields as typed, the two write-only key
/// fields, and the configuration version the fields were loaded at.
///
/// Every value is read from the form once, when Save is pressed. The form
/// stays editable while a save is in flight, and each read taken later —
/// the key fields, the provider, the endpoint, the Z.AI switch — was at one
/// point a way for text typed during a slow keystore write to be folded into
/// the save already running, or for two writes of one save to disagree.
@immutable
class AssistantDraft {
  const AssistantDraft({
    required this.fields,
    required this.llmApiKey,
    required this.zaiApiKey,
    required this.versionSeen,
  });

  final AssistantFields fields;

  /// As typed; blank keeps the stored key. The backend trims.
  final String llmApiKey;
  final String zaiApiKey;

  /// [SettingsBackend.llmConfigVersion] when the fields were last loaded.
  final int versionSeen;

  /// Whether either key field holds a key. A key typed into *any* of them
  /// counts even when every other field matched: the keys travel in the
  /// synced record too, under refs that do not change when the value behind
  /// them is rotated, so nothing about a re-entered key moves the
  /// fingerprint. Trimmed, because whitespace is not a key and treating it
  /// as one stamps a write with no edit behind it.
  bool get keyEntered =>
      llmApiKey.trim().isNotEmpty || zaiApiKey.trim().isNotEmpty;

  factory AssistantDraft.fromJson(Map<String, dynamic> json) => AssistantDraft(
    fields: AssistantFields.fromJson(
      (json['fields'] as Map).cast<String, dynamic>(),
    ),
    llmApiKey: json['llmApiKey'] as String,
    zaiApiKey: json['zaiApiKey'] as String,
    versionSeen: json['versionSeen'] as int,
  );

  Map<String, dynamic> toJson() => {
    'fields': fields.toJson(),
    'llmApiKey': llmApiKey,
    'zaiApiKey': zaiApiKey,
    'versionSeen': versionSeen,
  };
}

/// Which key a failed keystore write was for.
enum AssistantKey { llm, zai }

enum AssistantSaveStatus {
  /// Written. The flags on the result say what else happened.
  saved,

  /// Refused before anything was written: another device's configuration was
  /// adopted after the fields were loaded, or during the keystore writes.
  /// The fields must be reloaded from [AssistantSaveResult.current] and the
  /// user asked to save again.
  adoptedBeforeSave,

  /// A key could not be stored, so nothing else was written.
  keystoreFailed,
}

@immutable
class AssistantSaveResult {
  const AssistantSaveResult({
    required this.status,
    required this.current,
    required this.version,
    this.failedKey,
    this.error,
    this.keysStored = false,
    this.publishError,
    this.reloadError,
    this.adoptedMeanwhile = false,
    this.zaiWithoutKey = false,
  });

  final AssistantSaveStatus status;

  /// The assistant settings as configured when the save finished, and the
  /// version they are at. The screen reloads its fields from these rather
  /// than from [SettingsBackend.settings], which in the settings window
  /// arrives separately and may not have caught up yet.
  final AssistantFields current;
  final int version;

  /// For [AssistantSaveStatus.keystoreFailed]: which key, and why.
  final AssistantKey? failedKey;
  final String? error;

  /// The keys in the draft reached the keystore, so the fields holding them
  /// can be cleared — if they still hold what was sent.
  final bool keysStored;

  /// Saved, but publishing to the synced record failed.
  final String? publishError;

  /// Saved, but the chat provider could not be rebuilt, so the assistant in
  /// this process is still the old one.
  final String? reloadError;

  /// Saved, but a sync round adopted another device's configuration during
  /// the save: [current] is that configuration, not this save's.
  final bool adoptedMeanwhile;

  /// Saved with Z.AI on, but no Z.AI key could be read afterwards.
  final bool zaiWithoutKey;

  factory AssistantSaveResult.fromJson(Map<String, dynamic> json) =>
      AssistantSaveResult(
        status: AssistantSaveStatus.values.byName(json['status'] as String),
        current: AssistantFields.fromJson(
          (json['current'] as Map).cast<String, dynamic>(),
        ),
        version: json['version'] as int,
        failedKey: json['failedKey'] == null
            ? null
            : AssistantKey.values.byName(json['failedKey'] as String),
        error: json['error'] as String?,
        keysStored: json['keysStored'] == true,
        publishError: json['publishError'] as String?,
        reloadError: json['reloadError'] as String?,
        adoptedMeanwhile: json['adoptedMeanwhile'] == true,
        zaiWithoutKey: json['zaiWithoutKey'] == true,
      );

  Map<String, dynamic> toJson() => {
    'status': status.name,
    'current': current.toJson(),
    'version': version,
    if (failedKey != null) 'failedKey': failedKey!.name,
    if (error != null) 'error': error,
    'keysStored': keysStored,
    if (publishError != null) 'publishError': publishError,
    if (reloadError != null) 'reloadError': reloadError,
    'adoptedMeanwhile': adoptedMeanwhile,
    'zaiWithoutKey': zaiWithoutKey,
  };
}

/// The three sync switches after a write, which may have rolled some back.
@immutable
class SyncPrefsResult {
  const SyncPrefsResult({
    required this.autoSync,
    required this.syncSecrets,
    required this.syncAssistant,
    required this.current,
    required this.version,
    this.saveError,
    this.assistantSyncError,
    this.adopted = false,
  });

  /// What the switches are now: the values asked for, or the previous ones
  /// where a failure put them back.
  final bool autoSync;
  final bool syncSecrets;
  final bool syncAssistant;

  /// The assistant settings after the write, for [adopted].
  final AssistantFields current;
  final int version;

  /// The write itself failed; all three switches were put back.
  final String? saveError;

  /// Turning assistant sync on could not complete its first round; that
  /// switch was put back.
  final String? assistantSyncError;

  /// Turning assistant sync on adopted the account's configuration, which
  /// replaced this device's: the assistant fields must be reloaded.
  final bool adopted;

  factory SyncPrefsResult.fromJson(Map<String, dynamic> json) =>
      SyncPrefsResult(
        autoSync: json['autoSync'] as bool,
        syncSecrets: json['syncSecrets'] as bool,
        syncAssistant: json['syncAssistant'] as bool,
        current: AssistantFields.fromJson(
          (json['current'] as Map).cast<String, dynamic>(),
        ),
        version: json['version'] as int,
        saveError: json['saveError'] as String?,
        assistantSyncError: json['assistantSyncError'] as String?,
        adopted: json['adopted'] == true,
      );

  Map<String, dynamic> toJson() => {
    'autoSync': autoSync,
    'syncSecrets': syncSecrets,
    'syncAssistant': syncAssistant,
    'current': current.toJson(),
    'version': version,
    if (saveError != null) 'saveError': saveError,
    if (assistantSyncError != null) 'assistantSyncError': assistantSyncError,
    'adopted': adopted,
  };
}

/// "Fetch models": the endpoint as the form has it, and a typed key if any.
@immutable
class ModelQuery {
  const ModelQuery({
    required this.kind,
    required this.baseUrl,
    required this.model,
    required this.typedApiKey,
  });

  final LlmProviderKind kind;
  final String baseUrl;
  final String model;
  final String typedApiKey;

  factory ModelQuery.fromJson(Map<String, dynamic> json) => ModelQuery(
    kind: LlmProviderKind.values.byName(json['kind'] as String),
    baseUrl: json['baseUrl'] as String,
    model: json['model'] as String,
    typedApiKey: json['typedApiKey'] as String,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'baseUrl': baseUrl,
    'model': model,
    'typedApiKey': typedApiKey,
  };
}

/// A validated sync enrolment. The password and passphrase cross to the
/// app's isolate in memory only; neither is persisted by the transfer.
@immutable
class SyncEnrollment {
  const SyncEnrollment({
    required this.mode,
    required this.baseUrl,
    required this.username,
    required this.password,
    required this.encryptionPassphrase,
  });

  final SyncEnrollmentMode mode;
  final String baseUrl;
  final String username;
  final String password;
  final String encryptionPassphrase;

  factory SyncEnrollment.fromJson(Map<String, dynamic> json) => SyncEnrollment(
    mode: SyncEnrollmentMode.values.byName(json['mode'] as String),
    baseUrl: json['baseUrl'] as String,
    username: json['username'] as String,
    password: json['password'] as String,
    encryptionPassphrase: json['encryptionPassphrase'] as String,
  );

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'baseUrl': baseUrl,
    'username': username,
    'password': password,
    'encryptionPassphrase': encryptionPassphrase,
  };
}

/// What a sync round moved.
@immutable
class SyncCounts {
  const SyncCounts({required this.pulled, required this.pushed});

  final int pulled;
  final int pushed;

  factory SyncCounts.fromJson(Map<String, dynamic> json) =>
      SyncCounts(pulled: json['pulled'] as int, pushed: json['pushed'] as int);

  Map<String, dynamic> toJson() => {'pulled': pulled, 'pushed': pushed};
}

/// A server as the Inbox tab's server picker lists it.
@immutable
class InboxServerChoice {
  const InboxServerChoice({required this.id, required this.label});

  final String id;
  final String label;

  factory InboxServerChoice.fromJson(Map<String, dynamic> json) =>
      InboxServerChoice(
        id: json['id'] as String,
        label: json['label'] as String,
      );

  Map<String, dynamic> toJson() => {'id': id, 'label': label};
}

/// One connected app, without its key: the screen never needs it.
@immutable
class InboxAppSummary {
  const InboxAppSummary({
    required this.id,
    required this.name,
    required this.allowedServerIds,
    required this.refused,
  });

  final String id;
  final String name;

  /// Empty means any server.
  final List<String> allowedServerIds;

  /// Items from this app that could not be opened or validated.
  final int refused;

  factory InboxAppSummary.fromJson(Map<String, dynamic> json) =>
      InboxAppSummary(
        id: json['id'] as String,
        name: json['name'] as String,
        allowedServerIds: (json['servers'] as List).cast<String>(),
        refused: json['refused'] as int,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'servers': allowedServerIds,
    'refused': refused,
  };
}

@immutable
class InboxAppsView {
  const InboxAppsView({
    required this.syncConfigured,
    required this.apps,
    required this.servers,
  });

  /// The inbox rides the sync account; without one there is nothing to add.
  final bool syncConfigured;
  final List<InboxAppSummary> apps;
  final List<InboxServerChoice> servers;

  factory InboxAppsView.fromJson(Map<String, dynamic> json) => InboxAppsView(
    syncConfigured: json['syncConfigured'] == true,
    apps: [
      for (final a in json['apps'] as List)
        InboxAppSummary.fromJson((a as Map).cast()),
    ],
    servers: [
      for (final s in json['servers'] as List)
        InboxServerChoice.fromJson((s as Map).cast()),
    ],
  );

  Map<String, dynamic> toJson() => {
    'syncConfigured': syncConfigured,
    'apps': [for (final a in apps) a.toJson()],
    'servers': [for (final s in servers) s.toJson()],
  };
}

/// What the add and edit forms send.
@immutable
class InboxAppDraft {
  const InboxAppDraft({required this.name, required this.allowedServerIds});

  final String name;
  final List<String> allowedServerIds;

  factory InboxAppDraft.fromJson(Map<String, dynamic> json) => InboxAppDraft(
    name: json['name'] as String,
    allowedServerIds: (json['servers'] as List).cast<String>(),
  );

  Map<String, dynamic> toJson() => {'name': name, 'servers': allowedServerIds};
}
