// The app's side of the desktop settings window: ghost_desktop's link
// engine opens it and keeps it in step; this host answers what it asks
// through the app's own controllers and builds the snapshot it renders.
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:ghost_desktop/ghost_desktop.dart';
import 'package:ghost_theme/ghost_theme.dart' show ThemeModePreference;
import 'package:ghost_update/ghost_update.dart';
import 'package:klabautermann_core/klabautermann_core.dart'
    show SyncPinConflict, VaultRecoveryFailure, VaultRestorePolicy;

import '../../controllers/account_size.dart';
import '../../controllers/admin_memory.dart';
import '../../controllers/announcement_controller.dart';
import '../../controllers/cadence_controller.dart';
import '../../controllers/log_display.dart';
import '../../controllers/time_display.dart';
import 'package:ghost_keystore/app_lock.dart' show AppLockSettings;

import '../../controllers/appearance_controller.dart';
import '../../controllers/device_name.dart';
import '../../controllers/editor_display.dart' show EditorDisplaySettings;
import '../../controllers/monitor_set.dart';
import '../../controllers/pin_publication_controller.dart';
import '../../controllers/recovery_controller.dart';
import '../../controllers/safety_controller.dart';
import '../../controllers/sync_secrets_controller.dart';
import '../../controllers/sync_controller.dart'
    show PinConflictsSettings, SyncSignInSettings;
import '../../controllers/sync_sign_out.dart' show SyncSignOutSettings;
import '../../controllers/threshold_controller.dart';
import '../../ui/threshold_scope.dart' show ThresholdMetric;
import '../../ui/actions/quit_guard.dart' show QuitSettingsWindow;
import '../stored_safety.dart';
import 'settings_window_link.dart';

/// The settings window host for [platform], or null where Settings stays a
/// route: only the desktop runners host the window (D32), and phones push
/// the settings route.
SettingsWindowHost? settingsWindowHostFor(
  TargetPlatform platform, {
  required AppearanceSettings appearance,
  required AnnouncementSettings announcements,
  required DeviceNameSettings deviceName,
  required String? appVersion,
  required MonitorSetSettings monitorSet,
  required SafetySettings safety,
  required SyncSecretsSettings syncSecrets,
  ThresholdSettings? thresholds,
  PinPublicationSettings? pinPublication,
  PinConflictsSettings? pinConflicts,
  ValueListenable<AccountSize?>? accountSize,
  SyncSignInSettings? syncSignIn,
  SyncSignOutSettings? signOut,
  AppLockSettings? appLock,
  CadenceSettings? cadence,
  CadenceCapSettings? cadenceCaps,
  AdminMemorySettings? adminMemory,
  LogDisplaySettings? logDisplay,
  EditorDisplaySettings? editorDisplay,
  TimeDisplaySettings? timeDisplay,
  RecoverySettings? recovery,
  UpdateCheckSettings? updateChecks,
  SettingsWindowHost? replacing,
}) => switch (platform) {
  TargetPlatform.macOS ||
  TargetPlatform.linux ||
  TargetPlatform.windows => SettingsWindowHost(
    appearance: appearance,
    announcements: announcements,
    deviceName: deviceName,
    appVersion: appVersion,
    monitorSet: monitorSet,
    safety: safety,
    syncSecrets: syncSecrets,
    thresholds: thresholds,
    pinPublication: pinPublication,
    pinConflicts: pinConflicts,
    accountSize: accountSize,
    syncSignIn: syncSignIn,
    signOut: signOut,
    appLock: appLock,
    cadence: cadence,
    cadenceCaps: cadenceCaps,
    adminMemory: adminMemory,
    logDisplay: logDisplay,
    editorDisplay: editorDisplay,
    timeDisplay: timeDisplay,
    recovery: recovery,
    updateChecks: updateChecks,
    replacing: replacing,
  ),
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => null,
};

/// The control channel's methods for a quit question, beside ghost_desktop's
/// `open` and `closed`; the runners match them by name.
enum QuitConfirmationMethod {
  yieldForQuitConfirmation,
  restoreAfterQuitConfirmation,
}

