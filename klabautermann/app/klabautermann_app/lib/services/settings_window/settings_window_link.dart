// The desktop settings window's wire: channel names, the launch argument,
// the method table and the JSON codecs for what crosses between the app's
// isolate and the window's (03 §10.2, D32; 04 §12.3 fixes the channels).
//
// The window runs on a second Flutter engine, whose isolate shares nothing
// with the app's: no engine isolate, no controllers, no stores. Each runner
// (macos/Runner/SettingsWindow.swift, linux/runner/settings_window.cc,
// windows/runner/settings_window.cpp) relays every message one engine sends
// on [settingsWindowLinkChannel] to the other, byte for byte, with its
// reply. ghost_desktop's link engine owns the handshake, the snapshots and
// the quit question; what is here is Klabautermann's own.
import 'package:flutter/services.dart';
import 'package:ghost_theme/ghost_theme.dart';
import 'package:klabautermann_core/klabautermann_core.dart'
    show
        SyncAccountInfo,
        SyncFailure,
        SyncOperation,
        SyncPhase,
        SyncPinConflict,
        SyncStatus,
        VaultRecoveryFailure;
import 'package:planchette_editor/planchette_editor.dart' show EditorLigatures;

import '../../controllers/account_size.dart';
import '../../controllers/admin_memory.dart' show AdminMemoryNotSavedException;
import '../../controllers/announcement_controller.dart'
    show AnnouncementNotSavedException;
import '../../controllers/threshold_controller.dart'
    show ThresholdsNotSavedException;
import '../../controllers/cadence_controller.dart'
    show CadenceCap, CadenceNotSavedException, CadencePreset;
import '../../controllers/log_display.dart'
    show LogDisplay, LogDisplayNotSavedException, LogWrap;
import '../../controllers/time_display.dart'
    show TimeDisplay, TimeDisplayNotSavedException;
import 'package:ghost_keystore/app_lock.dart' show AppLockSettings;

import '../../controllers/appearance_controller.dart'
    show AppearanceNotSavedException;
import '../../controllers/device_name.dart' show DeviceNameNotSavedException;
import '../../controllers/editor_display.dart'
    show EditorDisplay, EditorDisplayNotSavedException;
import '../../controllers/monitor_set.dart';
import '../../controllers/pin_publication_controller.dart' show PinPublication;
import '../../controllers/recovery_controller.dart' show RecoveryException;
import '../../controllers/safety_controller.dart' show SafetyNotSavedException;
import '../../controllers/sync_secrets_controller.dart'
    show SyncSecretsNotSavedException;
import '../../services/recovery_files.dart'
    show RecoveryFileException, RecoveryFileFailure;
import '../../theme/app_theme.dart';

/// On the app's engine only: `open` in, `closed` out.
const MethodChannel settingsWindowControlChannel = MethodChannel(
  'klabautermann/settings_window',
);

/// On both engines, relayed between them by the runner.
const MethodChannel settingsWindowLinkChannel = MethodChannel(
  'klabautermann/settings_link',
);

/// What the runners start the window's engine with; `main` runs the
/// settings window instead of the app when it sees it.
const String settingsWindowArgument = '--klabautermann-settings-window';

/// The settings tabs, in order (03 §10.2). They cross the link by name.
enum SettingsTab { general, appearance, sync, servers, safety, alerts }

/// Opens the desktop settings window on a tab; false when there is no
/// window to open (a runner without one, or a test), and the caller shows
/// the settings route instead. `SettingsWindowHost.open` in the app.
typedef OpenSettingsWindow = Future<bool> Function(SettingsTab tab);

/// Klabautermann's link methods, window to app. Each crosses as its
/// [name], so a typo is a compile error rather than a silent `null` on the
/// far side. The names of ghost_desktop's `GhostSettingsLinkMethod` are
/// the engine's and must not appear here.
enum SettingsLinkMethod {
  /// The Appearance tab's theme-mode switch; the argument is a
  /// [ThemeModePreference] name.
  setThemeMode,

  /// The Appearance tab's editor (M4 E25); the argument is an appearance
  /// as [encodeAppearance] writes it.
  setAppearance,

