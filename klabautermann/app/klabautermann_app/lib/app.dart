import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:ghost_keystore/app_lock.dart'
    show AppLockController, AppLockGateModel;
import 'package:ghost_desktop/ghost_desktop.dart' show withMacosToolbarBand;
import 'package:ghost_ui/ghost_ui.dart'
    show
        GhostAppLockGate,
        GhostAppLockStrings,
        GhostUndoHistory,
        showCommandPalette;
import 'package:ghost_theme/ghost_theme.dart' show GhostTheme;
import 'package:ghost_update/ghost_update.dart';
import 'package:klabautermann_core/klabautermann_core.dart'
    show
        DeviceSettingsIssue,
        ImportStoreIssue,
        InstanceLockUnavailable,
        SyncStoreIssue;
import 'package:planchette_editor/l10n/editor_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

import 'controllers/admin_controller.dart';
import 'controllers/admin_memory.dart';
import 'controllers/alert_center.dart';
import 'controllers/alert_notifications.dart';
import 'controllers/alert_rules_controller.dart';
import 'controllers/log_display.dart';
import 'controllers/snippets_controller.dart';
import 'controllers/announcement_controller.dart';
import 'controllers/cadence_controller.dart';
import 'controllers/pinned_services.dart';
import 'controllers/power_waits.dart';
import 'controllers/fleet_density.dart';
import 'controllers/pin_publication_controller.dart';
import 'controllers/recovery_controller.dart' show RecoverySettings;
import 'controllers/safety_controller.dart';
import 'controllers/appearance_controller.dart';
import 'controllers/coverage_controller.dart';
import 'controllers/device_name.dart';
import 'controllers/docker_notice_controller.dart';
import 'controllers/editor_display.dart';
import 'controllers/engine_health.dart';
import 'controllers/fleet_controller.dart';
import 'controllers/monitoring_controller.dart';
import 'controllers/operations_controller.dart';
import 'controllers/prompt_controller.dart';
import 'controllers/server_editor_controller.dart';
import 'controllers/overview_layout.dart';
import 'controllers/sync_controller.dart';
import 'controllers/sync_secrets_controller.dart';
import 'controllers/sync_sign_out.dart' show SyncSignOut;
import 'controllers/threshold_controller.dart';
import 'controllers/time_display.dart';
import 'controllers/window_panes.dart';
import 'l10n/app_localizations.dart';
import 'services/settings_window/settings_window_link.dart';
import 'services/hand_off.dart' show HandOffLauncher;
import 'theme/app_theme.dart';
import 'ui/engine_health_notice.dart';
import 'ui/actions/action_entry.dart' show OperationsScope;
import 'ui/actions/action_preview.dart' show ActionResultToasts;
import 'ui/app_undo.dart' show UndoHistoryScope;
import 'ui/overview_cards.dart' show OverviewLayoutScope;
import 'ui/power.dart' show PowerWaitsScope;
import 'ui/quick_actions.dart' show PinnedServicesScope;
import 'ui/fleet_board.dart' show FleetDensityScope;
import 'ui/adaptive_shell.dart';
import 'ui/admin_mode_chip.dart' show AdminScope;
import 'ui/alert_notifications.dart' show AlertNotificationsScope;
import 'ui/alert_rules.dart' show AlertRulesScope;
import 'ui/logs/log_view.dart' show LogDisplayScope;
import 'ui/snippets.dart' show SnippetsScope;
import 'ui/alerts.dart' show AlertScope;
import 'ui/docker/docker_panel.dart' show DockerNoticeScope;
import 'ui/edit/editor_display_scope.dart' show EditorDisplayScope;
import 'ui/hand_off_actions.dart' show HandOffScope;
import 'ui/keyboard_map.dart';
import 'ui/menus/app_commands.dart';
import 'ui/menus/app_menu_host.dart';
import 'ui/palette.dart';
import 'ui/prompts/prompt_host.dart';
import 'ui/server_editing.dart';
import 'ui/server_safety.dart' show SafetyScope;
import 'ui/server_surfaces.dart' show AppActivityReporter;
import 'ui/settings_page.dart';
import 'ui/startup_issue_notice.dart';
import 'ui/threshold_announcer.dart' show AnnouncementScope;
import 'ui/threshold_scope.dart' show ThresholdScope;
import 'ui/time_display.dart' show TimeDisplayScope;
import 'ui/workspace_navigation.dart';

/// The settings route's name: Settings on phones, and on a desktop whose
/// runner cannot open the settings window (D32).
const String kSettingsRoute = '/settings';