/// Opens Settings in a native window of its own and serves it from the
/// app's isolate. Desktop only; the composition root builds none on a
/// phone, where Settings is a route.
///
/// The window is a second engine (D32): everything it shows comes from
/// this host's snapshots and everything it changes runs here, so it never
/// starts an engine isolate (D18), a store or sync of its own.
final class SettingsWindowHost implements QuitSettingsWindow {
  /// [requestAppExit] answers the window's quit question; by default the
  /// app's own observers. [appVersion] is the app's (`readAppVersion`),
  /// which the window's about row shows.
  SettingsWindowHost({
    required AppearanceSettings appearance,
    required AnnouncementSettings announcements,
    required DeviceNameSettings deviceName,
    required this._appVersion,
    required MonitorSetSettings monitorSet,
    required SafetySettings safety,
    required SyncSecretsSettings syncSecrets,
    ThresholdSettings? thresholds,
    PinPublicationSettings? pinPublication,
    PinConflictsSettings? pinConflicts,
    ValueListenable<AccountSize?>? accountSize,
    SyncSignInSettings? syncSignIn,
    SyncSignOutSettings? signOut,
    AppLockSettings? appLock,
    CadenceSettings? cadence,
    CadenceCapSettings? cadenceCaps,
    AdminMemorySettings? adminMemory,
    LogDisplaySettings? logDisplay,
    EditorDisplaySettings? editorDisplay,
    TimeDisplaySettings? timeDisplay,
    RecoverySettings? recovery,
    UpdateCheckSettings? updateChecks,
    MethodChannel control = settingsWindowControlChannel,
    MethodChannel link = settingsWindowLinkChannel,
    @visibleForTesting Future<AppExitResponse> Function()? requestAppExit,
    SettingsWindowHost? replacing,
  }) : _control = control,
       _appearance = appearance,
       _announcements = announcements,
       _deviceName = deviceName,
       _monitorSet = monitorSet,
       _safety = safety,
       _syncSecrets = syncSecrets,
       _thresholds = thresholds,
       _pinPublication = pinPublication,
       _pinConflicts = pinConflicts,
       _accountSize = accountSize,
       _syncSignIn = syncSignIn,
       _signOut = signOut,
       _appLock = appLock,
       _cadence = cadence,
       _cadenceCaps = cadenceCaps,
       _adminMemory = adminMemory,
       _logDisplay = logDisplay,
       _editorDisplay = editorDisplay,
       _timeDisplay = timeDisplay,
       _recovery = recovery,
       _updateChecks = updateChecks {
    final sections = GhostSettingsSections(
      snapshot: _snapshot,
      handleCall: _handleCall,
      changes: [
        appearance,
        announcements,
        deviceName,
        monitorSet,
        safety,
        syncSecrets,
        ?thresholds,
        ?pinPublication,
        ?pinConflicts,
        ?accountSize,
        ?syncSignIn,
        ?signOut,
        ?appLock,
        ?cadence,
        ?cadenceCaps,
        ?adminMemory,
        ?logDisplay,
        ?editorDisplay,
        ?timeDisplay,
        ?recovery,
        ?updateChecks,
      ],
    );
    // An engine restart builds new settings over the new controllers;
    // the window, which outlives them, is served from those from now on.
    if (replacing != null) {
      _engine = replacing._engine..attach(sections);
      return;
    }
    _engine = GhostSettingsWindowHost(
      control: control,
      link: link,
      initialTab: SettingsTab.general,
      sections: sections,
      encodeError: encodeLinkError,
      requestAppExit: requestAppExit,
    );
  }