  /// The Appearance tab's file editor display (03 §8.5); the argument is as
  /// [encodeEditorDisplay] writes it.
  setEditorDisplay,

  /// The General tab's A11Y-15 switch; the argument is a bool (D60).
  setAnnounceThresholdBands,

  /// The General tab's polling budget (SAF-19); the argument is a
  /// [CadencePreset] name.
  setCadence,

  /// The Servers tab's per-server polling cap (SAF-19); the argument is
  /// `[serverId, name]`, a [CadenceCap] name or null to lift the cap.
  setCadenceCap,

  /// The Servers tab's per-server admin memory (FL-16); the argument is
  /// `[serverId, remembered]`, remembered a bool.
  setAdminRemembered,

  /// The General tab's log display (A11Y-12); the argument is as
  /// [encodeLogDisplay] writes it.
  setLogDisplay,

  /// The General tab's time display (A11Y-07); the argument is a
  /// [TimeDisplay] name.
  setTimeDisplay,

  /// The General tab's device name (M5 plan Q6); the argument is a
  /// string, blank for the default.
  setDeviceName,

  /// The Alerts tab's usage bands (OV-11); the argument is an object of
  /// [SettingsLinkKey.metric] and [SettingsLinkKey.levels].
  setThresholds,

  /// The Sync tab's "sync passwords" switch (SYN-02); the argument is a
  /// bool.
  setSyncSecrets,

  /// The General tab's update-check switch (c3 §shells, D19/D23); the
  /// argument is a bool.
  setUpdateChecks,

  /// The Sync tab's host key sharing switch (M5 plan M07); the argument is
  /// a bool.
  setPinPublication,

  /// The Sync tab's host-key conflict resolution (03 §4.9); the argument is
  /// an object of [SettingsLinkKey.locator],
  /// [SettingsLinkKey.localFingerprintSha256],
  /// [SettingsLinkKey.pulledFingerprintSha256] and
  /// [SettingsLinkKey.keepLocal].
  resolvePinConflict,

  /// How many of the servers the Sync tab's sign-out removes have an
  /// open connection now (03 §4.3); no argument, answered with an int.
  openSyncConnections,

  /// The Sync tab's sign-out (03 §4.3); no argument.
  signOutSync,

  /// The Sync tab's sign-in (03 §4.3); the argument is an object of
  /// [SettingsLinkKey.baseUrl], [SettingsLinkKey.username],
  /// [SettingsLinkKey.password] and [SettingsLinkKey.encryptionPassphrase],
  /// the answer the engine's status as [encodeSyncOutcome] writes it. The
  /// password and passphrase cross in memory only, never in a snapshot,
  /// as Séance's settings link carries its enrollment.
  signInSync,

  /// The Sync tab's Sync now; no argument, answered as [signInSync].
  syncNow,

  /// A Servers tab toggle of FL-21's monitor set; the argument is an
  /// object of [SettingsLinkKey.serverId] and [SettingsLinkKey.monitored].
  setMonitored,

  /// The Safety tab's global read-only switch; the argument is a bool.
  setGlobalReadOnly,

  /// The Safety tab's admin expiry; the argument is whole minutes, one of
  /// `kAdminExpiryChoices`.
  setAdminExpiry,

  /// A Safety tab change to one server, a removed mark; the argument is an
  /// object of [SettingsLinkKey.serverId] and [SettingsLinkKey.safety] in
  /// `encodeServerSafety`'s form.
  setServerSafety,

  /// The Safety tab's app lock switch (SAF-20); the argument is a bool,
  /// the answer an [AppLockChange] name. The device authentication it
  /// needs runs in the app's window.
  setAppLock,

  /// CRED-05's Recovery actions. The code crosses in memory only, to be
  /// shown once and kept in the app's vault; the export file is read and
  /// written in the app's isolate, where the file panels and the vault
  /// key live. The snapshot carries only the configured flag.
  refreshRecoveryStatus,
  newRecoveryCode,
  saveRecoveryCode,
  exportSecrets,
  restoreSecrets,
}

/// The keys of every JSON object on the link, spelled once for both sides.
enum SettingsLinkKey {
  appearance,
  palette,
  mode,
  announceThresholdBands,

  /// The polling budget's [CadencePreset] name, or null when the app
  /// offers none.
  cadence,

