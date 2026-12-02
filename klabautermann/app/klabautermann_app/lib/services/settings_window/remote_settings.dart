// The settings window's side of the link: copies of the app's settings,
// replaced by every snapshot the host sends, whose every change runs in
// the app's isolate through `SettingsWindowHost`.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:ghost_desktop/ghost_desktop.dart';
import 'package:ghost_theme/ghost_theme.dart';
import 'package:ghost_update/ghost_update.dart';
import 'package:klabautermann_core/klabautermann_core.dart'
    show
        SecretsRestoreSummary,
        SyncAccountInfo,
        SyncFailure,
        SyncOperation,
        SyncPhase,
        SyncPinConflict,
        SyncStatus,
        VaultRestorePolicy;

import '../../controllers/account_size.dart';
import '../../controllers/admin_memory.dart';
import '../../controllers/announcement_controller.dart';
import '../../controllers/cadence_controller.dart';
import '../../controllers/log_display.dart';
import '../../controllers/time_display.dart';
import 'package:ghost_keystore/app_lock.dart';

import '../../controllers/appearance_controller.dart';
import '../../controllers/device_name.dart';
import '../../controllers/editor_display.dart';
import '../../controllers/monitor_set.dart';
import '../../controllers/pin_publication_controller.dart';
import '../../controllers/recovery_controller.dart';
import '../../controllers/safety_controller.dart';
import '../../controllers/sync_secrets_controller.dart';
import '../../controllers/sync_controller.dart'
    show PinConflictsSettings, SyncSignInSettings;
import '../../controllers/sync_sign_out.dart';
import '../../controllers/threshold_controller.dart';
import '../../ui/charts/charts.dart' show ChartThresholds;
import '../../ui/threshold_scope.dart';
import '../stored_safety.dart';
import '../../theme/app_theme.dart';
import 'settings_window_link.dart';

/// A diagnostic, never shown: a window that loses the app says so in its
/// own words ([GhostSettingsWindowClient.lost]).
const _linkClosed = 'Settings link closed';

/// The settings window's view of the app's settings.
final class RemoteSettings extends GhostSettingsWindowClient<SettingsTab> {
  RemoteSettings._(MethodChannel link)
    : super(
        link: link,
        tabs: SettingsTab.values,
        decodeError: decodeLinkError,
        lostError: () => const SettingsLinkException(_linkClosed),
      );

  /// Says hello to the app and takes its first snapshot. Throws when there
  /// is no app to answer: the window was started by hand rather than by
  /// the app.
  static Future<RemoteSettings> connect({
    MethodChannel link = settingsWindowLinkChannel,
  }) async {
    final remote = RemoteSettings._(link);
    await remote.connectToApp();
    return remote;
  }

  /// The Appearance tab's model, and the appearance the window draws itself
  /// in: the app's, from the latest snapshot.
  late final RemoteAppearance appearance = RemoteAppearance._(
    (method, argument) => invoke(method.name, argument),
  );

  /// The Appearance tab's file editor display (03 §8.5), from the latest
  /// snapshot; null while the app offers none.
  RemoteEditorDisplay? get editorDisplay =>
      _editorDisplay.offered ? _editorDisplay : null;

  late final RemoteEditorDisplay _editorDisplay = RemoteEditorDisplay._(
    (display) => invoke(
      SettingsLinkMethod.setEditorDisplay.name,
      encodeEditorDisplay(display),
    ),
  );

  /// The General tab's A11Y-15 switch, from the latest snapshot.
  late final RemoteAnnouncements announcements = RemoteAnnouncements._(
    (announce) =>
        invoke(SettingsLinkMethod.setAnnounceThresholdBands.name, announce),
  );

  /// The Alerts tab's usage bands, from the latest snapshot; null until
  /// the app offers them.
  RemoteThresholds? get thresholds => _thresholds.offered ? _thresholds : null;
  late final RemoteThresholds _thresholds = RemoteThresholds._(
    (metric, levels) => invoke(SettingsLinkMethod.setThresholds.name, {
      SettingsLinkKey.metric.name: metric.name,
      SettingsLinkKey.levels.name: [
        levels.careful,
        levels.warning,
        levels.critical,
      ],
    }),
  );

  /// The General tab's polling budget, from the latest snapshot; null
  /// while the app offers none.
  RemoteCadence? get cadence => _cadence.offered ? _cadence : null;

  late final RemoteCadence _cadence = RemoteCadence._(
    (preset) => invoke(SettingsLinkMethod.setCadence.name, preset.name),
  );