/// The app navigator: the quit guard's confirm dialog, raised from the
/// window lifecycle's `confirmClose`, needs its context and has none of
/// the callers' own (03 §4.10, Séance's navigatorKey).
final appNavigatorKey = GlobalKey<NavigatorState>();

/// The app-level dialogs that open at most once at a time.
enum _DialogKind { palette, keyboardMap, settingsRoute }

/// The composition root's view (03 §10.1): one `MaterialApp` whose only
/// rebuild input is [AppearanceController]; fleet, monitoring and prompt
/// changes reach surfaces through their own listenables.
class KlabautermannApp extends StatelessWidget {
  const KlabautermannApp({
    super.key,
    required this.fleet,
    required this.monitoring,
    required this.prompts,
    required this.appearance,
    required this.coverage,
    required this.announcements,
    this.thresholds,
    this.cadence,
    this.pinnedServices,
    this.powerWaits,
    this.overviewLayout,
    this.fleetDensity,
    this.cadenceCaps,
    this.adminMemory,
    this.deviceName,
    this.safety,
    this.appLock,
    this.syncSecrets,
    this.pinPublication,
    this.recovery,
    this.admin,
    this.alerts,
    this.alertRules,
    this.snippets,
    this.logDisplay,
    this.editorDisplay,
    this.timeDisplay,
    this.alertNotifications,
    this.operations,
    required this.dockerNotice,
    this.updates,
    this.sync,
    this.serverEditor,
    this.settingsIssue,
    this.importStoreIssue,
    this.syncStoreIssues = const [],
    this.instanceLockIssue,
    this.engineHealth,
    this.openSettingsWindow,
    this.toolbarBand,
    this.appVersion,
    this.handOff,
    this.navigation,
    required this.windowPanes,
    required this.undoHistory,
  });

  final FleetController fleet;
  final MonitoringController monitoring;

  /// The engine's prompts, which [PromptHost] shows over every route.
  final PromptController prompts;
  final AppearanceController appearance;

  /// Whether the first-run coverage card still shows (03 §9.5 item 1).
  /// Like [appearance], it outlives an engine run.
  final CoverageController coverage;

  /// Whether threshold-band changes are announced (A11Y-15, D60); like
  /// [appearance], it outlives an engine run.
  final AnnouncementController announcements;

  /// The polling budget (SAF-19) in Settings; null in tests that leave it
  /// out.
  final CadenceController? cadence;

  /// OV-08's pinned services, for the Overview's quick actions and the
  /// unit pages' pins; null in tests that leave them out.
  final PinnedServicesController? pinnedServices;

  /// SYS-03's waits after power actions, shared by the System tab and the
  /// Overview's quick actions so a wait outlasts both and admin mode.
  final PowerWaits? powerWaits;

  /// OV-06's Overview cards; null in tests that leave them out, which see
  /// the standard layout.
  final OverviewLayoutController? overviewLayout;

  /// FL-08's fleet board layout, for the desktop workspace while no
  /// server is open; null in tests that leave it out, which keep the
  /// workspace's invitation.
  final FleetDensityController? fleetDensity;

  /// The per-server caps (SAF-19) in Settings > Servers; null in tests
  /// that leave them out.
  final CadenceCapsController? cadenceCaps;

  /// FL-16's per-server admin memory in Settings > Servers; null in tests
  /// that leave it out.
  final AdminMemoryController? adminMemory;

  /// The safety preferences the engine enforces (M4 plan M4); like
  /// [appearance], they outlive an engine run. Null in tests that leave
  /// safety out: Settings then shows its placeholder and the server header
  /// neither the Safety menu nor its notices.
  final SafetyController? safety;

  /// The app lock (SAF-20), whose screen covers every route while locked;
  /// null in tests that leave it out.
  final AppLockController? appLock;

  /// OV-11's threshold bands; like [appearance], they outlive an engine
  /// run. Null in tests that leave them out, where every metric takes the
  /// default bands and the Alerts settings tab is a placeholder.
  final ThresholdController? thresholds;

  /// The device name the host syslog line gives (M5 plan Q6); like
  /// [appearance], it outlives an engine run. Null in tests that leave it
  /// out, where General settings show no device name.
  final DeviceNameController? deviceName;

  /// The device's "sync passwords" switch (SYN-02); like [appearance], it
  /// outlives an engine run. Null in tests that leave it out, where the
  /// Sync settings tab is a placeholder.
  final SyncSecretsController? syncSecrets;