  /// Each capped server's [CadenceCap] name by server id, or null when
  /// the app offers no caps.
  cadenceCaps,

  /// The ids of the servers whose admin memory is on (FL-16), or null
  /// when the app offers none.
  adminMemory,

  /// The log display as [encodeLogDisplay] writes it, or null when the app
  /// offers none.
  logDisplay,

  /// The file editors' font and text size (03 §8.5) as
  /// [encodeEditorDisplay] writes it, or null when the app offers none.
  editorDisplay,

  /// The [TimeDisplay] name, or null when the app offers none.
  timeDisplay,
  deviceName,

  /// Each metric's usage bands (OV-11), as [encodeThresholds] writes them.
  thresholds,

  /// A metric's name and its careful, warning and critical levels, the
  /// arguments of [SettingsLinkMethod.setThresholds].
  metric,
  levels,
  syncSecrets,

  /// The General tab's update-check switch (c3 §shells, D19/D23), or null
  /// when the app offers none.
  updateChecks,

  /// The host key sharing assertion, an object of [release] and
  /// [asserted], or null when the app holds none.
  pinPublication,

  /// The sync account's size as [encodeAccountSize] writes it, or null
  /// before a sync operation succeeded (SYN-09).
  accountSize,
  release,
  asserted,

  /// The host-key quarantine diff as [encodePinConflicts] writes it, or
  /// null when the app offers none (03 §4.9).
  pinConflicts,

  /// The enrolled sync account and whether a sync operation runs, as
  /// [encodeSyncAccount] writes them, or null when the app offers no
  /// sign-out (03 §4.3).
  syncAccount,

  /// The sync account's state behind the Sync tab's sign-in and status
  /// line, as [encodeSyncSignIn] writes it, or null when the app offers
  /// no sign-in (03 §4.3).
  syncSignIn,
  baseUrl,
  username,
  password,
  encryptionPassphrase,
  busy,
  needsSignIn,
  accountFull,
  recordsAwaitingSpace,
  recordsTooLarge,

  /// When a sign-in or round last succeeded, in milliseconds since the
  /// epoch, or null.
  lastSyncedAt,

  /// A [SyncFailure] name, or null.
  failure,

  /// A sync operation's [SyncPhase] and [SyncOperation] names.
  phase,
  operation,
  passphraseUnverified,

  /// One conflict's `host:port` locator, and the fingerprints of the key
  /// this device trusts and the one the other device synced.
  locator,
  localFingerprintSha256,
  pulledFingerprintSha256,

  /// Whether a resolution keeps this device's key rather than trusts the
  /// pulled one.
  keepLocal,

  /// The running build's version for the about row, a string or null:
  /// the window's engine registers no plugins to read it itself.
  appVersion,
  monitorSet,
  serverId,
  label,
  eligibility,
  monitored,
  safety,
  labels,

  /// The app lock, an object of [enabled], [support] and [locked], or
  /// null when the app offers none.
  appLock,
  enabled,
  support,
  locked,

  /// CRED-05's Recovery section, an object of [configured], or null when
  /// the app has no recovery service. No code, export or secret crosses.
  recovery,
  configured,

  /// A recovery action's code, in memory only, and the restore policy's
  /// name. Never part of a snapshot.
  code,
  policy,
}

/// The palette's stored form, bound to Klabautermann's style.
const _themeCodec = GhostThemeCodec(klabautermannThemeStyle);

/// The app's appearance as the snapshot carries it: the palette as
/// `ghost_theme` stores it, and the mode by name.
Map<String, Object?> encodeAppearance(AppAppearance appearance) => {
  SettingsLinkKey.palette.name: appearance.palette.toJson(),
  SettingsLinkKey.mode.name: appearance.mode.name,
};

/// The inverse of [encodeAppearance]. The palette decodes leniently, as a
/// stored one does; an unknown mode throws, since both ends are the same
/// build.
AppAppearance decodeAppearance(Map<String, Object?> json) => AppAppearance(
  palette: _themeCodec.decodeStored(json[SettingsLinkKey.palette.name]),
  mode: ThemeModePreference.values.byName(
    json[SettingsLinkKey.mode.name]! as String,
  ),
);