  /// The Servers tab's per-server caps, from the latest snapshot; null
  /// while the app offers none.
  RemoteCadenceCaps? get cadenceCaps =>
      _cadenceCaps.offered ? _cadenceCaps : null;

  /// The General tab's log display, from the latest snapshot; null while
  /// the app offers none.
  RemoteLogDisplay? get logDisplay => _logDisplay.offered ? _logDisplay : null;

  late final RemoteLogDisplay _logDisplay = RemoteLogDisplay._(
    (display) => invoke(
      SettingsLinkMethod.setLogDisplay.name,
      encodeLogDisplay(display),
    ),
  );

  /// The General tab's time display, from the latest snapshot; null while
  /// the app offers none.
  RemoteTimeDisplay? get timeDisplay =>
      _timeDisplay.offered ? _timeDisplay : null;

  late final RemoteTimeDisplay _timeDisplay = RemoteTimeDisplay._(
    (display) => invoke(SettingsLinkMethod.setTimeDisplay.name, display.name),
  );

  late final RemoteCadenceCaps _cadenceCaps = RemoteCadenceCaps._(
    (serverId, cap) =>
        invoke(SettingsLinkMethod.setCadenceCap.name, [serverId, cap?.name]),
  );

  /// The Servers tab's admin memory (FL-16), from the latest snapshot;
  /// null while the app offers none.
  RemoteAdminMemory? get adminMemory =>
      _adminMemory.offered ? _adminMemory : null;

  late final RemoteAdminMemory _adminMemory = RemoteAdminMemory._(
    (serverId, remembered) => invoke(
      SettingsLinkMethod.setAdminRemembered.name,
      [serverId, remembered],
    ),
  );

  /// The General tab's device name, from the latest snapshot.
  late final RemoteDeviceName deviceName = RemoteDeviceName._(
    (name) => invoke(SettingsLinkMethod.setDeviceName.name, name),
  );

  /// The Sync tab's "sync passwords" switch, from the latest snapshot.
  late final RemoteSyncSecrets syncSecrets = RemoteSyncSecrets._(
    (enabled) => invoke(SettingsLinkMethod.setSyncSecrets.name, enabled),
  );

  /// The General tab's update-check switch, from the latest snapshot; null
  /// while the app offers none.
  RemoteUpdateChecks? get updateChecks =>
      _updateChecks.offered ? _updateChecks : null;
  late final RemoteUpdateChecks _updateChecks = RemoteUpdateChecks._(
    (enabled) => invoke(SettingsLinkMethod.setUpdateChecks.name, enabled),
  );

  /// The Sync tab's host key sharing switch, from the latest snapshot.
  late final RemotePinPublication pinPublication = RemotePinPublication._(
    (asserted) => invoke(SettingsLinkMethod.setPinPublication.name, asserted),
  );

  /// CRED-05's Recovery section, from the latest snapshot; null when the
  /// app has no recovery service.
  RemoteRecovery? get recovery => _hasRecovery ? _recovery : null;
  bool _hasRecovery = false;

  /// The last snapshot the app sent, for tests that check what crosses.
  @visibleForTesting
  Map<String, Object?> get lastSnapshot => Map.of(_lastSnapshot);
  Map<String, Object?> _lastSnapshot = {};
  late final RemoteRecovery _recovery = RemoteRecovery._(
    (method, argument) => invoke(method.name, argument),
  );

  /// The Sync tab's host-key conflicts, from the latest snapshot.
  late final RemotePinConflicts pinConflicts = RemotePinConflicts._(
    (locator, localFingerprintSha256, pulledFingerprintSha256, keepLocal) =>
        invoke(SettingsLinkMethod.resolvePinConflict.name, {
          SettingsLinkKey.locator.name: locator,
          SettingsLinkKey.localFingerprintSha256.name: localFingerprintSha256,
          SettingsLinkKey.pulledFingerprintSha256.name: pulledFingerprintSha256,
          SettingsLinkKey.keepLocal.name: keepLocal,
        }),
  );

  /// The Sync tab's account and sign-out (03 §4.3), from the latest
  /// snapshot; null when the app offers no sign-out.
  RemoteSyncSignOut? get signOut => _hasSignOut ? _signOut : null;
  bool _hasSignOut = false;
  late final RemoteSyncSignOut _signOut = RemoteSyncSignOut._(
    (method) => invoke(method.name, null),
  );