  final MethodChannel _control;
  final AppearanceSettings _appearance;
  final AnnouncementSettings _announcements;
  final DeviceNameSettings _deviceName;
  final String? _appVersion;
  final MonitorSetSettings _monitorSet;
  final SafetySettings _safety;
  final SyncSecretsSettings _syncSecrets;
  final ThresholdSettings? _thresholds;
  final PinPublicationSettings? _pinPublication;
  final PinConflictsSettings? _pinConflicts;
  final ValueListenable<AccountSize?>? _accountSize;
  final SyncSignInSettings? _syncSignIn;
  final SyncSignOutSettings? _signOut;
  final AppLockSettings? _appLock;
  final CadenceSettings? _cadence;
  final CadenceCapSettings? _cadenceCaps;
  final AdminMemorySettings? _adminMemory;
  final LogDisplaySettings? _logDisplay;
  final EditorDisplaySettings? _editorDisplay;
  final TimeDisplaySettings? _timeDisplay;
  final RecoverySettings? _recovery;
  final UpdateCheckSettings? _updateChecks;
  late final GhostSettingsWindowHost<SettingsTab> _engine;

  @visibleForTesting
  bool get connected => _engine.connected;

  @visibleForTesting
  bool get visible => _engine.visible;

  /// Opens the window on [tab], or brings it forward and switches it there.
  /// False when the runner has no settings window (a build from before it
  /// existed, or a test), so the caller can push the settings route.
  Future<bool> open(SettingsTab tab) => _engine.open(tab);