  /// The host key sharing assertion (M5 plan M07), one engine run's like
  /// [sync]; null in tests that leave it out.
  final PinPublicationController? pinPublication;

  /// CRED-05's recovery code section in Settings > Sync, one engine run's
  /// like [fleet]; null in tests that leave it out, where the section is
  /// absent.
  final RecoverySettings? recovery;

  /// Admin mode per server (03 §8.2), one engine run's like [fleet]. Null
  /// in tests that leave it out, where the header shows no admin chip.
  final AdminController? admin;

  /// The in-app alerts the engine's rules raise (ALR-01), one engine run's
  /// like [fleet]. Null in tests that leave it out, where the fleet shows
  /// no alert notice or badges.
  final AlertCenter? alerts;

  /// The account's alert rules and their editor (ALR-01), one engine
  /// run's like [fleet]. Null in tests that leave it out, where no surface
  /// offers the rules page.
  final AlertRulesController? alertRules;

  /// Séance's synced snippets (AUT-01), one engine run's like [fleet].
  /// Null in tests that leave it out, where no surface offers them.
  final SnippetsController? snippets;

  /// Every log view's text size and wrapping (A11Y-12), set in Settings >
  /// General; null in tests that leave it out, where logs keep their
  /// defaults.
  final LogDisplayController? logDisplay;

  /// Every file editor's font and text size (03 §8.5), set in Settings →
  /// Appearance; null in tests that leave it out, where the editors keep
  /// their defaults.
  final EditorDisplayController? editorDisplay;

  /// Which zone server times show in (A11Y-07), set in Settings >
  /// General; null in tests that leave it out, where every time shows in
  /// the device's zone.
  final TimeDisplayController? timeDisplay;

  /// Raised alerts' system notifications (ALR-01), one engine run's like
  /// [fleet]. Null in tests that leave it out, where no surface offers
  /// the switch.
  final AlertNotificationsController? alertNotifications;

  /// Previews and runs of actions (03 §8.5), one engine run's like
  /// [fleet]. Null in tests that leave it out, where no action can run.
  final OperationsController? operations;

  /// Whether the Docker tab still shows SAF-08's notice on this device
  /// (03 §8.4); like [appearance], it outlives an engine run.
  final DockerNoticeController dockerNotice;

  /// The update check's session state (c3 §shells, D19/D23); null in tests
  /// that leave it out, where no update banner shows.
  final UpdateCheckController? updates;

  /// Opens hand-offs to Séance and Poltergeist (X-03, X-04, X-10); null in
  /// tests that leave it out, where no hand-off is offered.
  final HandOffLauncher? handOff;

  /// Where the command palette sends the desktop workspace (PLT-07);
  /// without it the app offers no palette.
  final WorkspaceNavigation? navigation;

  /// The desktop shell's side panes, kept per device in settings.json by
  /// the composition root; in-memory in tests that construct one.
  final WindowPanesController windowPanes;

  /// The app's own undo history (K3): one for the run, holding pin and
  /// alert-rule changes; `edit.undo`/`edit.redo` and the delete toast's
  /// Undo action step it.
  final GhostUndoHistory undoHistory;

  /// The sync account (03 §4.3), one engine run's like [fleet]; null in
  /// tests that leave sync out, which shows the sync control idle.
  final SyncController? sync;

  /// In-app server editing over the engine (FL-03), one engine run's like
  /// [sync]. Editing is offered only with both and an enrolled account
  /// (P16); null in tests that leave it out.
  final ServerEditorController? serverEditor;

  /// What went wrong opening `settings.json`, told once at startup.
  final DeviceSettingsIssue? settingsIssue;

  /// What went wrong when the engine loaded `ssh_config_imports.json`,
  /// told once at startup beside [settingsIssue].
  final ImportStoreIssue? importStoreIssue;

  /// What was wrong with the engine's sync state files at start (03
  /// §4.10), told once beside [importStoreIssue].
  final List<SyncStoreIssue> syncStoreIssues;

  /// Why the instance lock could not be taken, told once at startup: this
  /// desktop instance runs without the guard against a second one.
  final InstanceLockUnavailable? instanceLockIssue;

  /// What the engine reports about its own health, which the home route
  /// tells the user; null where the app runs without it.
  final EngineHealth? engineHealth;

  /// Opens Settings in its own window; null on phones, where Settings is
  /// [kSettingsRoute].
  final OpenSettingsWindow? openSettingsWindow;

