// The desktop Settings window's whole app. Its engine starts the same `main`
// as the app's with [settingsWindowArgument], and `main` hands over to this
// instead of starting a second Poltergeist: no stores, no engine session, no
// window lifecycle — only the Settings sections over the app's models,
// reached through the link (services/settings_window/).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:planchette_editor/l10n/editor_localizations.dart';

import 'l10n/app_localizations.dart';
import 'services/settings_window/remote_settings.dart';
import 'theme/app_appearance.dart';
import 'theme/app_theme.dart';
import 'ui/settings/settings_screen.dart';

Future<void> runSettingsWindow() async {
  RemoteSettings? remote;
  try {
    remote = await RemoteSettings.connect();
  } on Object catch (error, stackTrace) {
    // Started without the app to answer; the window says so. Reported too,
    // so a broken handshake is told apart from a window started by hand.
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stackTrace),
    );
  }
  runApp(SettingsWindowApp(remote: remote));
}

class SettingsWindowApp extends StatefulWidget {
  const SettingsWindowApp({super.key, required this.remote});

  /// Null when the app did not answer.
  final RemoteSettings? remote;

  @override
  State<SettingsWindowApp> createState() => _SettingsWindowAppState();
}

class _SettingsWindowAppState extends State<SettingsWindowApp> {
  /// Hands a request to quit the application to the app's isolate, whose
  /// quit guard and exit flush decide it: see
  /// [RemoteSettings.requestAppExit].
  AppLifecycleListener? _exitRequests;

  @override
  void initState() {
    super.initState();
    final remote = widget.remote;
    if (remote != null) {
      _exitRequests = AppLifecycleListener(
        onExitRequested: remote.requestAppExit,
      );
    }
  }

  @override
  void dispose() {
    _exitRequests?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = widget.remote;
    if (remote == null) {
      return _app(poltergeistInitialAppearance, const _Unreachable());
    }
    // Outside the theme's builder, which then only swaps the MaterialApp's
    // themes: the screen showing is the one an edit came from, and it keeps
    // its state through the change.
    final home = ListenableBuilder(
      listenable: Listenable.merge([remote, remote.page, remote.appLock]),
      builder: (context, _) {
        final page = remote.page.value;
        if (remote.lost) return const _Unreachable();
        // A locked app's settings stay behind its lock screen (cred-05).
        if (remote.appLock.locked) return const _Locked();
        return page == null
            // Hidden: no screen, so nothing typed into it outlives the
            // window being closed.
            ? const Scaffold()
            : SettingsScreen(
                key: ValueKey(page.generation),
                presentation: SettingsPresentation.window,
                sections: () => _sectionsOf(remote),
                changes: remote,
                initialTab: page.tab,
                tabRequests: remote.tabRequests,
              );
      },
    );
    // Drawn in the app's theme, from the snapshots: the window is part of
    // the app, and the Appearance tab is judged by looking at it. Rebuilt
    // only when a snapshot moves the theme.
    return ValueListenableBuilder<AppAppearance>(
      valueListenable: remote.theme,
      builder: (context, value, _) => _app(value, home),
    );
  }

  /// The window's copies of the app's models, as the screen reads them.
  static SettingsSections _sectionsOf(RemoteSettings remote) =>
      SettingsSections(
        general: remote.general,
        appLock: remote.offersAppLock ? remote.appLock : null,
        directoryGrouping: remote.directoryGrouping,
        appearance: remote.appearance,
        editorTextSize: remote.editorTextSize,
        editorFont: remote.editorFont,
        doubleClickAction: remote.doubleClickAction,
        editors: remote.editors,
        pickEditor: remote.pickEditor,
        previewDownloads: remote.previewDownloads,
        backup: remote.backup,
        recovery: remote.recovery,
        gate: remote.gate,
      );

  static Widget _app(AppAppearance appearance, Widget home) {
    final themes = poltergeistThemesFor(appearance);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).settingsTitle,
      theme: themes.theme,
      darkTheme: themes.darkTheme,
      themeMode: themes.themeMode,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        EditorLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );
  }
}

/// What the window shows while the app is locked: its settings wait for
/// the unlock in the app's own window.
class _Locked extends StatelessWidget {
  const _Locked();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              Text(
                l10n.appLockTitle,
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              Text(l10n.settingsWindowLocked, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the window shows when it has no app to talk to.
class _Unreachable extends StatelessWidget {
  const _Unreachable();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            AppLocalizations.of(context).settingsWindowUnreachable,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