  /// The Sync tab's sign-in, Sync now and latest outcome (03 §4.3), from
  /// the latest snapshot; null when the app offers no sign-in.
  RemoteSyncSignIn? get syncSignIn => _hasSyncSignIn ? _syncSignIn : null;
  bool _hasSyncSignIn = false;
  late final RemoteSyncSignIn _syncSignIn = RemoteSyncSignIn._(
    (method, argument) => invoke(method.name, argument),
    pinPublication,
  );

  /// The Sync tab's account size (SYN-09), from the latest snapshot.
  final ValueNotifier<AccountSize?> accountSize = ValueNotifier(null);

  /// The app's version for the about row, from the latest snapshot; null
  /// when the app could not tell.
  String? get appVersion => _appVersion;
  String? _appVersion;

  /// The Servers tab's monitor set toggles, from the latest snapshot.
  late final RemoteMonitorSet monitorSet = RemoteMonitorSet._(
    (serverId, monitored) => invoke(SettingsLinkMethod.setMonitored.name, {
      SettingsLinkKey.serverId.name: serverId,
      SettingsLinkKey.monitored.name: monitored,
    }),
  );

  /// The Safety tab's app lock switch, from the latest snapshot.
  late final RemoteAppLock appLock = RemoteAppLock._(
    (enabled) => invoke(SettingsLinkMethod.setAppLock.name, enabled),
  );

  /// The Safety tab's model, from the latest snapshot.
  late final RemoteSafety safety = RemoteSafety._(
    (method, argument) => invoke(method.name, argument),
  );

  @override
  void applySnapshot(Map<String, Object?> snapshot) {
    _lastSnapshot = Map.of(snapshot);
    _appVersion = snapshot[SettingsLinkKey.appVersion.name] as String?;
    appearance._apply(
      decodeAppearance(
        (snapshot[SettingsLinkKey.appearance.name]! as Map)
            .cast<String, Object?>(),
      ),
    );
    _editorDisplay._apply(snapshot[SettingsLinkKey.editorDisplay.name]);
    announcements._apply(
      snapshot[SettingsLinkKey.announceThresholdBands.name]! as bool,
    );
    _cadence._apply(snapshot[SettingsLinkKey.cadence.name] as String?);
    _cadenceCaps._apply(snapshot[SettingsLinkKey.cadenceCaps.name] as Map?);
    _adminMemory._apply(snapshot[SettingsLinkKey.adminMemory.name] as List?);
    _logDisplay._apply(snapshot[SettingsLinkKey.logDisplay.name]);
    _timeDisplay._apply(snapshot[SettingsLinkKey.timeDisplay.name]);
    deviceName._apply(snapshot[SettingsLinkKey.deviceName.name]! as String);
    _thresholds._apply(
      snapshot[SettingsLinkKey.thresholds.name] as Map<Object?, Object?>?,
    );
    syncSecrets._apply(snapshot[SettingsLinkKey.syncSecrets.name]! as bool);
    _updateChecks._apply(snapshot[SettingsLinkKey.updateChecks.name] as bool?);
    pinPublication._apply(
      decodePinPublication(
        snapshot[SettingsLinkKey.pinPublication.name] as Map<Object?, Object?>?,
      ),
    );
    pinConflicts._apply(
      decodePinConflicts(snapshot[SettingsLinkKey.pinConflicts.name]),
    );
    accountSize.value = decodeAccountSize(
      snapshot[SettingsLinkKey.accountSize.name],
    );
    final syncAccount = snapshot[SettingsLinkKey.syncAccount.name];
    _hasSignOut = syncAccount != null;
    _signOut._apply(decodeSyncAccount(syncAccount));
    final syncSignIn = snapshot[SettingsLinkKey.syncSignIn.name] as Map?;
    _hasSyncSignIn = syncSignIn != null;
    _syncSignIn._apply(syncSignIn?.cast<String, Object?>());
    final recovery = snapshot[SettingsLinkKey.recovery.name] as Map?;
    _hasRecovery = recovery != null;
    _recovery._apply(recovery?.cast<String, Object?>());
    monitorSet._apply(
      decodeMonitorCandidates(
        snapshot[SettingsLinkKey.monitorSet.name]! as List<Object?>,
      ),
    );
    safety._apply(
      decodeStoredSafety(
        (snapshot[SettingsLinkKey.safety.name]! as Map).cast<String, Object?>(),
      ),
      (snapshot[SettingsLinkKey.labels.name]! as Map).cast<String, String>(),
    );
    appLock._apply(
      snapshot[SettingsLinkKey.appLock.name] as Map<Object?, Object?>?,
    );
  }

