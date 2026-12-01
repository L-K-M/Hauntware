import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show ServicesBinding;
import 'package:ghost_apk_update/ghost_apk_update.dart';
import 'package:ghost_desktop/ghost_desktop.dart' show installMacosTitlebar;
import 'package:ghost_keystore/app_lock.dart';
import 'package:ghost_keystore/device_authenticator.dart'
    show LocalDeviceAuthenticator, appLockSupportedOn;
import 'package:ghost_licenses/ghost_licenses.dart';
import 'package:ghost_ui/ghost_ui.dart'
    show CheckedPlatformMenuDelegate, GhostUndoHistory;
import 'package:ghost_update/ghost_update.dart';
import 'package:klabautermann_core/klabautermann_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:planchette_editor/planchette_editor.dart'
    show EditorLigatures, EditorTextSize;

import 'app.dart';
import 'controllers/admin_controller.dart';
import 'controllers/admin_memory.dart';
import 'controllers/alert_center.dart';
import 'controllers/alert_notifications.dart';
import 'controllers/app_badge.dart';
import 'controllers/alert_rules_controller.dart';
import 'controllers/log_display.dart';
import 'controllers/snippets_controller.dart';
import 'controllers/announcement_controller.dart';
import 'controllers/attention.dart';
import 'controllers/cadence_controller.dart';
import 'controllers/overview_layout.dart';
import 'controllers/pinned_services.dart';
import 'controllers/power_waits.dart';
import 'controllers/fleet_density.dart';
import 'controllers/container_columns.dart';
import 'controllers/coverage_controller.dart';
import 'controllers/device_name.dart';
import 'controllers/pin_publication_controller.dart';
import 'controllers/docker_endpoint_choices.dart';
import 'controllers/docker_notice_controller.dart';
import 'controllers/editor_display.dart';
import 'controllers/engine_health.dart';
import 'controllers/engine_restarter.dart';
import 'controllers/fleet_controller.dart';
import 'controllers/monitor_set.dart';
import 'controllers/monitoring_controller.dart';
import 'controllers/operations_controller.dart';
import 'controllers/prompt_controller.dart';
import 'controllers/recovery_controller.dart';
import 'controllers/server_editor_controller.dart';
import 'controllers/server_prefs_controller.dart';
import 'controllers/stack_folders.dart';
import 'controllers/time_display.dart';
import 'controllers/tls_endpoints.dart';
import 'controllers/window_panes.dart';
import 'controllers/sync_controller.dart';
import 'controllers/sync_secrets_controller.dart';
import 'controllers/sync_sign_out.dart' show SyncSignOut;
import 'controllers/threshold_controller.dart';
import 'l10n/app_localizations.dart';
import 'services/app_version.dart';
import 'services/engine_keystore.dart';
import 'services/hand_off.dart';
import 'services/instance_guard.dart';
import 'services/macos_titlebar.dart';
import 'services/recovery_files.dart';
import 'services/settings_window/settings_window_host.dart';
import 'services/settings_window/settings_window_link.dart';
import 'services/ssh_config_source.dart';
import 'services/stored_appearance.dart';
import 'services/stored_safety.dart';
import 'services/system_notifications.dart';
import 'services/window_state.dart';
import 'settings_window_app.dart';
import 'ui/actions/quit_guard.dart';
import 'ui/alerts.dart' show alertNotificationText;
import 'ui/already_running_app.dart';
import 'ui/workspace_navigation.dart' show WorkspaceNavigation;