  /// Whether the macOS unified toolbar band shows, when the window has the
  /// integrated titlebar (`installMacosTitlebar`); null everywhere else,
  /// and then no surface reserves a band.
  final ValueListenable<bool>? toolbarBand;

  /// The running build's version for the About dialog and Settings >
  /// General (`readAppVersion`); null when the platform could not tell,
  /// and in tests that leave it out.
  final String? appVersion;

  /// The settings window where there is one, otherwise the route. A window
  /// that cannot open falls back to the route, so Settings stays reachable,
  /// whatever it fails with (an error too, as Séance's fallback does).
  Future<void> _openSettings(BuildContext context) async {
    final openWindow = openSettingsWindow;
    if (openWindow != null) {
      try {
        if (await openWindow(SettingsTab.general)) return;
      } on Object catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            context: ErrorDescription('while opening the settings window'),
          ),
        );
      }
    }
    if (!context.mounted) return;
    unawaited(
      _openOnce(
        _DialogKind.settingsRoute,
        () => Navigator.of(context).pushNamed(kSettingsRoute),
      ),
    );
  }

  /// The dialogs this run has up. The native macOS menu stays live under a
  /// modal, so a second request for the same dialog is ignored instead of
  /// stacking a copy. Keyed by the run's fleet, so each app instance (and
  /// each test) has its own.
  static final _openDialogs = Expando<Set<_DialogKind>>();

  Future<void> _openOnce(_DialogKind kind, Future<void> Function() open) async {
    final opened = _openDialogs[fleet] ??= {};
    if (!opened.add(kind)) return;
    try {
      await open();
    } finally {
      opened.remove(kind);
    }
  }

  /// [child] under the run results' toasts, which need the navigator's
  /// overlay above them; as it is without operations.
  Widget _withResultToasts(Widget child) => switch (operations) {
    final operations? => ActionResultToasts(
      operations: operations,
      child: child,
    ),
    null => child,
  };

  @override
  Widget build(BuildContext context) {
    // Controllers last one engine run (D44), and routes and surfaces keep
    // the ones they were built with, so new ones remount the whole tree:
    // every surface then opens and subscribes on the new engine.
    return _RemountOnChange(
      identity: (fleet, monitoring, prompts),
      // On phones the engine pauses sampling while the user cannot see the
      // app (03 §6.4); the reporter tells it when that changes.
      child: AppActivityReporter(
        monitoring: monitoring,
        child: _buildApp(context),
      ),
    );
  }

  /// Server editing, when both its controllers are given.
  ServerEditing? get _serverEditing => switch ((serverEditor, sync)) {
    (final editor?, final sync?) => ServerEditing(
      editor: editor,
      sync: sync,
      fleet: fleet,
    ),
    _ => null,
  };

  Widget _buildApp(BuildContext context) {
    return ListenableBuilder(
      listenable: appearance,
      builder: (context, _) {
        // Built through ghost_theme the way Séance draws its MaterialApp
        // (03 D9): the extensions shared widgets read come with it.
        final themes = GhostTheme.forAppearance(
          klabautermannThemeStyle,
          appearance.value,
        );
        return MaterialApp(
          navigatorKey: appNavigatorKey,
          onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.localizationsDelegates,
            EditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: themes.theme,
          darkTheme: themes.darkTheme,
          themeMode: themes.themeMode,
          // The band is reserved above every route, so nothing
          // interactive lands under the traffic lights. The Overview reads
          // the announcement switch, and the Docker tab its notice, on
          // every route, the phone's pushed server screen included.
          builder: (context, child) {
            final banded = withMacosToolbarBand(
              toolbarBand,
              child: EscapeGoesBack(child: child!),
            );
            final withDensity = switch (fleetDensity) {
              final density? => FleetDensityScope(
                density: density,
                child: banded,
              ),
              null => banded,
            };
            final withPins = switch (pinnedServices) {
              final pins? => PinnedServicesScope(
                pins: pins,
                child: withDensity,
              ),
              null => withDensity,
            };
            final withWaits = switch (powerWaits) {
              final waits? => PowerWaitsScope(waits: waits, child: withPins),
              null => withPins,
            };
            final withLayout = switch (overviewLayout) {
              final layout? => OverviewLayoutScope(
                layout: layout,
                child: withWaits,
              ),
              null => withWaits,
            };
            final scoped = DockerNoticeScope(
              notice: dockerNotice,
              child: AnnouncementScope(
                announce: announcements,
                openSettings: (context) => unawaited(_openSettings(context)),
                child: switch (thresholds) {
                  final thresholds? => ThresholdScope(
                    thresholds: thresholds,
                    child: withLayout,
                  ),
                  null => withLayout,
                },
              ),
            );
            final withOperations = switch (operations) {
              final operations? => OperationsScope(
                operations: operations,
                child: scoped,
              ),
              null => scoped,
            };
            final withAdmin = switch (admin) {
              final admin? => AdminScope(admin: admin, child: withOperations),
              null => withOperations,
            };
            final withSafety = switch (safety) {
              final safety? => SafetyScope(safety: safety, child: withAdmin),
              null => withAdmin,
            };
            final withEditing = switch (_serverEditing) {
              final editing? => ServerEditingScope(
                editing: editing,
                child: withSafety,
              ),
              null => withSafety,
            };
            final withRules = switch (alertRules) {
              final rules? => AlertRulesScope(rules: rules, child: withEditing),
              null => withEditing,
            };
            final withSnippets = switch (snippets) {
              final snippets? => SnippetsScope(
                snippets: snippets,
                child: withRules,
              ),
              null => withRules,
            };
            final withLogDisplay = switch (logDisplay) {
              final display? => LogDisplayScope(
                display: display,
                child: withSnippets,
              ),
              null => withSnippets,
            };
            final withEditorDisplay = switch (editorDisplay) {
              final display? => EditorDisplayScope(
                display: display,
                child: withLogDisplay,
              ),
              null => withLogDisplay,
            };
            final withTimeDisplay = switch (timeDisplay) {
              final display? => TimeDisplayScope(
                display: display,
                serverProfile: monitoring.profileFor,
                child: withEditorDisplay,
              ),
              null => withEditorDisplay,
            };
            final withNotifications = switch (alertNotifications) {
              final notifications? => AlertNotificationsScope(
                notifications: notifications,
                child: withTimeDisplay,
              ),
              null => withTimeDisplay,
            };
            final withAlerts = switch (alerts) {
              final alerts? => AlertScope(
                alerts: alerts,
                child: withNotifications,
              ),
              null => withNotifications,
            };
            final withHandOff = switch (handOff) {
              final handOff? => HandOffScope(
                launcher: handOff,
                child: withAlerts,
              ),
              null => withAlerts,
            };
            // The app's undo history is one for the run (K3); the alert
            // rules and the fleet rows record on it through this scope.
            return UndoHistoryScope(
              history: undoHistory,
              child: switch (appLock) {
                final appLock? => GhostAppLockGate(
                  model: AppLockGateModel(appLock),
                  strings: GhostAppLockStrings(
                    title: AppLocalizations.of(context).appLockTitle,
                    detail: AppLocalizations.of(context).appLockDetail,
                    unlock: AppLocalizations.of(context).appLockUnlock,
                    failed: AppLocalizations.of(context).appLockFailed,
                    unavailable: AppLocalizations.of(
                      context,
                    ).appLockUnavailable,
                  ),
                  child: withHandOff,
                ),
                null => withHandOff,
              },
            );
          },
          // The shell's settings callback and the menus' commands need a
          // context under the MaterialApp's Navigator; the
          // ListenableBuilder's own context sits above it.
          home: StartupIssueNotice(
            settingsIssue: settingsIssue,
            importStoreIssue: importStoreIssue,
            syncStoreIssues: syncStoreIssues,
            instanceLockIssue: instanceLockIssue,
            // The home route stays mounted under every other route, so
            // its dialogs come up over Settings too.
            child: EngineHealthNotice(
              health: engineHealth,
              child: PromptHost(
                prompts: prompts,
                labelOf: (serverId) =>
                    fleet.servers
                        .where((server) => server.id == serverId)
                        .firstOrNull
                        ?.displayName ??
                    serverId,
                child: _withResultToasts(
                  Builder(
                    builder: (context) {
                      void openSettings() => unawaited(_openSettings(context));
                      // The update banner's View Release opens the release
                      // page in the browser; null where there is no check.
                      final openRelease = updates == null
                          ? null
                          : (Uri url) => launchUrl(
                              url,
                              mode: LaunchMode.externalApplication,
                            );
                      // The desktop menus and their shortcuts (03 §10.2),
                      // from the one command registry.
                      final platform = Theme.of(context).platform;
                      final navigation = this.navigation;
                      late final List<AppCommand> commands;
                      commands = buildAppCommands(
                        platform: platform,
                        fleet: fleet,
                        onOpenSettings: openSettings,
                        appVersion: appVersion,
                        panes: windowPanes,
                        undoHistory: undoHistory,
                        onOpenPalette: navigation == null
                            ? null
                            : (context) => _openOnce(_DialogKind.palette, () {
                                final l10n = AppLocalizations.of(context);
                                return showCommandPalette(
                                  context,
                                  paletteCommands(
                                    l10n: l10n,
                                    platform: platform,
                                    context: context,
                                    actions: commands,
                                    fleet: fleet,
                                    monitoring: monitoring,
                                    navigation: navigation,
                                  ),
                                  strings: paletteStrings(l10n),
                                );
                              }),
                        onOpenPanel: navigation == null
                            ? null
                            : (context, panel) {
                                // A narrow window's phone shell has no
                                // workspace tabs to switch.
                                final selected = fleet.selectedServer;
                                if (selected == null ||
                                    !showsDesktopShell(context)) {
                                  return;
                                }
                                navigation.openPanel(selected.id, panel);
                              },
                        onShowKeyboardMap: (context) => _openOnce(
                          _DialogKind.keyboardMap,
                          () => showKeyboardMap(context),
                        ),
                        updates: updates,
                        onOpenRelease: openRelease,
                      );
                      return AppMenuHost(
                        // Pane checks and undo labels follow their
                        // listenables beside the fleet's command state,
                        // and the commands the lock holds back follow it.
                        listenable: Listenable.merge([
                          fleet,
                          windowPanes,
                          undoHistory,
                          ?appLock,
                        ]),
                        locked: switch (appLock) {
                          final appLock? => () => appLock.locked,
                          null => null,
                        },
                        commands: commands,
                        // The add verbs follow the enrollment (P16).
                        child: KeyboardMapScope(
                          commandKeys: (context) => commandKeyboardMap(
                            AppLocalizations.of(context),
                            platform,
                            [
                              for (final command in commands)
                                if (command.enabled()) command,
                            ],
                          ),
                          child: ListenableBuilder(
                            listenable: Listenable.merge([?sync]),
                            builder: (context, _) => AdaptiveShell(
                              fleet: fleet,
                              monitoring: monitoring,
                              navigation: navigation,
                              coverage: coverage,
                              onOpenSettings: openSettings,
                              updates: updates,
                              openRelease: openRelease,
                              sync: sync,
                              panes: windowPanes,
                              onAddServer: switch (_serverEditing) {
                                final editing? when editing.enabled =>
                                  () => unawaited(
                                    openServerEditor(context, editing),
                                  ),
                                _ => null,
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          routes: {
            kSettingsRoute: (_) => SettingsPage(
              appearance: appearance,
              announcements: announcements,
              thresholds: thresholds,
              cadence: cadence,
              cadenceCaps: cadenceCaps,
              adminMemory: adminMemory,
              logDisplay: logDisplay,
              editorDisplay: editorDisplay,
              timeDisplay: timeDisplay,
              deviceName: deviceName,
              appVersion: appVersion,
              monitorSet: fleet.monitorSettings,
              safety: safety,
              appLock: appLock,
              syncSecrets: syncSecrets,
              syncSignIn: sync,
              updateChecks: updates,
              pinPublication: pinPublication,
              pinConflicts: sync,
              accountSize: sync?.accountSize,
              recovery: recovery,
              signOut: switch (sync) {
                final sync? => SyncSignOut(sync, fleet),
                null => null,
              },
            ),
          },
        );
      },
    );
  }
}

/// Remounts [child] when [identity] changes, across two frames: the first
/// shows nothing and disposes the old tree as it ends, and the next mounts
/// the new one. A swap within one frame would mount the new tree while the
/// old one is only deactivated, but some platform state has one owner at a
/// time: macOS's [PlatformMenuBar] asserts on a second bar, and the old
/// bar's dispose would clear the native menus the new one had just set.
/// The blank frame only comes with new controllers, an engine restart.
class _RemountOnChange extends StatefulWidget {
  const _RemountOnChange({required this.identity, required this.child});

  final Object identity;
  final Widget child;

  @override
  State<_RemountOnChange> createState() => _RemountOnChangeState();
}

class _RemountOnChangeState extends State<_RemountOnChange> {
  bool _clearing = false;

  @override
  void didUpdateWidget(_RemountOnChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.identity == oldWidget.identity) return;

    _clearing = true;
    // Post-frame callbacks run after the frame has disposed what it
    // unmounted, so the old tree is gone when the new one builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _clearing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_clearing) return const SizedBox.shrink();
    return widget.child;
  }
}