/// The pin publication state as the snapshot carries it.
Map<String, Object?> encodePinPublication(PinPublication value) => {
  SettingsLinkKey.release.name: value.release,
  SettingsLinkKey.asserted.name: value.asserted,
};

/// The inverse of [encodePinPublication]; null reads as none offered.
PinPublication decodePinPublication(Map<Object?, Object?>? json) => json == null
    ? const PinPublication()
    : PinPublication(
        release: json[SettingsLinkKey.release.name] as String?,
        asserted: json[SettingsLinkKey.asserted.name]! as bool,
      );

/// One host-key conflict as the snapshot carries it.
Map<String, Object?> encodePinConflict(SyncPinConflict conflict) => {
  SettingsLinkKey.locator.name: conflict.locator,
  SettingsLinkKey.localFingerprintSha256.name: conflict.localFingerprintSha256,
  SettingsLinkKey.pulledFingerprintSha256.name:
      conflict.pulledFingerprintSha256,
};

/// The inverse of [encodePinConflict]; a value it did not write reads as
/// null.
SyncPinConflict? decodePinConflict(Object? value) {
  if (value is! Map<Object?, Object?>) return null;
  final locator = value[SettingsLinkKey.locator.name];
  final local = value[SettingsLinkKey.localFingerprintSha256.name];
  final pulled = value[SettingsLinkKey.pulledFingerprintSha256.name];
  if (locator is! String || local is! String || pulled is! String) return null;
  return SyncPinConflict(
    locator: locator,
    localFingerprintSha256: local,
    pulledFingerprintSha256: pulled,
  );
}

/// The host-key quarantine diff as the snapshot carries it, in the engine's
/// order.
List<Map<String, Object?>> encodePinConflicts(
  List<SyncPinConflict> conflicts,
) => [for (final conflict in conflicts) encodePinConflict(conflict)];

/// [account] and [busy] for the link: `[username, baseUrl, busy]`, or
/// `[null, null, busy]` while no account is enrolled.
List<Object?> encodeSyncAccount(
  SyncAccountInfo? account, {
  required bool busy,
}) => [account?.username, account?.baseUrl, busy];

/// The inverse of [encodeSyncAccount]; a value it did not write reads as
/// no account, not busy.
({SyncAccountInfo? account, bool busy}) decodeSyncAccount(Object? value) =>
    switch (value) {
      [final String username, final String baseUrl, final bool busy] => (
        account: SyncAccountInfo(baseUrl: baseUrl, username: username),
        busy: busy,
      ),
      [null, null, final bool busy] => (account: null, busy: busy),
      _ => (account: null, busy: false),
    };

/// The sync account's state behind the Sync tab's sign-in and status line,
/// as the snapshot carries it. No password or passphrase.
Map<String, Object?> encodeSyncSignIn({
  required SyncAccountInfo? account,
  required bool busy,
  required bool needsSignIn,
  required bool accountFull,
  required int recordsAwaitingSpace,
  required int recordsTooLarge,
  required DateTime? lastSyncedAt,
  required SyncFailure? lastFailure,
}) => {
  SettingsLinkKey.baseUrl.name: account?.baseUrl,
  SettingsLinkKey.username.name: account?.username,
  SettingsLinkKey.busy.name: busy,
  SettingsLinkKey.needsSignIn.name: needsSignIn,
  SettingsLinkKey.accountFull.name: accountFull,
  SettingsLinkKey.recordsAwaitingSpace.name: recordsAwaitingSpace,
  SettingsLinkKey.recordsTooLarge.name: recordsTooLarge,
  SettingsLinkKey.lastSyncedAt.name: lastSyncedAt?.millisecondsSinceEpoch,
  SettingsLinkKey.failure.name: lastFailure?.name,
};

/// A sync operation's answer as the sign-in and Sync now carry it back:
/// what the sign-in and the sync control say of it, without the
/// diagnostic detail, the account size or the conflicts, which reach the
/// window in the next snapshot.
Map<String, Object?> encodeSyncOutcome(SyncStatus status) => {
  SettingsLinkKey.phase.name: status.phase.name,
  SettingsLinkKey.operation.name: status.operation.name,
  SettingsLinkKey.baseUrl.name: status.account?.baseUrl,
  SettingsLinkKey.username.name: status.account?.username,
  SettingsLinkKey.failure.name: status.failure?.name,
  SettingsLinkKey.passphraseUnverified.name: status.passphraseUnverified,
  SettingsLinkKey.recordsAwaitingSpace.name: status.recordsAwaitingSpace,
  SettingsLinkKey.recordsTooLarge.name: status.recordsTooLarge,
};