/// The composition root (03 §10.1): the settings-window branch, the
/// instance lock, the macOS titlebar, then the device settings store, the
/// main window's restored frame, the engine isolate, one `ChangeNotifier`
/// controller per concern built over them, the keystore that answers the
/// engine's sync (D62), and `runApp`. The catalog stores and the vault
/// are the engine's (03 §4.10, D63).
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // The licenses page lists the APK's Maven libraries too (Android).
  registerPlatformLicenses();

  // The desktop settings window's engine runs this same entrypoint (D32).
  // It is a second Flutter engine whose isolate shares nothing with this
  // one, so it gets the settings window's app and nothing below: no second
  // engine isolate (D18), no sync, no stores, and never settings.json,
  // which only the app's isolate opens. Everything it needs crosses the
  // settings link.
  if (args.contains(settingsWindowArgument)) {
    await runSettingsWindow();
    return;
  }

  // One desktop instance (03 §4.10): the support directory's lock comes
  // before settings.json, window_state.json and the engine isolate, so a
  // second instance never reads or writes any of them, and the device id
  // below is minted by one process only. The lock lasts as long as this
  // process. When it cannot be taken at all, the app runs unguarded and
  // says so after the first frame rather than refusing to start.
  final supportDirectory = await getApplicationSupportDirectory();
  InstanceLockUnavailable? instanceLockIssue;
  final instanceLock = await lockInstanceFor(
    defaultTargetPlatform,
    supportDirectory,
  );
  switch (instanceLock) {
    case null || InstanceLockAcquired():
      break;
    case InstanceLockHeld():
      debugPrint('Klabautermann is already running; this instance quits.');
      // The frame is the running instance's to restore and save, so this
      // window stays where the runner put it, with the standard titlebar;
      // on macOS it still has to be shown.
      await showMainWindowUnrestored(platform: defaultTargetPlatform);
      runApp(
        AlreadyRunningApp(
          onQuit: () => unawaited(
            ServicesBinding.instance.exitApplication(AppExitType.required),
          ),
        ),
      );
      return;
    case final InstanceLockUnavailable issue:
      debugPrint('$instanceLockFileName: ${issue.error}');
      instanceLockIssue = issue;
  }

  // macOS: the integrated titlebar goes in while the runner still keeps
  // the window hidden, so it never shows the standard one first.
  final toolbarBand = defaultTargetPlatform == TargetPlatform.macOS
      ? await installMacosTitlebar(channelName: windowChannelName)
      : null;
  // Checked menu items' states reach the native menu over
  // klabautermann/menu_checks (Poltergeist's MenuChecks.swift); Flutter's
  // menu plugin cannot set NSMenuItem.state itself. Other platforms draw
  // their checks in the in-window menu bar.
  if (defaultTargetPlatform == TargetPlatform.macOS) {
    WidgetsBinding.instance.platformMenuDelegate = CheckedPlatformMenuDelegate(
      channelName: 'klabautermann/menu_checks',
    );
  }

  // settings.json (03 §4.10), owned by this isolate. Opened before the
  // engine isolate so the device id is minted and saved before anything
  // that could read it starts, and so the first frame is drawn in the
  // stored theme. Opening never throws; a file it cannot use is reported
  // after the first frame.
  File supportFile(String name) =>
      File('${supportDirectory.path}${Platform.pathSeparator}$name');
  final settings = await DeviceSettingsStore.open(
    supportFile(deviceSettingsFileName),
  );
  if (settings.issue case final issue?) {
    debugPrint('settings.json: ${issue.kind.name} ${issue.error ?? ''}');
  }

  // Desktop only: put the main window back where it was closed (size,
  // monitor, maximized or full screen) before the first frame, and keep
  // tracking it. On macOS this is also what shows the window, which the
  // runner keeps hidden until it is placed, so it runs before anything
  // below that can throw, such as the engine handshake: a throw ahead of
  // it would leave the app without a window. The quit guard's controller
  // does not exist yet, so the gate reads it late-bound: a close that
  // could beat the first frame answers true.
  AppQuitGuard? quitGuard;
  await restoreMainWindow(
    stateFile: supportFile(windowStateFileName),
    platform: defaultTargetPlatform,
    confirmClose: () => quitGuard?.confirm() ?? Future.value(true),
  );

  // What the engine says of its own health (ENG-4, ENG-6) and of its
  // stops, for the launch: it outlives each engine run. The quit's own
  // shutdown is no stop to report or restart.
  var quitting = false;
  final engineHealth = EngineHealth();

  // STK-08's scan folders per server, device-local in settings.json until
  // the pref record syncs them (M5 plan M05).
  final stackFolders = StackFolders(
    stored: settings.stackFolders,
    save: settings.setStackFolders,
  );
  // CRT-01's endpoints per server, device-local in settings.json, since
  // the check runs from this device.
  final tlsEndpoints = TlsEndpoints(
    stored: settings.tlsEndpoints,
    save: settings.setTlsEndpoints,
  );
  // TRI-03's acknowledgements, device-local in settings.json (02 TRI-03).
  final attentionAcks = AttentionAcks(
    stored: settings.attention,
    save: settings.setAttention,
  );
  // The Containers tab's chosen columns (CTR-08), device-local.
  final containerColumns = ContainerColumnChoice(
    stored: settings.containerColumns,
    save: settings.setContainerColumns,
  );

  // Every log view's text size and wrapping (A11Y-12), kept per device.
  final logDisplay = LogDisplayController(
    display: LogDisplay(
      textSize: settings.logTextSize ?? kLogTextSizeDefault,
      wrap: settings.logWrap ? LogWrap.on : LogWrap.off,
    ),
    save: settings.setLogDisplay,
  );
  // Every file editor's font and text size (03 §8.5), kept per device.
  final editorDisplay = EditorDisplayController(
    display: EditorDisplay(
      family: settings.editorFontFamily ?? '',
      ligatures: settings.editorLigatures
          ? EditorLigatures.on
          : EditorLigatures.off,
      textSize: settings.editorTextSize ?? EditorTextSize.standard,
    ),
    save: (family, ligatures, textSize) => settings.setEditorDisplay(
      family,
      ligatures == EditorLigatures.on,
      textSize,
    ),
  );
  // Which zone server times show in (A11Y-07), kept per device.
  final timeDisplay = TimeDisplayController(
    display: settings.serverTimes ? TimeDisplay.server : TimeDisplay.device,
    save: settings.setServerTimes,
  );
  // System notifications (ALR-01), worded in the device's locale as it is
  // when each posts. Started before the engine: everything built over an
  // engine is built in one turn after its spawn (CTL-01).
  AppLocalizations deviceStrings() => lookupAppLocalizations(
    basicLocaleListResolution(
      PlatformDispatcher.instance.locales,
      AppLocalizations.supportedLocales,
    ),
  );
  final startStrings = deviceStrings();
  final systemNotifications = await LocalSystemNotifications.start((
    channelName: startStrings.alertNotificationChannel,
    channelDescription: startStrings.alertNotificationChannelDetail,
    openAction: startStrings.alertNotificationOpen,
  ));

  // The app lock (SAF-20), device-local in settings.json: the engine's
  // keystore reads wait for it, and admin mode ends when it engages, in
  // whichever engine run is current.
  void Function() turnOffAdmin = () {};
  final appLock = AppLockController(
    authenticator: LocalDeviceAuthenticator(
      reason: () => lookupAppLocalizations(
        basicLocaleListResolution(
          PlatformDispatcher.instance.locales,
          AppLocalizations.supportedLocales,
        ),
      ).appLockReason,
    ),
    supported: appLockSupportedOn(defaultTargetPlatform),
    enabled: settings.appLock,
    save: settings.setAppLock,
    onLocked: () => turnOffAdmin(),
  );
  final appearance = appearanceFromSettings(settings);
  // 03 §9.5 item 1: the first-run card shows until dismissed on this
  // device, which settings.json keeps.
  final coverage = CoverageController(
    firstRunCardDismissed: settings.firstRunCardDismissed,
    saveDismissal: settings.dismissFirstRunCard,
  );

  // A11Y-15's switch (D60), kept per device in settings.json.
  final announcements = AnnouncementController(
    announceThresholdBands: settings.announceThresholdBands,
    save: settings.setAnnounceThresholdBands,
  );

  // OV-11's threshold bands, kept per device in settings.json.
  final thresholds = ThresholdController(
    stored: settings.thresholds,
    save: settings.setThresholds,
  );

  // The polling budget (SAF-19), kept per device in settings.json; each
  // engine samples at its 6.4 column from the start and follows changes.
  final cadence = CadenceController(
    preset: CadencePreset.parse(settings.cadence),
    save: settings.setCadence,
  );

  // OV-08's pinned services, kept per device in settings.json.
  final pinnedServices = PinnedServicesController(
    pins: {
      for (final MapEntry(:key, :value) in settings.pinnedServices.entries)
        key: [for (final pin in value) ?PinnedService.parse(pin)],
    },
    save: settings.setPinnedServices,
  );

  // OV-06's Overview cards, kept per device in settings.json.
  final overviewLayout = OverviewLayoutController(
    layout: switch (settings.overviewCards) {
      (:final order, :final hidden) => OverviewLayout.decode(order, hidden),
      null => null,
    },
    save: settings.setOverviewCards,
  );

  // FL-08's fleet board layout, kept per device in settings.json.
  final fleetDensity = FleetDensityController(
    density: FleetDensity.parse(settings.fleetDensity),
    save: settings.setFleetDensity,
  );
  // The desktop shell's side panes (03 §10.2), kept per device in
  // settings.json like the density: whether they show and how wide they
  // are; a width the file cannot read as one falls back to the layout's
  // default.
  final windowPanes = WindowPanesController(
    sidebar: settings.shellSidebarShown,
    inspector: settings.shellInspectorShown,
    sidebarWidth: settings.shellSidebarWidth,
    inspectorWidth: settings.shellInspectorWidth,
    saveSidebar: settings.setShellSidebarShown,
    saveInspector: settings.setShellInspectorShown,
    saveSidebarWidth: settings.setShellSidebarWidth,
    saveInspectorWidth: settings.setShellInspectorWidth,
  );
  // The app's own undo history (K3): one for the launch; edit.undo/redo
  // and the delete toast's Undo step it.
  final undoHistory = GhostUndoHistory();
  // Each server's cap (SAF-19), kept per device like the preset and sent
  // to each engine from its start; a cap outlives the fleet.
  final cadenceCaps = CadenceCapsController(
    caps: {
      for (final MapEntry(:key, :value) in settings.cadenceCaps.entries)
        key: ?CadenceCap.parse(value),
    },
    save: settings.setCadenceCap,
  );

  // FL-16's admin memory, off per server until the user turns it on and
  // device-local in settings.json, never in a pref record (D69). At a
  // remembered server's first user-visible connect of the launch, admin
  // mode asks for the sudo password again; it ends as any admin mode does.
  final adminMemory = AdminMemoryController(
    remembered: settings.adminMemory,
    save: settings.setAdminMemory,
  );

  // SAF-08's notice heads the Docker tab until dismissed on this device,
  // which settings.json keeps (03 §8.4).
  final dockerNotice = DockerNoticeController(
    dismissed: settings.rootEquivalenceNoticeDismissed,
    saveDismissal: settings.dismissRootEquivalenceNotice,
  );
  // The update check (c3 §shells, D19/D23): one plain GET of GitHub's
  // latest-release endpoint per launch, compared locally, opt-out via
  // Settings > General. On Android the banner can download the release
  // APK once the user chooses Update; every other platform links out.
  final updates = UpdateCheckController(
    checker: UpdateChecker(
      repo: klabautermannUpdateRepo,
      userAgent: klabautermannUpdateUserAgent,
    ),
    apkUpdater: defaultTargetPlatform == TargetPlatform.android
        ? ApkUpdater()
        : null,
    androidReleaseAsset: klabautermannAndroidReleaseAsset,
    enabled: settings.checkForUpdates,
    onEnabledChanged: settings.setCheckForUpdates,
  );
  // The About dialog's version (M16), read here once: the settings
  // window's engine has no plugins and gets it over the link.
  final appVersion = await readAppVersion();
  // Which siblings can take a hand-off here, asked of the OS once.
  final handOff = await UrlHandOffLauncher.probe(
    platform: defaultTargetPlatform,
    onError: (error, stack) => FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stack),
    ),
  );

  // D18: all SSH, sampling, parsing, Docker, sync and rule evaluation run
  // in the engine isolate; the UI sends plain-data requests and listens.
  // The engine keeps its own files in the same support directory (03
  // §4.10) and reports what it found wrong with them in its handshake.
  // Links are on (03 §10.1): opening a server's view connects to it, and
  // the prompt controller below shows the host-key and keyboard prompts
  // a connect raises. The engine writes its capability cache and
  // `host_keys.json`, and syncs, only while this process holds the
  // directory alone; otherwise it keeps this run's pins in memory (D59,
  // D61, D63). It gets the device id read above, after the lock, so
  // enrollment never reads an id another process may have minted.
  // Probes are on too (FL-04): the engine probes confirmed endpoints and
  // the fleet rows show the answers. A restart spawns the same way.
  Future<IsolateEngineClient> spawnEngine() => IsolateEngineClient.spawn(
    supportDirectory: supportDirectory.path,
    linksEnabled: true,
    probesEnabled: true,
    supportDirectoryAccess: supportDirectoryAccessFor(instanceLock),
    deviceId: settings.deviceId,
  );

  // The window is already shown, so an engine that cannot start is told
  // there rather than leaving it blank.
  final IsolateEngineClient engine;
  try {
    engine = await spawnEngine();
  } on Object catch (error) {
    debugPrint('The engine did not start: $error');
    runApp(
      EngineFailedApp(
        detail: error.toString(),
        onQuit: () => unawaited(
          ServicesBinding.instance.exitApplication(AppExitType.required),
        ),
      ),
    );
    return;
  }

  // Desktop only: the runners there host the settings window, which
  // outlives engine runs; phones keep the settings route.
  SettingsWindowHost? settingsWindow;

  // Everything over one engine run (D44): built in one turn with no
  // await, so every controller hears the engine's startup fleet and
  // preferences (CTL-01), and built again over a restarted engine.
  _EngineRun startRun(IsolateEngineClient engine) {
    final importStoreIssue = engine.ready.importStoreIssue;
    if (importStoreIssue != null) {
      debugPrint(
        'ssh_config_imports.json: ${importStoreIssue.kind.name} '
        '${importStoreIssue.detail ?? ''}',
      );
    }
    for (final issue in engine.ready.syncStoreIssues) {
      debugPrint('${issue.fileName}: ${issue.kind.name} ${issue.detail ?? ''}');
    }

    // FL-02: desktops get the ssh_config import; phones get no source.
    final fleet = FleetController(
      engine,
      sshConfig: sshConfigSourceFor(
        defaultTargetPlatform,
        Platform.environment,
      ),
      // The rail's pinned shortlist (03 §10.3), device-local in
      // settings.json as Séance keeps its pins.
      pinnedServerIds: settings.pinnedServerIds,
      savePins: settings.setPinnedServerIds,
      // FL-21's monitor set (03 §4.3 step 4), device-local in
      // settings.json: until the user chooses one, every eligible server
      // on a desktop and none on a phone.
      monitorSet: settings.monitorSet,
      monitorSetDefault: monitorSetDefaultFor(defaultTargetPlatform),
      saveMonitorSet: settings.setMonitorSet,
    );
    // CN-09's Docker socket per server, chosen on this device and kept in
    // settings.json (03 §4.10, D54); a server the fleet drops or moves to
    // another endpoint loses its choice (SYN-08). While this launch cannot
    // see the whole catalog, an omitted server is not proof of departure,
    // so its stored choice is kept.
    final fleetComplete =
        instanceLockIssue == null &&
        importStoreIssue == null &&
        engine.ready.syncStoreIssues.isEmpty;
    final dockerEndpointChoices = DockerEndpointChoices(
      stored: settings.dockerEndpointOverrides,
      save: settings.setDockerEndpointOverride,
      purge: settings.purgeDockerEndpointOverrides,
      fleetComplete: fleetComplete,
    )..followFleet(fleet);
    final monitoring = MonitoringController(
      engine,
      attentionAcks: attentionAcks,
      dockerEndpointChoices: dockerEndpointChoices,
      stackFolders: stackFolders,
      tlsEndpoints: tlsEndpoints,
      containerColumns: containerColumns,
    );
    // The host-key and keyboard-interactive prompts the engine raises
    // while it connects, shown one at a time over every route.
    final prompts = PromptController(engine);
    // Admin mode per server (03 §8.2): the engine runs it and holds the
    // password; the header's chip asks and shows its state.
    final admin = AdminController(engine);
    turnOffAdmin = admin.turnOffAll;
    // In-app alerts (ALR-01): the engine evaluates the synced rules on
    // live samples; the fleet list and rows show what they raise.
    final alerts = AlertCenter(engine);
    // The synced rules behind them, and the editor's writes (03 §4.8).
    final alertRules = AlertRulesController(engine);
    // Séance's synced snippets, run on a server (AUT-01).
    final snippets = SnippetsController(engine);
    // Their system notifications (ALR-01), switched on per device in
    // settings.json.
    final alertNotifications = AlertNotificationsController(
      engine,
      notifications: systemNotifications,
      textOf: (raise) => alertNotificationText(
        deviceStrings(),
        raise,
        server:
            fleet.servers
                .where((server) => server.id == raise.serverId)
                .firstOrNull
                ?.displayName ??
            raise.serverId,
      ),
      enabled: settings.alertNotifications,
      save: settings.setAlertNotifications,
    );
    // The app icon badge (ALR-02): the unseen raised alerts while their
    // notifications are on, on iOS and macOS.
    final badge = systemNotifications == null
        ? null
        : AppBadgeController(
            alerts: alerts,
            notifications: alertNotifications,
            sink: systemNotifications,
          );
    // Action previews and runs (03 §8.5): the engine plans and runs them;
    // the app shows the preview and the results.
    final operations = OperationsController(
      engine,
      auditInMemory: engine.ready.auditInMemory,
    );
    // Pull-only sync (03 §4.3, D14): the sign-in and rounds the user asks
    // for, and the OS keystore the engine's sync reaches through this
    // isolate, which alone can call the keystore plugin (D62).
    // Pin publication (D15, M5 plan M07): offered only once a release with
    // Séance's #56 fix is named, which the engine reports at start.
    final pinPublication = PinPublicationController(
      engine,
      initial: engine.ready.pinPublication,
    );
    final sync = SyncController(
      engine,
      account: engine.ready.syncAccount,
      pinPublication: pinPublication,
    );
    // In-app server editing (FL-03): offered while enrolled (P16).
    final serverEditor = ServerEditorController(engine);
    final runQuitGuard = quitGuard = AppQuitGuard(
      operations: operations,
      contextOf: () => appNavigatorKey.currentContext,
      shells: () => monitoring.terminals.shells,
      lock: appLock,
      // The engine's clean stop (CTL-02): it writes the history buckets
      // still filling and ends the open shells with their audit records,
      // which the process ending under it would cut off. The client bounds
      // the wait, so a stuck engine cannot hold the quit.
      beforeExit: () {
        quitting = true;
        return engine.shutdown();
      },
      // Built below in this run; the question hides it while it asks.
      settingsWindow: () => settingsWindow,
    );
    EngineKeystoreResponder(
      engine,
      klabautermannMasterKeyManager(),
      guard: appLock.read,
    );

    void applyCadence() => monitoring.setCadenceProfile(
      cadence.value.profileOn(defaultTargetPlatform),
    );
    applyCadence();
    cadence.addListener(applyCadence);

    // SYS-03's waits after power actions, for the run: a reboot drops the
    // link and ends admin mode, and its wait outlasts that.
    final powerWaits = PowerWaits(
      core: (serverId) => monitoring.sampleFor(serverId, SampleStream.core),
      operations: operations,
      fleet: fleet,
    );

    void applyCadenceCaps() => monitoring.setCadenceCaps({
      for (final MapEntry(:key, :value) in cadenceCaps.value.entries)
        key: value.profile,
    });
    applyCadenceCaps();
    cadenceCaps.addListener(applyCadenceCaps);

    // The synced servers' preferences (03 §4.8), as the engine reports
    // their `pref` records.
    final serverPrefs = ServerPrefsController(engine);

    // The safety preferences (M4 plan M4), in settings.json and, for
    // synced servers, their read-only switches and marks in their `pref`
    // records (M5 plan M06); applied to the engine now, since it starts
    // with every server observe-only, and on every change.
    final safety = safetyFromSettings(
      settings,
      engine,
      labelOf: (serverId) =>
          fleet.servers
              .where((server) => server.id == serverId)
              .firstOrNull
              ?.displayName ??
          serverId,
      listed: (serverId) =>
          fleet.servers.any((server) => server.id == serverId),
      prefs: serverPrefs,
    );

    final adminRearm = AdminRearm(
      engine: engine,
      admin: admin,
      remembered: adminMemory,
      visibleServers: monitoring.visibleServers,
      safety: safety,
      appLock: appLock,
    );

    // The device name the host syslog line gives (SAF-13, M5 plan Q6),
    // device-local in settings.json and applied to the engine now, since
    // it names no device until told.
    final deviceName = DeviceNameController(
      stored: settings.deviceName,
      fallback: defaultDeviceName(defaultTargetPlatform),
      apply: (name) {
        try {
          engine.send(SetDeviceName(name));
        } on StateError {
          // A stopped engine runs nothing; the next run tells its own.
        }
      },
      save: settings.setDeviceName,
    );

    // The "sync passwords" switch (SYN-02), device-local in settings.json
    // and applied to the engine now, since it starts with the switch off.
    final syncSecrets = SyncSecretsController(
      syncSecrets: settings.syncSecrets,
      apply: (enabled) {
        try {
          engine.send(SetSyncSecrets(enabled: enabled));
        } on StateError {
          // A stopped engine syncs nothing; the next run tells its own.
        }
      },
      save: settings.setSyncSecrets,
    );

    // CRED-05's recovery settings over the engine's vault, with the file
    // panels beside it. The status reloads when the app lock releases a
    // keystore that was locked at launch.
    final recovery = RecoveryController(engine, PlatformRecoveryFiles());
    void refreshRecovery() {
      if (!appLock.locked) recovery.refreshAfterUnlock();
    }

    appLock.addListener(refreshRecovery);

    // The quarantine diff at startup: the engine needs the keystore above
    // to read the account's host-key records, so the read follows it.
    unawaited(sync.readPinConflicts());

    settingsWindow = settingsWindowHostFor(
      defaultTargetPlatform,
      appearance: appearance,
      announcements: announcements,
      thresholds: thresholds,
      deviceName: deviceName,
      appVersion: appVersion,
      monitorSet: fleet.monitorSettings,
      safety: safety,
      appLock: appLock,
      syncSecrets: syncSecrets,
      pinPublication: pinPublication,
      pinConflicts: sync,
      accountSize: sync.accountSize,
      syncSignIn: sync,
      signOut: SyncSignOut(sync, fleet),
      cadence: cadence,
      cadenceCaps: cadenceCaps,
      adminMemory: adminMemory,
      logDisplay: logDisplay,
      editorDisplay: editorDisplay,
      timeDisplay: timeDisplay,
      recovery: recovery,
      updateChecks: updates,
      replacing: settingsWindow,
    );

    return _EngineRun(
      engine: engine,
      app: KlabautermannApp(
        fleet: fleet,
        monitoring: monitoring,
        prompts: prompts,
        appearance: appearance,
        coverage: coverage,
        announcements: announcements,
        thresholds: thresholds,
        cadence: cadence,
        pinnedServices: pinnedServices,
        powerWaits: powerWaits,
        overviewLayout: overviewLayout,
        fleetDensity: fleetDensity,
        cadenceCaps: cadenceCaps,
        adminMemory: adminMemory,
        deviceName: deviceName,
        safety: safety,
        appLock: appLock,
        syncSecrets: syncSecrets,
        pinPublication: pinPublication,
        recovery: recovery,
        admin: admin,
        alerts: alerts,
        alertRules: alertRules,
        snippets: snippets,
        logDisplay: logDisplay,
        editorDisplay: editorDisplay,
        timeDisplay: timeDisplay,
        alertNotifications: alertNotifications,
        operations: operations,
        dockerNotice: dockerNotice,
        updates: updates,
        sync: sync,
        serverEditor: serverEditor,
        settingsIssue: settings.issue,
        importStoreIssue: importStoreIssue,
        syncStoreIssues: engine.ready.syncStoreIssues,
        instanceLockIssue: instanceLockIssue,
        engineHealth: engineHealth,
        openSettingsWindow: settingsWindow?.open,
        toolbarBand: toolbarBand,
        appVersion: appVersion,
        handOff: handOff,
        navigation: WorkspaceNavigation(fleet),
        windowPanes: windowPanes,
        undoHistory: undoHistory,
      ),
      // In the reverse order of the above, once the widgets over them are
      // gone. Whatever outlives the run (the stores, the lock, the
      // settings window) only loses this run's listeners.
      disposers: [
        () => appLock.removeListener(refreshRecovery),
        recovery.dispose,
        adminRearm.dispose,
        safety.dispose,
        serverPrefs.dispose,
        () => cadenceCaps.removeListener(applyCadenceCaps),
        powerWaits.dispose,
        () => cadence.removeListener(applyCadence),
        runQuitGuard.dispose,
        serverEditor.dispose,
        sync.dispose,
        pinPublication.dispose,
        operations.dispose,
        ?badge?.dispose,
        alertNotifications.dispose,
        snippets.dispose,
        alertRules.dispose,
        alerts.dispose,
        admin.dispose,
        prompts.dispose,
        monitoring.dispose,
        dockerEndpointChoices.dispose,
        fleet.dispose,
      ],
    );
  }

  // The first run, and a new one each time an engine stops by itself
  // (owner decision 3): the app tree remounts on the new controllers and
  // the user is told.
  final runs = EngineRestarter<_EngineRun>(
    first: startRun(engine),
    spawn: spawnEngine,
    build: startRun,
    health: engineHealth,
    quitting: () => quitting,
  );

  runApp(
    ValueListenableBuilder<_EngineRun>(
      valueListenable: runs.current,
      builder: (context, run, _) => run.app,
    ),
  );
  // The launch-time check fires beside the window bring-up: the banner
  // mounts whenever the answer lands, and a failure here (no package
  // info, no network) simply leaves it absent.
  unawaited(_checkForUpdate(updates, appVersion));
}

/// Ask the controller to compare the running version against GitHub's
/// latest release tag. Best-effort; a failure must never affect startup.
Future<void> _checkForUpdate(
  UpdateCheckController updateCheck,
  String? appVersion,
) async {
  if (appVersion == null) return;
  try {
    await updateCheck.checkForUpdate(appVersion);
  } catch (_) {
    // The update check is best-effort; a failure must never affect startup.
  }
}

/// One engine run and what main built over it: the app to show and what
/// to end once it is replaced.
final class _EngineRun implements EngineRun {
  _EngineRun({
    required this.engine,
    required this.app,
    required this._disposers,
  });

  @override
  final IsolateEngineClient engine;

  /// The app over this run's controllers; a new run's remounts the tree.
  final KlabautermannApp app;

  final List<void Function()> _disposers;

  @override
  void dispose() {
    for (final dispose in _disposers) {
      try {
        dispose();
      } on Object catch (error, stack) {
        // One controller that fails to let go must not keep the others.
        debugPrint('Ending an engine run: $error\n$stack');
      }
    }
  }
}