  @override
  void dispose() {
    appearance.dispose();
    _editorDisplay.dispose();
    announcements.dispose();
    deviceName.dispose();
    _thresholds.dispose();
    syncSecrets.dispose();
    _updateChecks.dispose();
    pinPublication.dispose();
    pinConflicts.dispose();
    accountSize.dispose();
    _signOut.dispose();
    _syncSignIn.dispose();
    _recovery.dispose();
    monitorSet.dispose();
    safety.dispose();
    appLock.dispose();
    super.dispose();
  }
}

/// [AnnouncementSettings] over the link: the app's switch as the latest
/// snapshot carries it, and changes that run in the app's isolate.
final class RemoteAnnouncements extends ChangeNotifier
    implements AnnouncementSettings {
  RemoteAnnouncements._(this._call);

  final Future<Object?> Function(bool announce) _call;

  // The app's default until the first snapshot, which comes with hello.
  bool _value = true;

  void _apply(bool announce) {
    if (announce == _value) return;
    _value = announce;
    notifyListeners();
  }

  @override
  bool get value => _value;

  @override
  Future<void> setAnnounceThresholdBands(bool announce) async {
    await _call(announce);
  }
}

/// [ThresholdSettings] over the link: the app's bands as the latest
/// snapshot carries them, and changes that run in the app's isolate.
final class RemoteThresholds extends ChangeNotifier
    implements ThresholdSettings {
  RemoteThresholds._(this._call);

  final Future<Object?> Function(ThresholdMetric metric, ChartThresholds levels)
  _call;

  /// Whether the app's snapshot carries bands; a build without them
  /// leaves the Alerts tab a placeholder.
  bool offered = false;

  MetricThresholds _value = decodeThresholds(const {});

  void _apply(Map<Object?, Object?>? stored) {
    offered = stored != null;
    final value = decodeThresholds({
      for (final MapEntry(:key, :value) in (stored ?? const {}).entries)
        if ((key, value) case (final String metric, final List<Object?> levels))
          metric: [
            for (final level in levels.whereType<num>()) level.toDouble(),
          ],
    });
    if (mapEquals(value, _value)) return;
    _value = value;
    notifyListeners();
  }

  @override
  MetricThresholds get value => _value;

  @override
  Future<void> setThresholds(
    ThresholdMetric metric,
    ChartThresholds levels,
  ) async {
    await _call(metric, levels);
  }
}

/// [CadenceSettings] over the link: the app's preset as the latest
/// snapshot carries it, and changes that run in the app's isolate.
final class RemoteCadence extends ChangeNotifier implements CadenceSettings {
  RemoteCadence._(this._call);

  final Future<Object?> Function(CadencePreset preset) _call;

  /// Whether the app offers a polling budget; the first snapshot says.
  bool offered = false;

  CadencePreset _value = CadencePreset.automatic;

  void _apply(String? name) {
    final preset = CadencePreset.parse(name);
    if (offered == (name != null) && preset == _value) return;
    offered = name != null;
    _value = preset;
    notifyListeners();
  }

  @override
  CadencePreset get value => _value;

  @override
  Future<void> setCadence(CadencePreset preset) async {
    await _call(preset);
  }
}

/// [LogDisplaySettings] over the link: the app's log display as the
/// latest snapshot carries it, and changes that run in the app's isolate.
final class RemoteLogDisplay extends ChangeNotifier
    implements LogDisplaySettings {
  RemoteLogDisplay._(this._call);

  final Future<Object?> Function(LogDisplay display) _call;

  /// Whether the app offers a log display; the first snapshot says.
  bool offered = false;

  LogDisplay _value = LogDisplay();

  void _apply(Object? encoded) {
    final display = decodeLogDisplay(encoded);
    if (offered == (encoded != null) && display == _value) return;
    offered = encoded != null;
    _value = display;
    notifyListeners();
  }

  @override
  LogDisplay get value => _value;

  @override
  Future<void> setLogDisplay(LogDisplay display) async {
    await _call(display);
  }
}

/// [EditorDisplaySettings] over the link: the app's file editor display as
/// the latest snapshot carries it, and changes that run in the app's
/// isolate.
final class RemoteEditorDisplay extends ChangeNotifier
    implements EditorDisplaySettings {
  RemoteEditorDisplay._(this._call);

  final Future<Object?> Function(EditorDisplay display) _call;

  /// Whether the app offers an editor display; the first snapshot says.
  bool offered = false;

  EditorDisplay _value = EditorDisplay.standard;

  void _apply(Object? encoded) {
    final display = decodeEditorDisplay(encoded);
    if (offered == (encoded != null) && display == _value) return;
    offered = encoded != null;
    _value = display;
    notifyListeners();
  }

  @override
  EditorDisplay get value => _value;

  @override
  Future<void> setEditorDisplay(EditorDisplay display) async {
    await _call(display);
  }
}