/// The inverse of [encodeSyncOutcome]. Both ends are the same build, so a
/// value it did not write throws.
SyncStatus decodeSyncOutcome(Object? value) {
  final json = (value! as Map<Object?, Object?>).cast<String, Object?>();
  final baseUrl = json[SettingsLinkKey.baseUrl.name] as String?;
  final username = json[SettingsLinkKey.username.name] as String?;
  final failure = json[SettingsLinkKey.failure.name] as String?;
  return SyncStatus(
    SyncPhase.values.byName(json[SettingsLinkKey.phase.name]! as String),
    operation: SyncOperation.values.byName(
      json[SettingsLinkKey.operation.name]! as String,
    ),
    account: baseUrl == null || username == null
        ? null
        : SyncAccountInfo(baseUrl: baseUrl, username: username),
    failure: failure == null ? null : SyncFailure.values.byName(failure),
    passphraseUnverified:
        json[SettingsLinkKey.passphraseUnverified.name]! as bool,
    recordsAwaitingSpace:
        json[SettingsLinkKey.recordsAwaitingSpace.name]! as int,
    recordsTooLarge: json[SettingsLinkKey.recordsTooLarge.name]! as int,
  );
}

/// The inverse of [encodePinConflicts]; null for null, and a value it did
/// not write reads as no conflicts.
List<SyncPinConflict> decodePinConflicts(Object? value) => [
  if (value case final List<Object?> conflicts)
    for (final conflict in conflicts) ?decodePinConflict(conflict),
];

/// The app lock as the snapshot carries it, its support by name.
Map<String, Object?> encodeAppLock(AppLockSettings lock) => {
  SettingsLinkKey.enabled.name: lock.enabled,
  SettingsLinkKey.support.name: lock.support.name,
  SettingsLinkKey.locked.name: lock.locked,
};

/// The monitor set's candidates as the snapshot carries them, in fleet
/// order, the eligibility by name.
List<Map<String, Object?>> encodeMonitorCandidates(
  List<MonitorCandidate> candidates,
) => [
  for (final candidate in candidates)
    {
      SettingsLinkKey.serverId.name: candidate.serverId,
      SettingsLinkKey.label.name: candidate.label,
      SettingsLinkKey.eligibility.name: candidate.eligibility.name,
      SettingsLinkKey.monitored.name: candidate.monitored,
    },
];

/// The inverse of [encodeMonitorCandidates]; an unknown eligibility
/// throws, since both ends are the same build.
List<MonitorCandidate> decodeMonitorCandidates(List<Object?> json) => [
  for (final item in json.cast<Map<Object?, Object?>>())
    MonitorCandidate(
      serverId: item[SettingsLinkKey.serverId.name]! as String,
      label: item[SettingsLinkKey.label.name]! as String,
      eligibility: monitorEligibilityNamed(
        item[SettingsLinkKey.eligibility.name]! as String,
      ),
      monitored: item[SettingsLinkKey.monitored.name]! as bool,
    ),
];

/// Why a call failed in the app's isolate, as the code of the
/// [PlatformException] that carries it.
enum SettingsLinkError {
  /// The change applied but the app could not save it. It crosses as
  /// itself, and the window rebuilds the [AppearanceNotSavedException], so
  /// the Appearance tab words it the same in both places.
  notSaved,

  /// As [notSaved], for the A11Y-15 switch: the window rebuilds the
  /// [AnnouncementNotSavedException].
  announcementNotSaved,

  /// As [notSaved], for the polling budget: the window rebuilds the
  /// [CadenceNotSavedException].
  cadenceNotSaved,

  /// As [notSaved], for admin memory: the window rebuilds the
  /// [AdminMemoryNotSavedException].
  adminMemoryNotSaved,