  /// Gets a showing window out of the way of the main window's quit
  /// question (Séance's 85b48f21c). Not a close: the runner sends no
  /// `closed`, so the window's page and draft fields stay mounted. False
  /// from a runner that predates the method.
  @override
  Future<bool> yieldForQuitConfirmation() async {
    try {
      return await _control.invokeMethod<bool>(
            QuitConfirmationMethod.yieldForQuitConfirmation.name,
          ) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> restoreAfterQuitConfirmation() => _control.invokeMethod<void>(
    QuitConfirmationMethod.restoreAfterQuitConfirmation.name,
  );

  void dispose() => _engine.dispose();

  /// Everything the window renders.
  Map<String, Object?> _snapshot() => {
    SettingsLinkKey.appearance.name: encodeAppearance(_appearance.value),
    SettingsLinkKey.announceThresholdBands.name: _announcements.value,
    SettingsLinkKey.cadence.name: _cadence?.value.name,
    SettingsLinkKey.cadenceCaps.name: switch (_cadenceCaps?.value) {
      final caps? => {
        for (final MapEntry(:key, :value) in caps.entries) key: value.name,
      },
      null => null,
    },
    SettingsLinkKey.adminMemory.name: switch (_adminMemory?.value) {
      final ids? => ids.toList()..sort(),
      null => null,
    },
    SettingsLinkKey.logDisplay.name: switch (_logDisplay?.value) {
      final display? => encodeLogDisplay(display),
      null => null,
    },
    SettingsLinkKey.editorDisplay.name: switch (_editorDisplay?.value) {
      final display? => encodeEditorDisplay(display),
      null => null,
    },
    SettingsLinkKey.timeDisplay.name: _timeDisplay?.value.name,
    SettingsLinkKey.deviceName.name: _deviceName.value,
    SettingsLinkKey.thresholds.name: switch (_thresholds) {
      final thresholds? => encodeThresholds(thresholds.value),
      null => null,
    },
    SettingsLinkKey.syncSecrets.name: _syncSecrets.value,
    SettingsLinkKey.updateChecks.name: _updateChecks?.enabled,
    SettingsLinkKey.pinPublication.name: switch (_pinPublication?.value) {
      final value? => encodePinPublication(value),
      null => null,
    },
    SettingsLinkKey.pinConflicts.name: switch (_pinConflicts) {
      final conflicts? => encodePinConflicts(conflicts.conflicts),
      null => null,
    },
    SettingsLinkKey.accountSize.name: switch (_accountSize?.value) {
      final size? => encodeAccountSize(size),
      null => null,
    },
    SettingsLinkKey.syncAccount.name: switch (_signOut) {
      final signOut? => encodeSyncAccount(signOut.account, busy: signOut.busy),
      null => null,
    },
    SettingsLinkKey.syncSignIn.name: switch (_syncSignIn) {
      final sync? => encodeSyncSignIn(
        account: sync.account,
        busy: sync.busy,
        needsSignIn: sync.needsSignIn,
        accountFull: sync.accountFull,
        recordsAwaitingSpace: sync.recordsAwaitingSpace,
        recordsTooLarge: sync.recordsTooLarge,
        lastSyncedAt: sync.lastSyncedAt,
        lastFailure: sync.lastFailure,
      ),
      null => null,
    },
    SettingsLinkKey.appVersion.name: _appVersion,
    SettingsLinkKey.monitorSet.name: encodeMonitorCandidates(_monitorSet.value),
    SettingsLinkKey.safety.name: encodeStoredSafety(_safety.value),
    SettingsLinkKey.labels.name: {
      for (final id in _safety.value.servers.keys) id: _safety.labelOf(id),
    },
    SettingsLinkKey.appLock.name: switch (_appLock) {
      final lock? => encodeAppLock(lock),
      null => null,
    },
    // Only the configured flag crosses. The code, an export's bytes and
    // the vault key stay in this isolate.
    SettingsLinkKey.recovery.name: switch (_recovery) {
      final recovery? => {SettingsLinkKey.configured.name: recovery.configured},
      null => null,
    },
  };

  RecoverySettings _requireRecovery() =>
      _recovery ?? (throw StateError('No recovery settings'));

  SyncSignOutSettings _requireSignOut() =>
      _signOut ?? (throw StateError('No sync sign-out'));

  SyncSignInSettings _requireSyncSignIn() =>
      _syncSignIn ?? (throw StateError('No sync sign-in'));

  Future<Object?> _handleCall(String name, Object? argument) async {
    // A locked app changes nothing from the settings window, which covers
    // itself then; a call already on its way when the lock engaged is
    // refused here.
    if (_appLock?.locked ?? false) throw const AppLockedException();
    switch (SettingsLinkMethod.values.asNameMap()[name]) {
      case null:
        throw MissingPluginException('No settings window method $name');
      case SettingsLinkMethod.setThemeMode:
        await _appearance.setMode(
          ThemeModePreference.values.byName(argument! as String),
        );
      case SettingsLinkMethod.setAppearance:
        final appearance = decodeAppearance(
          (argument! as Map).cast<String, Object?>(),
        );
        await _appearance.setAppearance(appearance.palette, appearance.mode);
      case SettingsLinkMethod.setAnnounceThresholdBands:
        await _announcements.setAnnounceThresholdBands(argument! as bool);
      case SettingsLinkMethod.setCadence:
        await _cadence?.setCadence(CadencePreset.parse(argument! as String));
      case SettingsLinkMethod.setCadenceCap:
        final [serverId as String, name as String?] = argument! as List;
        await _cadenceCaps?.setCap(serverId, CadenceCap.parse(name));
      case SettingsLinkMethod.setAdminRemembered:
        final [serverId as String, remembered as bool] = argument! as List;
        final adminMemory = _adminMemory;
        if (adminMemory == null) throw StateError('No admin memory settings');
        await adminMemory.setRemembered(serverId, remembered: remembered);
      case SettingsLinkMethod.setLogDisplay:
        await _logDisplay?.setLogDisplay(decodeLogDisplay(argument));
      case SettingsLinkMethod.setEditorDisplay:
        await _editorDisplay?.setEditorDisplay(decodeEditorDisplay(argument));
      case SettingsLinkMethod.setTimeDisplay:
        await _timeDisplay?.setTimeDisplay(decodeTimeDisplay(argument));
      case SettingsLinkMethod.setDeviceName:
        await _deviceName.setDeviceName(argument! as String);
      case SettingsLinkMethod.setThresholds:
        final call = (argument! as Map).cast<String, Object?>();
        final [careful, warning, critical] = [
          for (final level in call[SettingsLinkKey.levels.name]! as List)
            (level as num).toDouble(),
        ];
        final levels = thresholdsOf(careful, warning, critical);
        if (levels == null) {
          throw ArgumentError.value(argument, 'levels', 'not valid bands');
        }
        await _thresholds?.setThresholds(
          ThresholdMetric.values.byName(
            call[SettingsLinkKey.metric.name]! as String,
          ),
          levels,
        );
      case SettingsLinkMethod.setSyncSecrets:
        await _syncSecrets.setSyncSecrets(argument! as bool);
      case SettingsLinkMethod.setUpdateChecks:
        await _updateChecks?.setEnabled(argument! as bool);
      case SettingsLinkMethod.setPinPublication:
        final pinPublication = _pinPublication;
        if (pinPublication == null) {
          throw StateError('No pin publication settings');
        }
        await pinPublication.setAsserted(argument! as bool);
      case SettingsLinkMethod.resolvePinConflict:
        final change = (argument! as Map).cast<String, Object?>();
        final pinConflicts = _pinConflicts;
        if (pinConflicts == null) {
          throw StateError('No pin conflict settings');
        }
        await pinConflicts.resolvePinConflict(
          SyncPinConflict(
            locator: change[SettingsLinkKey.locator.name]! as String,
            localFingerprintSha256:
                change[SettingsLinkKey.localFingerprintSha256.name]! as String,
            pulledFingerprintSha256:
                change[SettingsLinkKey.pulledFingerprintSha256.name]! as String,
          ),
          keepLocal: change[SettingsLinkKey.keepLocal.name]! as bool,
        );
      case SettingsLinkMethod.openSyncConnections:
        return _requireSignOut().openConnectionsRemoved();
      case SettingsLinkMethod.signOutSync:
        await _requireSignOut().signOut();
      case SettingsLinkMethod.signInSync:
        final request = (argument! as Map).cast<String, Object?>();
        final status = await _requireSyncSignIn().signIn(
          baseUrl: request[SettingsLinkKey.baseUrl.name]! as String,
          username: request[SettingsLinkKey.username.name]! as String,
          password: request[SettingsLinkKey.password.name]! as String,
          encryptionPassphrase:
              request[SettingsLinkKey.encryptionPassphrase.name]! as String,
        );
        return encodeSyncOutcome(status);
      case SettingsLinkMethod.syncNow:
        return encodeSyncOutcome(await _requireSyncSignIn().syncNow());
      case SettingsLinkMethod.setMonitored:
        final change = (argument! as Map).cast<String, Object?>();
        await _monitorSet.setMonitored(
          change[SettingsLinkKey.serverId.name]! as String,
          monitored: change[SettingsLinkKey.monitored.name]! as bool,
        );
      case SettingsLinkMethod.setGlobalReadOnly:
        await _safety.setGlobalReadOnly(argument! as bool);
      case SettingsLinkMethod.setAdminExpiry:
        await _safety.setAdminExpiry(Duration(minutes: argument! as int));
      case SettingsLinkMethod.setAppLock:
        final appLock = _appLock;
        if (appLock == null) throw StateError('No app lock settings');
        // The device authentication runs here, in the app's window.
        return (await appLock.setEnabled(argument! as bool)).name;
      case SettingsLinkMethod.refreshRecoveryStatus:
        try {
          await _requireRecovery().refresh();
        } on RecoveryException {
          rethrow;
        } on Object {
          throw const RecoveryException(VaultRecoveryFailure.failed);
        }
      case SettingsLinkMethod.newRecoveryCode:
        return _requireRecovery().newCode();
      case SettingsLinkMethod.saveRecoveryCode:
        await _requireRecovery().saveCode(argument! as String);
      case SettingsLinkMethod.exportSecrets:
        return _requireRecovery().exportSecrets();
      case SettingsLinkMethod.restoreSecrets:
        final call = (argument! as Map).cast<String, Object?>();
        final summary = await _requireRecovery().restoreSecrets(
          code: call[SettingsLinkKey.code.name]! as String,
          policy: VaultRestorePolicy.values.byName(
            call[SettingsLinkKey.policy.name]! as String,
          ),
        );
        return summary?.toJson();
      case SettingsLinkMethod.setServerSafety:
        final change = (argument! as Map).cast<String, Object?>();
        await _safety.setServerSafety(
          change[SettingsLinkKey.serverId.name]! as String,
          decodeServerSafety(
            (change[SettingsLinkKey.safety.name]! as Map)
                .cast<String, Object?>(),
          ),
        );
    }
    return null;
  }
}