/// [TimeDisplaySettings] over the link: the app's time display as the
/// latest snapshot carries it, and changes that run in the app's isolate.
final class RemoteTimeDisplay extends ChangeNotifier
    implements TimeDisplaySettings {
  RemoteTimeDisplay._(this._call);

  final Future<Object?> Function(TimeDisplay display) _call;

  /// Whether the app offers a time display; the first snapshot says.
  bool offered = false;

  TimeDisplay _value = TimeDisplay.device;

  void _apply(Object? encoded) {
    final display = decodeTimeDisplay(encoded);
    if (offered == (encoded != null) && display == _value) return;
    offered = encoded != null;
    _value = display;
    notifyListeners();
  }

  @override
  TimeDisplay get value => _value;

  @override
  Future<void> setTimeDisplay(TimeDisplay display) async {
    await _call(display);
  }
}

/// [CadenceCapSettings] over the link: the app's caps as the latest
/// snapshot carries them, and changes that run in the app's isolate.
final class RemoteCadenceCaps extends ChangeNotifier
    implements CadenceCapSettings {
  RemoteCadenceCaps._(this._call);

  final Future<Object?> Function(String serverId, CadenceCap? cap) _call;

  /// Whether the app offers per-server caps; the first snapshot says.
  bool offered = false;

  Map<String, CadenceCap> _value = const {};

  void _apply(Map<Object?, Object?>? names) {
    final caps = <String, CadenceCap>{
      for (final MapEntry(:key, :value) in (names ?? const {}).entries)
        if ((key, CadenceCap.parse(value as String?)) case (
          final String serverId,
          final cap?,
        ))
          serverId: cap,
    };
    if (offered == (names != null) && mapEquals(caps, _value)) return;
    offered = names != null;
    _value = Map.unmodifiable(caps);
    notifyListeners();
  }

  @override
  Map<String, CadenceCap> get value => _value;

  @override
  Future<void> setCap(String serverId, CadenceCap? cap) async {
    await _call(serverId, cap);
  }
}

/// [AdminMemorySettings] over the link: the app's switches as the latest
/// snapshot carries them, and changes that run in the app's isolate.
final class RemoteAdminMemory extends ChangeNotifier
    implements AdminMemorySettings {
  RemoteAdminMemory._(this._call);

  final Future<Object?> Function(String serverId, bool remembered) _call;

  /// Whether the app offers admin memory; the first snapshot says.
  bool offered = false;

  Set<String> _value = const {};

  void _apply(List<Object?>? ids) {
    final remembered = {...?ids?.whereType<String>()};
    if (offered == (ids != null) && setEquals(remembered, _value)) return;
    offered = ids != null;
    _value = Set.unmodifiable(remembered);
    notifyListeners();
  }

  @override
  Set<String> get value => _value;

  @override
  Future<void> setRemembered(
    String serverId, {
    required bool remembered,
  }) async {
    await _call(serverId, remembered);
  }
}

/// [DeviceNameSettings] over the link: the app's name as the latest
/// snapshot carries it, and changes that run in the app's isolate.
final class RemoteDeviceName extends ChangeNotifier
    implements DeviceNameSettings {
  RemoteDeviceName._(this._call);

  final Future<Object?> Function(String name) _call;

  // Blank until the first snapshot, which comes with hello.
  String _value = '';

  void _apply(String name) {
    if (name == _value) return;
    _value = name;
    notifyListeners();
  }

  @override
  String get value => _value;

  // As the app's controller reports it through its last answer here.
  bool _saved = true;

  @override
  bool get saved => _saved;

  @override
  Future<void> setDeviceName(String name) async {
    try {
      await _call(name);
      _saved = true;
    } on DeviceNameNotSavedException {
      _saved = false;
      rethrow;
    }
  }
}

/// [SyncSecretsSettings] over the link: the app's switch as the latest
/// snapshot carries it, and changes that run in the app's isolate.
final class RemoteSyncSecrets extends ChangeNotifier
    implements SyncSecretsSettings {
  RemoteSyncSecrets._(this._call);

  final Future<Object?> Function(bool enabled) _call;

  // The app's default until the first snapshot, which comes with hello.
  bool _value = false;

  void _apply(bool enabled) {
    if (enabled == _value) return;
    _value = enabled;
    notifyListeners();
  }

  @override
  bool get value => _value;

  @override
  Future<void> setSyncSecrets(bool enabled) async {
    await _call(enabled);
  }
}