  /// As [notSaved], for the log display: the window rebuilds the
  /// [LogDisplayNotSavedException].
  logDisplayNotSaved,

  /// As [notSaved], for the file editor display: the window rebuilds the
  /// [EditorDisplayNotSavedException].
  editorDisplayNotSaved,

  /// As [notSaved], for the time display: the window rebuilds the
  /// [TimeDisplayNotSavedException].
  timeDisplayNotSaved,

  /// The monitor set is full: the window rebuilds the
  /// [MonitorSetFullException], so the Servers tab words it as the app's
  /// rows do.
  monitorSetFull,

  /// As [notSaved], for the monitor set: the window rebuilds the
  /// [MonitorSetNotSavedException].
  monitorSetNotSaved,

  /// As [notSaved], for the safety settings: the window rebuilds the
  /// [SafetyNotSavedException].
  safetyNotSaved,

  /// As [notSaved], for the "sync passwords" switch: the window rebuilds
  /// the [SyncSecretsNotSavedException].
  syncSecretsNotSaved,

  /// As [notSaved], for the device name: the window rebuilds the
  /// [DeviceNameNotSavedException].
  deviceNameNotSaved,

  /// As [notSaved], for the usage bands: the window rebuilds the
  /// [ThresholdsNotSavedException].
  thresholdsNotSaved,

  /// As [notSaved], for a recovery action: the window rebuilds the
  /// [RecoveryException] from the fixed failure name. The message is the
  /// name, never diagnostic text.
  recoveryFailed,

  /// As [recoveryFailed], for a recovery export file: the window rebuilds
  /// the [RecoveryFileException] from the fixed file failure name.
  recoveryFileFailed,

  /// Anything else: the change did not happen.
  failed,
}

/// [error] as the link carries it: a [PlatformException] whose code is a
/// [SettingsLinkError] and whose message is what the error printed.
PlatformException encodeLinkError(Object error) => PlatformException(
  code: switch (error) {
    AppearanceNotSavedException() => SettingsLinkError.notSaved.name,
    AnnouncementNotSavedException() =>
      SettingsLinkError.announcementNotSaved.name,
    CadenceNotSavedException() => SettingsLinkError.cadenceNotSaved.name,
    AdminMemoryNotSavedException() =>
      SettingsLinkError.adminMemoryNotSaved.name,
    LogDisplayNotSavedException() => SettingsLinkError.logDisplayNotSaved.name,
    EditorDisplayNotSavedException() =>
      SettingsLinkError.editorDisplayNotSaved.name,
    TimeDisplayNotSavedException() =>
      SettingsLinkError.timeDisplayNotSaved.name,
    MonitorSetFullException() => SettingsLinkError.monitorSetFull.name,
    MonitorSetNotSavedException() => SettingsLinkError.monitorSetNotSaved.name,
    SafetyNotSavedException() => SettingsLinkError.safetyNotSaved.name,
    SyncSecretsNotSavedException() =>
      SettingsLinkError.syncSecretsNotSaved.name,
    DeviceNameNotSavedException() => SettingsLinkError.deviceNameNotSaved.name,
    ThresholdsNotSavedException() => SettingsLinkError.thresholdsNotSaved.name,
    RecoveryException() => SettingsLinkError.recoveryFailed.name,
    RecoveryFileException() => SettingsLinkError.recoveryFileFailed.name,
    _ => SettingsLinkError.failed.name,
  },
  message: switch (error) {
    RecoveryException(:final failure) => failure.name,
    RecoveryFileException(:final failure) => failure.name,
    _ => '$error',
  },
);

/// [display] for the link: its text size and its [LogWrap] name.
List<Object> encodeLogDisplay(LogDisplay display) => [
  display.textSize,
  display.wrap.name,
];

/// The inverse of [encodeLogDisplay]; a value it did not write reads as
/// the default display.
LogDisplay decodeLogDisplay(Object? value) => switch (value) {
  [final int textSize, final String wrap] => LogDisplay(
    textSize: textSize,
    wrap: LogWrap.values.asNameMap()[wrap] ?? LogWrap.off,
  ),
  _ => LogDisplay(),
};

/// [display] for the link: its family, its [EditorLigatures] name and its
/// text size.
List<Object> encodeEditorDisplay(EditorDisplay display) => [
  display.family,
  display.ligatures.name,
  display.textSize,
];