/// [UpdateCheckSettings] over the link: the app's switch as the latest
/// snapshot carries it, and changes that run in the app's isolate.
final class RemoteUpdateChecks extends ChangeNotifier
    implements UpdateCheckSettings {
  RemoteUpdateChecks._(this._call);

  final Future<Object?> Function(bool enabled) _call;

  /// Whether the app offers the switch; the first snapshot says.
  bool offered = false;

  // The app's default until the first snapshot, which comes with hello.
  bool _value = true;

  void _apply(bool? enabled) {
    final value = enabled ?? _value;
    if (offered == (enabled != null) && value == _value) return;
    offered = enabled != null;
    _value = value;
    notifyListeners();
  }

  @override
  bool get enabled => _value;

  @override
  Future<void> setEnabled(bool enabled) async {
    await _call(enabled);
  }
}

/// [PinConflictsSettings] over the link: the app's quarantine diff as the
/// latest snapshot carries it, and resolutions that run in the app's
/// isolate. [resolving] tracks this window's own request, since the app
/// answers it only when the engine has applied it.
final class RemotePinConflicts extends ChangeNotifier
    implements PinConflictsSettings {
  RemotePinConflicts._(this._call);

  final Future<Object?> Function(
    String locator,
    String localFingerprintSha256,
    String pulledFingerprintSha256,
    bool keepLocal,
  )
  _call;

  List<SyncPinConflict> _value = const [];
  bool _resolving = false;
  bool _disposed = false;

  void _apply(List<SyncPinConflict> conflicts) {
    if (listEquals(conflicts, _value)) return;
    _value = List.unmodifiable(conflicts);
    notifyListeners();
  }

  @override
  List<SyncPinConflict> get conflicts => _value;

  @override
  bool get resolving => _resolving;

  @override
  Future<void> resolvePinConflict(
    SyncPinConflict conflict, {
    required bool keepLocal,
  }) async {
    _resolving = true;
    notifyListeners();
    try {
      await _call(
        conflict.locator,
        conflict.localFingerprintSha256,
        conflict.pulledFingerprintSha256,
        keepLocal,
      );
    } finally {
      _resolving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// [SyncSignOutSettings] over the link: the app's account as the latest
/// snapshot carries it, and a sign-out that runs in the app's isolate.
final class RemoteSyncSignOut extends ChangeNotifier
    implements SyncSignOutSettings {
  RemoteSyncSignOut._(this._call);

  final Future<Object?> Function(SettingsLinkMethod method) _call;

  SyncAccountInfo? _account;
  bool _busy = false;

  void _apply(({SyncAccountInfo? account, bool busy}) state) {
    if (state.account == _account && state.busy == _busy) return;
    _account = state.account;
    _busy = state.busy;
    notifyListeners();
  }

  @override
  SyncAccountInfo? get account => _account;

  @override
  bool get busy => _busy;

  @override
  Future<int> openConnectionsRemoved() async =>
      await _call(SettingsLinkMethod.openSyncConnections) as int;

  /// A refusal crosses the link as a generic error; it is a failed
  /// sign-out all the same.
  @override
  Future<void> signOut() async {
    try {
      await _call(SettingsLinkMethod.signOutSync);
    } on Exception catch (error) {
      throw SyncSignOutFailedException('$error');
    }
  }
}

/// [SyncSignInSettings] over the link: the account's state as the latest
/// snapshot carries it, and a sign-in and rounds that run in the app's
/// isolate. A call the link fails to carry answers as a failed operation,
/// as the app's controller answers one the engine could not run.
final class RemoteSyncSignIn extends ChangeNotifier
    implements SyncSignInSettings {
  RemoteSyncSignIn._(this._call, this.pinPublication);

  final Future<Object?> Function(SettingsLinkMethod method, Object? argument)
  _call;

  @override
  final PinPublicationSettings pinPublication;

  Map<String, Object?> _state = const {};

  void _apply(Map<String, Object?>? json) {
    final state = json ?? const {};
    if (mapEquals(state, _state)) return;
    _state = state;
    notifyListeners();
  }

  @override
  SyncAccountInfo? get account {
    final baseUrl = _state[SettingsLinkKey.baseUrl.name] as String?;
    final username = _state[SettingsLinkKey.username.name] as String?;
    if (baseUrl == null || username == null) return null;
    return SyncAccountInfo(baseUrl: baseUrl, username: username);
  }

  @override
  bool get busy => _state[SettingsLinkKey.busy.name] as bool? ?? false;

  @override
  bool get needsSignIn =>
      _state[SettingsLinkKey.needsSignIn.name] as bool? ?? true;

  @override
  bool get accountFull =>
      _state[SettingsLinkKey.accountFull.name] as bool? ?? false;

  @override
  int get recordsAwaitingSpace =>
      _state[SettingsLinkKey.recordsAwaitingSpace.name] as int? ?? 0;

  @override
  int get recordsTooLarge =>
      _state[SettingsLinkKey.recordsTooLarge.name] as int? ?? 0;

  @override
  DateTime? get lastSyncedAt =>
      switch (_state[SettingsLinkKey.lastSyncedAt.name]) {
        final int milliseconds => DateTime.fromMillisecondsSinceEpoch(
          milliseconds,
        ),
        _ => null,
      };

  @override
  SyncFailure? get lastFailure =>
      switch (_state[SettingsLinkKey.failure.name]) {
        final String name => SyncFailure.values.byName(name),
        _ => null,
      };

  @override
  Future<SyncStatus> signIn({
    required String baseUrl,
    required String username,
    required String password,
    required String encryptionPassphrase,
  }) => _run(SyncOperation.enroll, SettingsLinkMethod.signInSync, {
    SettingsLinkKey.baseUrl.name: baseUrl,
    SettingsLinkKey.username.name: username,
    SettingsLinkKey.password.name: password,
    SettingsLinkKey.encryptionPassphrase.name: encryptionPassphrase,
  });

  @override
  Future<SyncStatus> syncNow() =>
      _run(SyncOperation.round, SettingsLinkMethod.syncNow, null);

  Future<SyncStatus> _run(
    SyncOperation operation,
    SettingsLinkMethod method,
    Object? argument,
  ) async {
    try {
      return decodeSyncOutcome(await _call(method, argument));
    } on Exception catch (error) {
      return SyncStatus(
        SyncPhase.failed,
        operation: operation,
        account: account,
        failure: SyncFailure.other,
        detail: '$error',
      );
    }
  }
}

/// [AppLockSettings] over the link: the app's lock as the latest snapshot
/// carries it, and a change whose device authentication runs in the
/// app's window. An app that offers no lock reads as unsupported.
final class RemoteAppLock extends ChangeNotifier implements AppLockSettings {
  RemoteAppLock._(this._call);

  final Future<Object?> Function(bool enabled) _call;

  bool _enabled = false;
  AppLockSupport _support = AppLockSupport.unsupported;
  bool _locked = false;

  void _apply(Map<Object?, Object?>? json) {
    final enabled = json?[SettingsLinkKey.enabled.name] as bool? ?? false;
    final support = switch (json?[SettingsLinkKey.support.name]) {
      final String name => AppLockSupport.values.byName(name),
      _ => AppLockSupport.unsupported,
    };
    final locked = json?[SettingsLinkKey.locked.name] as bool? ?? false;
    if (enabled == _enabled && support == _support && locked == _locked) {
      return;
    }
    _enabled = enabled;
    _support = support;
    _locked = locked;
    notifyListeners();
  }

  @override
  bool get enabled => _enabled;

  @override
  bool get locked => _locked;

  @override
  AppLockSupport get support => _support;

  @override
  Future<AppLockChange> setEnabled(bool enabled) async =>
      AppLockChange.values.byName((await _call(enabled))! as String);
}

/// [PinPublicationSettings] over the link: the app's state as the latest
/// snapshot carries it, and changes that run in the app's isolate.
final class RemotePinPublication extends ChangeNotifier
    implements PinPublicationSettings {
  RemotePinPublication._(this._call);

  final Future<Object?> Function(bool asserted) _call;

  // None offered until the first snapshot, which comes with hello.
  PinPublication _value = const PinPublication();

  void _apply(PinPublication value) {
    if (value == _value) return;
    _value = value;
    notifyListeners();
  }

  @override
  PinPublication get value => _value;

  @override
  Future<void> setAsserted(bool asserted) async {
    await _call(asserted);
  }
}

/// [MonitorSetSettings] over the link: the app's candidates as the latest
/// snapshot carries them, and toggles that run in the app's isolate.
final class RemoteMonitorSet extends ChangeNotifier
    implements MonitorSetSettings {
  RemoteMonitorSet._(this._call);

  final Future<Object?> Function(String serverId, bool monitored) _call;

  // None until the first snapshot, which comes with hello.
  List<MonitorCandidate> _value = const [];

  void _apply(List<MonitorCandidate> candidates) {
    if (listEquals(candidates, _value)) return;
    _value = List.unmodifiable(candidates);
    notifyListeners();
  }

  @override
  List<MonitorCandidate> get value => _value;

  @override
  Future<void> setMonitored(String serverId, {required bool monitored}) async {
    await _call(serverId, monitored);
  }
}

/// [AppearanceSettings] over the link: the app's appearance as the latest
/// snapshot carries it, and changes that run in the app's isolate.
///
/// Notifies only when a snapshot moves the appearance, so the window's
/// `MaterialApp`, which rebuilds for this alone, re-themes when the theme
/// changes (in the window or in the app) and for nothing else.
final class RemoteAppearance extends ChangeNotifier
    implements AppearanceSettings {
  RemoteAppearance._(this._call);

  final Future<Object?> Function(SettingsLinkMethod method, Object? argument)
  _call;

  AppAppearance _value = AppAppearance(
    palette: klabautermannThemePresets.initial,
  );

  void _apply(AppAppearance appearance) {
    if (appearance == _value) return;
    _value = appearance;
    notifyListeners();
  }

  @override
  AppAppearance get value => _value;

  @override
  Future<void> setMode(ThemeModePreference mode) async {
    await _call(SettingsLinkMethod.setThemeMode, mode.name);
  }

  @override
  Future<void> setAppearance(
    ThemePalette palette,
    ThemeModePreference mode,
  ) async {
    await _call(
      SettingsLinkMethod.setAppearance,
      encodeAppearance(AppAppearance(palette: palette, mode: mode)),
    );
  }
}

/// [SafetySettings] over the link: the app's policy and its servers'
/// labels as the latest snapshot carries them, and changes that run in
/// the app's isolate.
final class RemoteSafety extends ChangeNotifier implements SafetySettings {
  RemoteSafety._(this._call);

  final Future<Object?> Function(SettingsLinkMethod method, Object? argument)
  _call;

  // The engine's own default until the first snapshot, which comes with
  // hello.
  SafetyPolicy _value = const SafetyPolicy();
  Map<String, String> _labels = const {};

  void _apply(SafetyPolicy policy, Map<String, String> labels) {
    _value = policy;
    _labels = Map.unmodifiable(labels);
    notifyListeners();
  }

  @override
  SafetyPolicy get value => _value;

  @override
  String labelOf(String serverId) => _labels[serverId] ?? serverId;

  @override
  Future<void> setGlobalReadOnly(bool readOnly) async {
    await _call(SettingsLinkMethod.setGlobalReadOnly, readOnly);
  }

  @override
  Future<void> setAdminExpiry(Duration expiry) async {
    await _call(SettingsLinkMethod.setAdminExpiry, expiry.inMinutes);
  }

  @override
  Future<void> setServerSafety(String serverId, ServerSafety safety) async {
    await _call(SettingsLinkMethod.setServerSafety, {
      SettingsLinkKey.serverId.name: serverId,
      SettingsLinkKey.safety.name: encodeServerSafety(safety),
    });
  }
}

/// [RecoverySettings] over the link: the app's configured flag as the
/// latest snapshot carries it, and the explicit actions run in the app's
/// isolate, where the file panels and the vault key live. The code and
/// an export's bytes cross in memory only, never in a snapshot.
final class RemoteRecovery extends ChangeNotifier implements RecoverySettings {
  RemoteRecovery._(this._call);

  final Future<Object?> Function(SettingsLinkMethod method, Object? argument)
  _call;

  bool? _configured;

  void _apply(Map<Object?, Object?>? json) {
    final configured = json?[SettingsLinkKey.configured.name] as bool?;
    if (configured == _configured) return;
    _configured = configured;
    notifyListeners();
  }

  @override
  bool? get configured => _configured;

  @override
  Future<void> refresh() =>
      _call(SettingsLinkMethod.refreshRecoveryStatus, null);

  @override
  Future<String> newCode() async =>
      (await _call(SettingsLinkMethod.newRecoveryCode, null))! as String;

  @override
  Future<void> saveCode(String code) =>
      _call(SettingsLinkMethod.saveRecoveryCode, code);

  @override
  Future<String?> exportSecrets() async =>
      await _call(SettingsLinkMethod.exportSecrets, null) as String?;

  @override
  Future<SecretsRestoreSummary?> restoreSecrets({
    required String code,
    required VaultRestorePolicy policy,
  }) async {
    final json = await _call(SettingsLinkMethod.restoreSecrets, {
      SettingsLinkKey.code.name: code,
      SettingsLinkKey.policy.name: policy.name,
    });
    return json == null
        ? null
        : SecretsRestoreSummary.fromJson((json as Map).cast<String, dynamic>());
  }
}