/// The inverse of [encodeEditorDisplay]; a value it did not write reads as
/// the standard display.
EditorDisplay decodeEditorDisplay(Object? value) => switch (value) {
  [final String family, final String ligatures, final int textSize] =>
    EditorDisplay(
      family: family,
      ligatures: EditorLigatures.named(ligatures),
      textSize: textSize,
    ),
  _ => EditorDisplay.standard,
};

/// The [TimeDisplay] [value] names; a value that names none reads as
/// the device's zone.
TimeDisplay decodeTimeDisplay(Object? value) =>
    TimeDisplay.values.asNameMap()[value] ?? TimeDisplay.device;

/// [size] for the link: its bytes, budget and warning point, then each
/// row's prefix, records and bytes.
List<Object> encodeAccountSize(AccountSize size) => [
  size.prefixBytes,
  size.budgetBytes,
  size.warnBytes,
  [
    for (final row in size.rows) [row.prefix, row.records, row.bytes],
  ],
];

/// The inverse of [encodeAccountSize]; null for null or a value it did
/// not write.
AccountSize? decodeAccountSize(Object? value) => switch (value) {
  [
    final int prefixBytes,
    final int budgetBytes,
    final int warnBytes,
    final List<Object?> rows,
  ] =>
    AccountSize(
      prefixBytes: prefixBytes,
      budgetBytes: budgetBytes,
      warnBytes: warnBytes,
      rows: [
        for (final row in rows)
          if (row case [
            final String prefix,
            final int records,
            final int bytes,
          ])
            AccountSizeRow(prefix: prefix, records: records, bytes: bytes),
      ],
    ),
  _ => null,
};

/// A settings window call the app refused because it is locked (SAF-20):
/// the window covers itself then, and changes nothing until the app is
/// unlocked in its own window.
final class AppLockedException implements Exception {
  const AppLockedException();

  @override
  String toString() => 'The app is locked';
}

/// The inverse of [encodeLinkError], in the window.
Exception decodeLinkError(PlatformException error) {
  final message = error.message ?? error.code;
  return switch (SettingsLinkError.values.asNameMap()[error.code]) {
    SettingsLinkError.notSaved => AppearanceNotSavedException(message),
    SettingsLinkError.announcementNotSaved => AnnouncementNotSavedException(
      message,
    ),
    SettingsLinkError.cadenceNotSaved => CadenceNotSavedException(message),
    SettingsLinkError.adminMemoryNotSaved => AdminMemoryNotSavedException(
      message,
    ),
    SettingsLinkError.logDisplayNotSaved => LogDisplayNotSavedException(
      message,
    ),
    SettingsLinkError.editorDisplayNotSaved => EditorDisplayNotSavedException(
      message,
    ),
    SettingsLinkError.timeDisplayNotSaved => TimeDisplayNotSavedException(
      message,
    ),
    SettingsLinkError.monitorSetFull => const MonitorSetFullException(),
    SettingsLinkError.monitorSetNotSaved => MonitorSetNotSavedException(
      message,
    ),
    SettingsLinkError.safetyNotSaved => SafetyNotSavedException(message),
    SettingsLinkError.syncSecretsNotSaved => SyncSecretsNotSavedException(
      message,
    ),
    SettingsLinkError.deviceNameNotSaved => DeviceNameNotSavedException(
      message,
    ),
    SettingsLinkError.thresholdsNotSaved => ThresholdsNotSavedException(
      message,
    ),
    SettingsLinkError.recoveryFailed => RecoveryException(
      VaultRecoveryFailure.values.asNameMap()[message] ??
          VaultRecoveryFailure.failed,
    ),
    SettingsLinkError.recoveryFileFailed => RecoveryFileException(
      RecoveryFileFailure.values.asNameMap()[message] ??
          RecoveryFileFailure.unreadable,
    ),
    SettingsLinkError.failed || null => SettingsLinkException(message),
  };
}

/// A failure the app reported for a call from the window, or the window's
/// own when no app answers.
final class SettingsLinkException implements Exception {
  const SettingsLinkException(this.message);

  final String message;

  @override
  String toString() => message;
}
