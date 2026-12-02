import 'dart:async';
import 'dart:io' show Platform;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:ghost_keystore/app_lock.dart'
    show AppLockController, AppLockGateModel;
import 'package:path/path.dart' as paths;
import 'package:poltergeist_core/poltergeist_core.dart';
import 'package:ghost_ui/ghost_ui.dart'
    show
        GhostChordBinding,
        GhostChordScope,
        GhostCommandRow,
        GhostAppLockGate,
        GhostAppLockStrings,
        GhostCommandSpec,
        GhostMenu,
        GhostMenuDivider,
        GhostMenuItem,
        GhostMenuRow,
        GhostSubmenuRow,
        PaletteCommand,
        formatShortcutActivator,
        ghostMenuBarChildren,
        ghostMenuSignature,
        ghostPlatformMenuGroups,
        showCommandPalette;
import 'package:ghost_update/ghost_update.dart' show UpdateCheckController;
import 'package:planchette_editor/planchette_editor.dart'
    hide GhostMenuDivider, GhostMenuItem;
import 'package:url_launcher/url_launcher.dart' show launchUrl;

import 'l10n/app_localizations.dart';
import 'services/app_settings.dart';
import 'services/document_windows.dart';
import 'services/document_workspace.dart';
import 'services/recent_documents.dart';
import 'services/settings_dialog.dart';
import 'services/workspace_remote_files.dart';
import 'ui/workspace_servers_dialog.dart';
import 'ui/workspace_remote_folder_dialog.dart';
import 'ui/document_windows_root.dart';
import 'theme/planchette_theme.dart';
import 'widgets/disk_notice.dart';
import 'widgets/document_status_bar.dart';
import 'widgets/tab_strip.dart';
import 'widgets/update_banner.dart';
import 'widgets/folder_browser.dart';

/// The color the native window shows before the first Flutter frame. Must be
/// the same surface the app paints, or the window flashes a different color on
/// the way in.
Color windowBackdrop(Brightness brightness) =>
    planchetteTheme(brightness).scaffoldBackgroundColor;

/// Resolves the theme mode to the brightness the app will actually paint with,
/// so the window backdrop and the theme cannot disagree. Read the system
/// brightness through `PlatformDispatcher`, which needs no binding, because the
/// window is created before `runApp`.
///
/// `main` resolves the stored theme here, before the window exists: passing
/// one mode to [PlanchetteApp] and another here would bring the flash
/// straight back.
Brightness effectiveBrightness(ThemeMode mode) => switch (mode) {
  ThemeMode.light => Brightness.light,
  ThemeMode.dark => Brightness.dark,
  ThemeMode.system => PlatformDispatcher.instance.platformBrightness,
};

class PlanchetteApp extends StatelessWidget {
  const PlanchetteApp({
    super.key,
    required this.workspace,
    required this.settings,
    this.navigatorKey,
    this.window,
    this.menuSlot,
    this.onQuit,
    this.pickFolder,
    this.remoteFiles,
    this.appVersion,
    this.appLock,
    this.updates,
  });

  /// This window's documents. Equals `window.workspace` when [window] is
  /// set; standalone in the single-window tests that build the app directly.
  final DocumentWorkspace workspace;

  /// The user's choices, and the only place the theme, the text size and the
  /// indentation for new documents come from.
  final SettingsController settings;

  /// The window's navigator: dialogs and prompts open in it. Null in the
  /// one-window app, where dialogs take the app's own navigator.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// The window this app is one view of; null when there is only ever one
  /// window — under `flutter test`, say, where no runner hosts views.
  final DocumentWindow? window;

  /// macOS: the app's one native menu bar, published to while this window
  /// is the active one. Null keeps the in-window `PlatformMenuBar`.
  final MenuBarSlot? menuSlot;
  final Future<void> Function()? onQuit;
  final Future<String?> Function()? pickFolder;
  final Future<WorkspaceRemoteFiles> Function()? remoteFiles;

  /// The running build for Settings › About; null when the platform could
  /// not tell.
  final String? appVersion;

  /// The app lock every window shares; null runs without one, as the
  /// tests that build the app directly do. While it is locked, its screen
  /// covers this window's routes and dialogs, the hot-exit documents
  /// restored at launch included.
  final AppLockController? appLock;

  /// The launch update check every window shares: its banner shows above
  /// the documents and its switch in Settings. Null runs without one, as
  /// the tests that build the app directly do.
  final UpdateCheckController? updates;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => MaterialApp(
      title: _productName,
      localizationsDelegates: <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.localizationsDelegates,
        EditorLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorKey: navigatorKey ?? window?.navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: planchetteTheme(Brightness.light),
      darkTheme: planchetteTheme(Brightness.dark),
      themeMode: settings.value.themeMode,
      builder: switch (appLock) {
        null => null,
        final lock => (context, child) {
          final l10n = AppLocalizations.of(context);
          return GhostAppLockGate(
            model: AppLockGateModel(lock),
            strings: GhostAppLockStrings(
              title: l10n.appLockTitle,
              detail: l10n.appLockDetail,
              unlock: l10n.appLockUnlock,
              failed: l10n.appLockFailed,
              unavailable: l10n.appLockUnavailable,
            ),
            child: child!,
          );
        },
      },
      home: _DocumentShell(
        workspace: workspace,
        settings: settings,
        window: window,
        menuSlot: menuSlot,
        onQuit: onQuit,
        pickFolder: pickFolder,
        remoteFiles: remoteFiles,
        appVersion: appVersion,
        appLock: appLock,
        updates: updates,
      ),
    ),
  );
}

class _DocumentShell extends StatefulWidget {
  const _DocumentShell({
    required this.workspace,
    required this.settings,
    this.window,
    this.menuSlot,
    this.onQuit,
    this.pickFolder,
    this.remoteFiles,
    this.appVersion,
    this.appLock,
    this.updates,
  });
  final DocumentWorkspace workspace;
  final SettingsController settings;
  final DocumentWindow? window;
  final MenuBarSlot? menuSlot;
  final Future<void> Function()? onQuit;
  final Future<String?> Function()? pickFolder;
  final Future<WorkspaceRemoteFiles> Function()? remoteFiles;
  final String? appVersion;
  final AppLockController? appLock;
  final UpdateCheckController? updates;

  @override
  State<_DocumentShell> createState() => _DocumentShellState();
}

class _DocumentShellState extends State<_DocumentShell>
    implements DocumentWindowContent {
  DocumentWorkspace get workspace => widget.workspace;
  DocumentWindow? get window => widget.window;
  bool get mac => defaultTargetPlatform == TargetPlatform.macOS;
  bool get android => defaultTargetPlatform == TargetPlatform.android;
  bool get windows => defaultTargetPlatform == TargetPlatform.windows;

  /// Whether the app lock covers the window. Its gate keeps pointer, focus
  /// and semantics from the shell, but the macOS menu bar is native and
  /// reaches the shell regardless, so while locked every command but Quit
  /// is disabled there: Copy, Save As or a text tool must not reach a
  /// document nobody has unlocked.
  bool get _appLocked => widget.appLock?.locked ?? false;

  /// Native file drops are wired on the desktops; the mobile runners have
  /// no drop bridge, so the target stays unregistered there.
  static final bool _supportsDrop =
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;
  bool _dropping = false;
  bool _openingWorkspace = false;
  FocusNode? _lastTextFocus;

  /// desktop_drop reports a drag's exit from inside the widget update that
  /// disabled the target, where setState is illegal — and a platform drag
  /// event can land mid-frame regardless — so the flag writes first and a
  /// repaint is scheduled only when no build is running.
  void _dropHover(bool hovering) {
    if (_dropping == hovering) return;
    _dropping = hovering;
    final binding = WidgetsBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.idle) {
      setState(() {});
    } else {
      binding.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      // A callback added while post-frame callbacks already run only fires
      // on the next frame — request it so the repaint cannot be dropped.
      if (binding.schedulerPhase == SchedulerPhase.postFrameCallbacks) {
        binding.scheduleFrame();
      }
    }
  }

  /// The one readiness rule behind every document command and the toolbar.
  /// [DocumentWorkspace] refuses edits and saves for a tab that is still
  /// loading or that failed to load, so a control offering them anyway would
  /// accept the click and silently do nothing.
  bool get _documentReady {
    final tab = workspace.active;
    return tab != null &&
        !workspace.interactionLocked &&
        !tab.busy &&
        !tab.editor.isLoading &&
        tab.editor.error == null;
  }

  SettingsController get settings => widget.settings;

  int get _fontSize => settings.value.fontSize;

  /// View › Zoom steps through the sizes every Ghost editor shares.
  void _zoom(EditorZoom zoom) =>
      _setFontSize(EditorTextSize.zoomed(_fontSize, zoom));

  /// Zoom is a setting: it applies to every tab and outlasts the session.
  void _setFontSize(int size) =>
      unawaited(settings.update(settings.value.copyWith(fontSize: size)));

  bool _settingsOpen = false;

  /// Hides or shows the folder-workspace browser, a layout choice kept in
  /// the settings: hiding it leaves the workspace (and its channel) open,
  /// and a failed save reports through the settings' own error path.
  void _toggleSidebar() => unawaited(
    settings.update(
      settings.value.copyWith(sidebarVisible: !settings.value.sidebarVisible),
    ),
  );

  /// What the split view hands back once a resize settles; written while
  /// the drag itself stays local to the view.
  void _sidebarWidthSettled(double width) =>
      unawaited(settings.update(settings.value.copyWith(sidebarWidth: width)));

  /// The native macOS menu stays live under the dialog, so a second request
  /// is ignored, as the palette does; a second dialog on top would make the
  /// first one's Cancel restore the previewed values.
  Future<void> _showSettings() async {
    if (_settingsOpen || workspace.interactionLocked) return;
    _settingsOpen = true;
    try {
      await SettingsDialog.show(
        context,
        settings: settings,
        appVersion: widget.appVersion,
        appLock: widget.appLock,
        updates: widget.updates,
      );
    } finally {
      _settingsOpen = false;
    }
  }

  @override
  void initState() {
    super.initState();
    workspace.addListener(_changed);
    settings.addListener(_settingsChanged);
    workspace.toolHistory.addListener(_toolHistoryChanged);
    window?.attachContent(this);
    // Activation and the window list are the window registry's news, not
    // this workspace's: which shell publishes the macOS menu and which
    // window rows the Window menu lists both follow it.
    window?.owner.addListener(_changed);
    widget.appLock?.addListener(_appLockChanged);
    _applySettings();
    FocusManager.instance.addListener(_rememberTextFocus);
  }

  /// The window came forward remembering nothing (its first activation):
  /// focus goes to the document it is showing.
  @override
  void claimDefaultFocus() => workspace.active?.editor.restoreFocus();

  @override
  void didUpdateWidget(_DocumentShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appLock != widget.appLock) {
      oldWidget.appLock?.removeListener(_appLockChanged);
      widget.appLock?.addListener(_appLockChanged);
    }
    if (oldWidget.settings != settings) {
      oldWidget.settings.removeListener(_settingsChanged);
      settings.addListener(_settingsChanged);
      _settingsChanged();
    }
  }

  /// Push user choices into the workspace: indentation for new documents
  /// and save normalization for current and later editors.
  void _applySettings() {
    final value = settings.value;
    workspace.indentationPreference = value.indentation;
    workspace.saveOptions = value.saveOptions;
    workspace.saveAsFolders = value.saveAsFolders;
    workspace.onSavedToChosenPath = _rememberSaveAsFolder;
  }

  /// Remembers the folder a save just went to, for where Save As opens on
  /// documents that have none (A3). Android paths are provider identities,
  /// not folders, and its picker opens where the provider decides.
  void _rememberSaveAsFolder(String path) {
    if (android) return;
    final next = settings.value.saveAsFolders.recorded(path);
    if (next == settings.value.saveAsFolders) return;
    unawaited(settings.update(settings.value.copyWith(saveAsFolders: next)));
  }

  void _settingsChanged() {
    _applySettings();
    if (mounted) setState(() {});
  }

  /// A recorded run changes the Repeat and Recent labels, and the
  /// persistable part of the history is a setting — saved through the
  /// same debounced write as the rest.
  void _toolHistoryChanged() {
    unawaited(
      settings.update(
        settings.value.copyWith(
          recentTextTools: workspace.toolHistory.encode(),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _changed() {
    _scheduleRecentDocuments();
    if (mounted) setState(() {});
  }

  /// The menus follow the lock (see [_appLocked]).
  void _appLockChanged() {
    if (mounted) setState(() {});
  }

  bool _recentScheduled = false;

  /// The workspace can notify while a frame builds (an editor settling its
  /// text), and saving the list notifies the settings' own listeners, so
  /// the list is updated once that work has finished. Bursts of
  /// notifications collapse into one update.
  void _scheduleRecentDocuments() {
    if (_recentScheduled) return;
    _recentScheduled = true;
    scheduleMicrotask(() {
      _recentScheduled = false;
      if (mounted) _rememberRecentDocuments();
    });
  }

  /// The path each tab was last added to Open Recent under, so a
  /// notification that changes nothing about a tab does not move its entry
  /// back to the top. A Save As gives the tab a new path, which is recorded.
  final Expando<String> _recordedPaths = Expando('recorded path');

  /// Adds every local file this window holds to Open Recent once it has
  /// loaded. Server copies reopen through their browser and Android has only
  /// provider documents, whose grants do not outlive the session, so
  /// neither is listed.
  void _rememberRecentDocuments() {
    if (android) return;
    var next = settings.value;
    for (final tab in workspace.documents) {
      final path = tab.path;
      if (path == null ||
          tab.publication != null ||
          tab.editor.isLoading ||
          tab.editor.error != null ||
          _recordedPaths[tab] == path) {
        continue;
      }
      _recordedPaths[tab] = path;
      next = next.withRecentDocument(path);
    }
    if (next != settings.value) unawaited(settings.update(next));
  }

  /// Opens a file from Open Recent, saying what happened when it cannot: a
  /// file that is gone leaves the list, and one whose folder is not
  /// available stays on it.
  Future<void> _openRecent(String path) async {
    if (workspace.interactionLocked) return;
    final name = paths.basename(path);
    final l10n = AppLocalizations.of(context);
    switch (await recentDocumentState(workspace.store, path)) {
      case RecentDocumentState.available:
        await workspace.open(path);
      case RecentDocumentState.missing:
        await settings.update(settings.value.withoutRecentDocument(path));
        workspace.reportError(l10n.recentDocumentMissing(name, path));
      case RecentDocumentState.folderUnavailable:
        workspace.reportError(
          l10n.recentDocumentFolderUnavailable(name, paths.dirname(path)),
        );
    }
  }

  /// How many remembered files the empty window offers; the menu has all.
  static const _emptyStateRecentLimit = 5;

  /// The newest remembered files under the empty window's buttons, so the
  /// usual next step is one click away. Nothing on Android, which keeps no
  /// list.
  List<Widget> _emptyStateRecents(BuildContext context) {
    final recent = settings.value.recentDocuments;
    if (android || recent.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      Text(
        AppLocalizations.of(context).emptyStateRecent,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      for (final path in recent.take(_emptyStateRecentLimit))
        Tooltip(
          message: path,
          child: TextButton(
            onPressed: workspace.interactionLocked
                ? null
                : () => unawaited(_openRecent(path)),
            child: Text(paths.basename(path)),
          ),
        ),
    ];
  }

  /// One row per remembered file. A name shared by two entries shows the
  /// folder too, so the rows can be told apart.
  List<_Command> _recentDocumentCommands({required bool unlocked}) {
    final recent = settings.value.recentDocuments;
    final l10n = AppLocalizations.of(context);
    if (recent.isEmpty) {
      return [
        _Command(
          l10n.menuNoRecentDocuments,
          _noop,
          enabled: false,
          inPalette: false,
          id: 'noRecentDocuments',
        ),
      ];
    }
    final names = recent.map(paths.basename).toList();
    return [
      for (final (index, path) in recent.indexed)
        _Command(
          names.where((name) => name == names[index]).length > 1
              ? l10n.menuRecentDocumentInFolder(
                  names[index],
                  paths.dirname(path),
                )
              : names[index],
          () => unawaited(_openRecent(path)),
          enabled: unlocked,
          id: 'openRecent:$index',
        ),
      _Command(
        l10n.menuClearRecentDocuments,
        () => unawaited(
          // The remembered Save As folders name the same places, so a
          // clear for privacy takes them too.
          settings.update(
            settings.value.copyWith(
              recentDocuments: const [],
              saveAsFolders: const SaveAsFolders(),
            ),
          ),
        ),
        enabled: unlocked,
        id: 'clearRecentDocuments',
      ),
    ];
  }

  void _rememberTextFocus() {
    final focus = FocusManager.instance.primaryFocus;
    final tab = workspace.active;
    if (tab == null ||
        !tab.editor.textFocusNodes.contains(focus) ||
        focus == _lastTextFocus) {
      return;
    }
    final wasDocument = _documentInUse;
    _lastTextFocus = focus;
    // The menus offer document commands only while the document is in use.
    if (_documentInUse != wasDocument) setState(() {});
  }

  /// Whether the text field in use is the document rather than a find or
  /// Go to Line field. Commands that only edit the document, and their
  /// shortcuts, are offered only then: a key those fields leave unhandled,
  /// or the native menu's key equivalent, must not edit the hidden text.
  bool get _documentInUse {
    final tab = workspace.active;
    if (tab == null) return false;
    final remembered = _lastTextFocus;
    return remembered == null ||
        remembered == tab.editor.editorFocus ||
        !tab.editor.textFocusNodes.contains(remembered);
  }

  void _textAction(Intent intent) {
    if (workspace.interactionLocked) return;
    final tab = workspace.active;
    if (tab == null) return;
    final remembered = _lastTextFocus;
    final target =
        remembered != null && tab.editor.textFocusNodes.contains(remembered)
        ? remembered
        : tab.editor.editorFocus;
    final context = target.context;
    if (context == null) return;
    target.requestFocus();
    Actions.maybeInvoke(context, intent);
  }

  void _save({bool saveAs = false}) {
    final tab = workspace.active;
    if (tab != null) unawaited(workspace.save(tab, saveAs: saveAs));
  }

  void _saveAll() => unawaited(workspace.saveAll());

  Future<void> _workspaceAction(Future<void> Function() action) async {
    if (_openingWorkspace || workspace.interactionLocked) return;
    setState(() => _openingWorkspace = true);
    try {
      await action();
      if (mounted &&
          !workspace.folders.isOpen &&
          workspace.folders.error != null) {
        workspace.reportError(
          AppLocalizations.of(
            context,
          ).folderOpenFailed(workspace.folders.error!),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        workspace.reportError(
          AppLocalizations.of(context).workspaceOpenFailed(error),
        );
      }
    } finally {
      if (mounted) setState(() => _openingWorkspace = false);
    }
  }

  void _openFolder() => unawaited(
    _workspaceAction(() async {
      final picker = widget.pickFolder;
      if (picker == null) return;
      final folder = await workspace.chooseWorkspace(picker);
      if (folder != null && mounted) await workspace.folders.openLocal(folder);
    }),
  );

  void _openContainingFolder() => unawaited(
    _workspaceAction(() async {
      final tab = workspace.active;
      if (tab?.path == null || tab?.publication != null) return;
      await workspace.folders.openLocal(paths.dirname(tab!.path!));
    }),
  );

  void _openServer() => unawaited(
    _workspaceAction(() async {
      final create = widget.remoteFiles;
      if (create == null) return;
      final files = await create();
      if (!mounted) return;
      final connection = await workspace.chooseWorkspace(() async {
        final server = await showWorkspaceServersDialog(context, files.catalog);
        if (server == null || !mounted) return null;
        final root = await showRemoteWorkspaceRoot(context, server);
        if (root == null || !mounted) return null;
        final connection = await files.connect(
          server,
          windowId: 'window-${window?.serial ?? identityHashCode(workspace)}',
        );
        return (connection: connection, root: root);
      });
      if (connection == null) return;
      if (!mounted) {
        await connection.connection.channel.close();
        return;
      }
      await workspace.folders.openRemote(
        connection.connection.server,
        connection.connection.channel,
        connection.connection.status,
        root: connection.root,
      );
    }),
  );

  void _openBrowserEntry(RemoteFileEntry entry) => unawaited(
    _workspaceAction(() async {
      final server = workspace.folders.server;
      if (server == null) {
        await workspace.open(entry.path);
        return;
      }
      final create = widget.remoteFiles;
      if (create == null) return;
      final files = await create();
      final copy = await workspace.chooseWorkspace(
        () => files.openFile(server, entry),
      );
      if (copy != null && mounted) {
        await workspace.openManaged(copy.path, copy.publication);
      }
    }),
  );

  void _recoverRemoteEdits() => unawaited(
    _workspaceAction(() async {
      final create = widget.remoteFiles;
      if (create == null) return;
      final copies = await (await create()).localCopies();
      if (!mounted) return;
      final copy = await workspace.chooseWorkspace(
        () => showDialog<RemoteWorkspaceDocument>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(AppLocalizations.of(context).recoverRemoteEditsTitle),
            content: SizedBox(
              width: 520,
              child: copies.isEmpty
                  ? Text(AppLocalizations.of(context).recoverRemoteEditsEmpty)
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 400),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final copy in copies)
                            ListTile(
                              title: Text(copy.publication.displayPath),
                              subtitle: Text(
                                AppLocalizations.of(
                                  context,
                                ).recoverRemoteEditsItem,
                              ),
                              onTap: () => Navigator.pop(context, copy),
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(AppLocalizations.of(context).actionCancel),
              ),
            ],
          ),
        ),
      );
      if (copy != null && mounted) {
        await workspace.openManaged(copy.path, copy.publication);
      }
    }),
  );
  void _revert() {
    final tab = workspace.active;
    if (tab != null) unawaited(workspace.revert(tab));
  }

  /// Exports in the colors the editor is showing: its syntax theme and the
  /// page behind it.
  void _exportHtml() {
    final tab = workspace.active;
    if (tab == null) return;
    String css(Color color) =>
        '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    final scheme = Theme.of(context).colorScheme;
    final syntax = tab.editor.text.theme;
    unawaited(
      workspace.exportHtml(
        tab,
        HtmlPalette(
          background: css(scheme.surface),
          foreground: css(scheme.onSurface),
          tokens: {
            for (final type in SyntaxTokenType.values)
              type: css(syntax.colorFor(type)),
          },
        ),
      ),
    );
  }

  void _close() {
    final tab = workspace.active;
    if (tab != null) unawaited(workspace.closeTab(tab));
  }

  void _new() {
    final tab = workspace.newDocument();
    if (tab != null) _focusAfterFrame(tab);
  }

  void _focusAfterFrame(DocumentTab tab) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Under a dialog such as the command palette, the editor focuses
      // itself once the dialog is gone rather than taking the dialog's.
      if (mounted &&
          workspace.active == tab &&
          !workspace.interactionLocked &&
          (ModalRoute.isCurrentOf(context) ?? true)) {
        tab.editor.restoreFocus();
      }
    });
  }

  void _select(DocumentTab tab) {
    workspace.select(tab);
    _focusAfterFrame(tab);
  }

  /// Cmd/Ctrl+1…8 select that tab and 9 the last one, as in browsers.
  void _selectNumbered(int number) {
    final tabs = workspace.documents;
    if (tabs.isEmpty || workspace.interactionLocked) return;
    if (number == 9) {
      _select(tabs.last);
    } else if (number <= tabs.length) {
      _select(tabs[number - 1]);
    }
  }

  /// The tooltip spelling of a base chord with [key]: `⌘N`/`Ctrl+N`.
  String _keyLabel(LogicalKeyboardKey key) =>
      formatShortcutActivator(
        _shortcut(key),
        mac ? TargetPlatform.macOS : TargetPlatform.linux,
      ) ??
      key.keyLabel;

  void _showTabMenu(Offset position, DocumentTab tab) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final hasOthers = workspace.documents.length > 1;
    final l10n = AppLocalizations.of(context);
    showMenu<void>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(position, position),
        Offset.zero & overlay.size,
      ),
      items: [
        GhostMenuItem<void>(
          context: context,
          label: l10n.tabMenuClose,
          icon: Icons.close,
          enabled: !workspace.interactionLocked && !tab.busy,
          onTap: () => unawaited(workspace.closeTab(tab)),
        ),
        GhostMenuItem<void>(
          context: context,
          label: l10n.tabMenuCloseOthers,
          icon: Icons.tab_unselected,
          enabled: hasOthers && !workspace.interactionLocked,
          onTap: () => unawaited(workspace.closeOthers(tab)),
        ),
        GhostMenuItem<void>(
          context: context,
          label: l10n.tabMenuCloseAll,
          icon: Icons.clear_all,
          enabled: !workspace.interactionLocked,
          onTap: () => unawaited(workspace.closeAllTabs()),
        ),
        const GhostMenuDivider(),
        // From #66.
        GhostMenuItem<void>(
          context: context,
          label: l10n.tabMenuCopyFullPath,
          icon: Icons.copy,
          enabled: tab.path != null,
          onTap: () => _copyPath(tab.sourcePath),
        ),
      ],
    );
  }

  /// Copies a file path to the clipboard. Shared by the tab context menu
  /// and File › Copy Path, so both copy the same text.
  void _copyPath(String? path) {
    if (path case final value?) {
      unawaited(Clipboard.setData(ClipboardData(text: value)));
    }
  }

  void _copyActivePath() => _copyPath(workspace.active?.sourcePath);

  void _nextTab({bool previous = false}) {
    final tabs = workspace.documents;
    if (tabs.isEmpty || workspace.interactionLocked) return;
    final active = workspace.active;
    if (active == null) {
      _select(tabs.first);
      return;
    }
    final index = tabs.indexOf(active);
    _select(tabs[(index + (previous ? -1 : 1)) % tabs.length]);
  }

  bool _paletteOpen = false;

  /// The editor's display strings from the package catalog, for the
  /// editor surface, its status row and the Text-menu tool names.
  EditorStrings get _editorStrings => EditorStrings.of(context);

  /// Lists every command the menus define, enabled or not — a greyed row
  /// still answers "where does that live". The native macOS menu stays
  /// live under the palette, so a second request is ignored.
  Future<void> _openPalette() async {
    if (_paletteOpen || workspace.interactionLocked) return;
    final commands = <PaletteCommand>[];
    // A command can appear in two menus under one id; the palette keeps
    // the first, the resolution _commandById does.
    final seenIds = <String>{};
    void collect(List<_MenuEntry> items, String path) {
      for (final entry in items) {
        switch (entry) {
          case _Submenu(:final items, :final label):
            collect(items, '$path > $label');
          case _Command() when entry.run != _openPalette && entry.inPalette:
            final tool = textToolById(entry.id);
            if (!seenIds.add(entry.id)) continue;
            commands.add(
              PaletteCommand(
                label: entry.label,
                path: path,
                description: tool == null
                    ? ''
                    : _editorStrings.textToolDescription(tool.id),
                keywords: tool == null
                    ? const []
                    : _editorStrings.textToolKeywords(tool.id),
                enabled: entry.enabled,
                run: () => _runCurrent(entry.id),
                shortcut: entry.shortcut,
              ),
            );
          case _Command() || _Separator():
        }
      }
    }

    for (final menu in _menus()) {
      collect(menu.items, menu.label);
    }
    _paletteOpen = true;
    try {
      await showCommandPalette(context, commands);
    } finally {
      _paletteOpen = false;
    }
  }

  /// The menu's command for [commandId], descending into submenus.
  _Command? _commandById(String commandId) {
    _Command? find(List<_MenuEntry> items) {
      for (final entry in items) {
        switch (entry) {
          case _Submenu(:final items):
            final found = find(items);
            if (found != null) return found;
          case _Command() when entry.id == commandId:
            return entry;
          case _Command() || _Separator():
        }
      }
      return null;
    }

    for (final menu in _menus()) {
      final found = find(menu.items);
      if (found != null) return found;
    }
    return null;
  }

  /// Runs a command the palette offered as the menus define it now: the
  /// native menu stays live under the palette, so the active tab, or whether
  /// the command still applies, may have changed since it opened.
  void _runCurrent(String commandId) {
    if (!mounted) return;
    final command = _commandById(commandId);
    if (command != null && command.enabled) command.run();
  }

  /// A no-options tool runs straight away; a tool that declares options
  /// opens the bar so the user sets them first. A find-bar tool opens find
  /// instead: its options are the query and the toggles.
  void _runOrOpenTextTool(TextTool tool) {
    final editor = workspace.active?.editor;
    if (editor == null) return;
    if (tool.usesFindBar) {
      editor.openFindTool(tool.id);
    } else if (tool.options.isEmpty) {
      unawaited(editor.runTextTool(tool.id));
    } else {
      editor.openTextTool(tool.id);
    }
  }

  /// Repeat runs the last tool with the options it last used — bar and
  /// menu runs both record, so the label's summary is what re-runs.
  void _repeatTextTool() {
    final editor = workspace.active?.editor;
    if (editor == null) return;
    unawaited(editor.repeatTextTool());
  }

  void _runRecentTextTool(TextToolRunRecord? record) {
    final editor = workspace.active?.editor;
    if (record == null || editor == null) return;
    unawaited(editor.runRecentTextTool(record));
  }

  void _find({bool replace = false}) {
    if (!workspace.interactionLocked) {
      workspace.active?.editor.openSearch(replace: replace);
    }
  }

  /// Compare with Saved runs on the saved file the active tab holds, so the
  /// command waits for one; untitled tabs keep the row, greyed.
  void _compareWithSaved() {
    final tab = workspace.active;
    if (tab != null) unawaited(workspace.compareWithSaved(tab));
  }

  SingleActivator _shortcut(
    LogicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
  }) => SingleActivator(key, meta: mac, control: !mac, shift: shift, alt: alt);

  /// A View › Zoom row. Its first chord shows in the menu; the rest cover
  /// where `+` and `-` sit across layouts and on the keypad.
  _Command _zoomCommand(
    String label,
    EditorZoom zoom, {
    required String mnemonic,
  }) {
    final chords = EditorTextSize.activators(zoom, defaultTargetPlatform);
    return _Command(
      label,
      () => _zoom(zoom),
      id: zoom.name,
      mnemonic: mnemonic,
      shortcut: chords.first,
      aliases: chords.skip(1).toList(),
      enabled: EditorTextSize.canZoom(_fontSize, zoom),
    );
  }

  List<_ShellMenu> _menus() {
    final active = workspace.active;
    final unlocked = !workspace.interactionLocked;
    final ready = _documentReady;
    // The tab's × is available whenever no save is in flight and the
    // workspace isn't interaction-locked — including during load or after
    // a load error — so the menu command follows the same rule.
    final closable = active != null && unlocked && !active.busy;
    // A composing input method or a host lock refuses line edits too.
    final inDocument = ready && _documentInUse;
    final lineCommands = inDocument && (active?.editor.canEditText ?? false);
    // Selection moves nothing, so a locked document allows it.
    final selectionCommands =
        inDocument && (active?.editor.canMoveCaret ?? false);
    final hasSelection = inDocument && (active?.editor.hasSelection ?? false);
    final hasProblems =
        ready &&
        (active?.editor.canRunCommand(EditorCommand.nextProblem) ?? false);
    final l10n = AppLocalizations.of(context);
    final strings = _editorStrings;
    return [
      _ShellMenu(_ShellMenuId.file, l10n.menuFile, [
        _Command(
          l10n.menuNew,
          id: 'new',
          _new,
          mnemonic: 'n',
          shortcut: _shortcut(LogicalKeyboardKey.keyN),
          enabled: unlocked,
        ),
        // One window per workspace; greyed where the runner cannot host
        // more than the one it launched with.
        if (window case final w?)
          _Command(
            l10n.menuNewWindow,
            id: 'newWindow',
            () => unawaited(w.openWindow()),
            mnemonic: 'w',
            shortcut: _shortcut(LogicalKeyboardKey.keyN, shift: true),
            enabled: w.canOpenWindows,
          ),
        _Command(
          l10n.menuOpen,
          id: 'open',
          () => unawaited(workspace.openDialog()),
          mnemonic: 'o',
          shortcut: _shortcut(LogicalKeyboardKey.keyO),
          enabled: unlocked,
        ),
        if (!android)
          _Submenu(
            l10n.menuOpenRecent,
            _recentDocumentCommands(unlocked: unlocked),
          ),
        if (widget.pickFolder != null)
          _Command(
            l10n.menuOpenFolder,
            id: 'openFolder',
            _openFolder,
            enabled: unlocked && !_openingWorkspace,
            shortcut: _shortcut(LogicalKeyboardKey.keyO, shift: true),
          ),
        if (widget.remoteFiles != null)
          _Command(
            l10n.menuOpenServer,
            id: 'openServer',
            _openServer,
            enabled: unlocked && !_openingWorkspace,
          ),
        if (widget.remoteFiles != null)
          _Command(
            l10n.menuRecoverRemoteEdits,
            id: 'recoverRemoteEdits',
            _recoverRemoteEdits,
            enabled: unlocked && !_openingWorkspace,
          ),
        if (!android)
          _Command(
            l10n.menuOpenContainingFolder,
            id: 'openContainingFolder',
            _openContainingFolder,
            enabled:
                unlocked &&
                !_openingWorkspace &&
                active?.path != null &&
                active?.publication == null,
          ),
        if (workspace.folders.isOpen)
          _Command(
            l10n.menuCloseFolderWorkspace,
            id: 'closeFolderWorkspace',
            () => unawaited(workspace.folders.close()),
            enabled: unlocked && !_openingWorkspace,
          ),
        const _Separator(),
        _Command(
          l10n.menuSave,
          id: 'save',
          _save,
          mnemonic: 's',
          shortcut: _shortcut(LogicalKeyboardKey.keyS),
          enabled: ready,
        ),
        _Command(
          active?.publication == null
              ? l10n.menuSaveAs
              : l10n.menuSaveLocalCopy,
          id: 'saveAs',
          () => _save(saveAs: true),
          mnemonic: 'a',
          shortcut: _shortcut(LogicalKeyboardKey.keyS, shift: true),
          enabled: ready,
        ),
        _Command(
          l10n.menuSaveAll,
          id: 'saveAll',
          _saveAll,
          // Menu-only off macOS: Windows reports AltGr as Ctrl+Alt, so
          // Ctrl+Alt+S would swallow text such as Polish AltGr+S.
          mnemonic: 'l',
          shortcut: mac ? _shortcut(LogicalKeyboardKey.keyS, alt: true) : null,
          enabled:
              unlocked &&
              workspace.documents.any((tab) => tab.hasUnsavedChanges),
        ),
        // No shortcut: no platform convention names one, Cmd+R and Ctrl+R
        // mean other things elsewhere, and a revert cannot be undone.
        _Command(
          l10n.menuRevertToSaved,
          id: 'revertToSaved',
          _revert,
          // A deleted file has no saved version to go back to.
          mnemonic: 'r',
          enabled:
              ready &&
              active?.path != null &&
              active?.disk != DiskState.missing,
        ),
        _Command(
          l10n.menuExportHtml,
          _exportHtml,
          mnemonic: 'x',
          enabled: ready,
          id: 'exportHtml',
        ),
        _Command(
          l10n.menuCopyPath,
          _copyActivePath,
          mnemonic: 'p',
          enabled: active?.path != null,
          id: 'copyPath',
        ),
        const _Separator(),
        // macOS keeps Settings in the application menu instead.
        if (!mac)
          _Command(
            l10n.menuSettings,
            id: 'settings',
            _showSettings,
            mnemonic: 'e',
            shortcut: _shortcut(LogicalKeyboardKey.comma),
            enabled: !workspace.interactionLocked,
          ),
        _Command(
          l10n.menuCloseTab,
          id: 'closeTab',
          _close,
          mnemonic: 'c',
          shortcut: _shortcut(LogicalKeyboardKey.keyW),
          enabled: closable,
        ),
        // The window's own close: the same dirty guard its close button
        // runs, and the last window quits the app.
        if (window case final w?)
          _Command(
            l10n.menuCloseWindow,
            id: 'closeWindow',
            () => unawaited(w.close()),
            shortcut: _shortcut(LogicalKeyboardKey.keyW, shift: true),
          ),
        _Command(
          l10n.menuReopenClosedTab,
          id: 'reopenClosedTab',
          () => unawaited(workspace.reopenClosed()),
          mnemonic: 't',
          shortcut: _shortcut(LogicalKeyboardKey.keyT, shift: true),
          enabled: workspace.canReopenClosed,
        ),
        if (!mac && widget.onQuit != null) ...[
          const _Separator(),
          _Command(
            l10n.menuQuit,
            id: 'quit',
            () => unawaited(widget.onQuit!()),
            mnemonic: 'q',
            shortcut: _shortcut(LogicalKeyboardKey.keyQ),
            enabled: unlocked,
          ),
        ],
      ], mnemonic: 'f'),
      _ShellMenu(_ShellMenuId.edit, l10n.menuEdit, [
        _Command(
          l10n.menuUndo,
          id: 'undo',
          () =>
              _textAction(const UndoTextIntent(SelectionChangedCause.keyboard)),
          mnemonic: 'u',
          shortcut: _shortcut(LogicalKeyboardKey.keyZ),
          enabled: ready,
        ),
        _Command(
          l10n.menuRedo,
          id: 'redo',
          () =>
              _textAction(const RedoTextIntent(SelectionChangedCause.keyboard)),
          mnemonic: 'r',
          // Windows programs name Ctrl+Y for Redo; Ctrl+Shift+Z keeps working
          // there as the alias.
          shortcut: windows
              ? _shortcut(LogicalKeyboardKey.keyY)
              : _shortcut(LogicalKeyboardKey.keyZ, shift: true),
          aliases: [
            if (windows) _shortcut(LogicalKeyboardKey.keyZ, shift: true),
          ],
          enabled: ready,
        ),
        const _Separator(),
        _Command(
          l10n.menuCut,
          id: 'cut',
          () => _textAction(
            const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
          ),
          mnemonic: 't',
          shortcut: _shortcut(LogicalKeyboardKey.keyX),
          enabled: ready,
        ),
        _Command(
          l10n.menuCopy,
          id: 'copy',
          () => _textAction(CopySelectionTextIntent.copy),
          mnemonic: 'c',
          shortcut: _shortcut(LogicalKeyboardKey.keyC),
          enabled: ready,
        ),
        _Command(
          l10n.menuPaste,
          id: 'paste',
          () => _textAction(
            const PasteTextIntent(SelectionChangedCause.keyboard),
          ),
          mnemonic: 'p',
          shortcut: _shortcut(LogicalKeyboardKey.keyV),
          enabled: ready,
        ),
        _Command(
          l10n.menuSelectAll,
          id: 'selectAll',
          () => _textAction(
            const SelectAllTextIntent(SelectionChangedCause.keyboard),
          ),
          mnemonic: 'a',
          shortcut: _shortcut(LogicalKeyboardKey.keyA),
          enabled: ready,
        ),
        const _Separator(),
        _Command(
          strings.editorCommandLabel(EditorCommand.duplicateLines),
          id: 'duplicateLines',
          () => active?.editor.duplicateLines(),
          mnemonic: 'd',
          shortcut: _shortcut(LogicalKeyboardKey.keyD, shift: true),
          enabled: lineCommands,
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.moveLinesUp),
          id: 'moveLinesUp',
          () => active?.editor.moveLines(LineDirection.up),
          shortcut: const SingleActivator(
            LogicalKeyboardKey.arrowUp,
            alt: true,
          ),
          enabled: lineCommands,
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.moveLinesDown),
          id: 'moveLinesDown',
          () => active?.editor.moveLines(LineDirection.down),
          shortcut: const SingleActivator(
            LogicalKeyboardKey.arrowDown,
            alt: true,
          ),
          enabled: lineCommands,
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.deleteLines),
          id: 'deleteLines',
          () => active?.editor.deleteLines(),
          mnemonic: 'l',
          shortcut: _shortcut(LogicalKeyboardKey.keyK, shift: true),
          enabled: lineCommands,
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.joinLines),
          id: 'joinLines',
          () => active?.editor.joinLines(),
          mnemonic: 'j',
          shortcut: _shortcut(LogicalKeyboardKey.keyJ),
          enabled: lineCommands,
        ),
        const _Separator(),
        _Command(
          strings.editorCommandLabel(EditorCommand.toggleComment),
          id: 'toggleComment',
          () => active?.editor.toggleComment(),
          shortcut: _shortcut(LogicalKeyboardKey.slash),
          enabled: inDocument && (active?.editor.canToggleComment ?? false),
        ),
        // No chords for this group: the existing Edit shortcuts already
        // cover the field's bindings, and new chords are unchecked against
        // desktop environments and input methods.
        const _Separator(),
        _Command(
          strings.editorCommandLabel(EditorCommand.selectLine),
          () => active?.editor.selectLine(),
          mnemonic: 's',
          enabled: selectionCommands,
          id: 'selectLine',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.selectParagraph),
          () => active?.editor.selectParagraph(),
          enabled: selectionCommands,
          id: 'selectParagraph',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.selectEnclosingBrackets),
          () => active?.editor.selectEnclosingBrackets(),
          enabled: selectionCommands,
          id: 'selectEnclosingBrackets',
        ),
        const _Separator(),
        _Command(
          strings.editorCommandLabel(EditorCommand.insertLineAbove),
          () => active?.editor.insertLineAbove(),
          mnemonic: 'v',
          enabled: lineCommands,
          id: 'insertLineAbove',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.insertLineBelow),
          () => active?.editor.insertLineBelow(),
          mnemonic: 'b',
          enabled: lineCommands,
          id: 'insertLineBelow',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.copyLine),
          () {
            final editor = active?.editor;
            if (editor != null) unawaited(editor.copyLine().then<void>((_) {}));
          },
          enabled: selectionCommands,
          id: 'copyLine',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.cutLine),
          () {
            final editor = active?.editor;
            if (editor != null) unawaited(editor.cutLine().then<void>((_) {}));
          },
          enabled: lineCommands,
          id: 'cutLine',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.incrementNumber),
          () => active?.editor.incrementNumber(),
          enabled: lineCommands,
          id: 'incrementNumber',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.decrementNumber),
          () => active?.editor.decrementNumber(),
          enabled: lineCommands,
          id: 'decrementNumber',
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.pasteAndMatchIndentation),
          () {
            final editor = active?.editor;
            if (editor != null) {
              unawaited(editor.pasteAndMatchIndentation().then<void>((_) {}));
            }
          },
          enabled: lineCommands,
          id: 'pasteMatchIndentation',
        ),
      ], mnemonic: 'e'),
      // The catalog drives the menu: Repeat and Recent head it, then one
      // submenu per group that has at least one built tool — a group not
      // yet built is absent rather than empty. A tool that declares
      // options opens the tool bar instead of running at its defaults.
      _ShellMenu(_ShellMenuId.text, l10n.menuText, [
        _Command(
          strings.repeatTextToolLabel(workspace.toolHistory.last),
          _repeatTextTool,
          mnemonic: 'r',
          shortcut: _shortcut(LogicalKeyboardKey.keyR, shift: true),
          enabled: lineCommands && workspace.toolHistory.last != null,
          id: 'repeatTextTool',
        ),
        _Submenu(l10n.menuRecentRuns, [
          if (workspace.toolHistory.recent.isEmpty)
            _Command(
              l10n.menuNoRecentRuns,
              _noop,
              enabled: false,
              inPalette: false,
              id: 'noRecentRuns',
            )
          else
            for (final (index, record) in workspace.toolHistory.recent.indexed)
              _Command(
                _editorStrings.recentTextToolLabel(record),
                () => _runRecentTextTool(record),
                enabled: lineCommands,
                id: 'recentTextTool:$index',
              ),
        ], mnemonic: 'e'),
        const _Separator(),
        // The browser is the phone and header-icon entry to the same
        // catalog the submenus below list; the menus stay primary.
        _Command(
          strings.browseTextTools,
          () => active?.editor.openTextTools(),
          mnemonic: 'b',
          enabled: ready,
          id: 'browseTextTools',
        ),
        for (final group in TextToolGroup.values)
          if (textToolCatalog.any(
            (tool) => tool.group == group && tool.showsInMenu,
          ))
            _Submenu(strings.textToolGroupName(group), [
              for (final tool in textToolCatalog)
                if (tool.group == group && tool.showsInMenu)
                  _Command(
                    strings.textToolMenuLabel(tool.id),
                    () => _runOrOpenTextTool(tool),
                    enabled: lineCommands,
                    id: tool.id,
                  ),
            ]),
      ], mnemonic: 't'),
      _ShellMenu(_ShellMenuId.find, l10n.menuFind, [
        _Command(
          l10n.menuFindEllipsis,
          id: 'find',
          _find,
          mnemonic: 'f',
          shortcut: _shortcut(LogicalKeyboardKey.keyF),
          enabled: ready,
        ),
        _Command(
          l10n.menuReplace,
          id: 'replace',
          () => _find(replace: true),
          mnemonic: 'r',
          shortcut: mac
              ? _shortcut(LogicalKeyboardKey.keyF, alt: true)
              : _shortcut(LogicalKeyboardKey.keyH),
          enabled: ready,
        ),
        _Command(
          l10n.menuFindNext,
          id: 'findNext',
          () => active?.editor.nextMatch(),
          mnemonic: 'n',
          shortcut: mac
              ? _shortcut(LogicalKeyboardKey.keyG)
              : const SingleActivator(LogicalKeyboardKey.f3),
          enabled: ready,
        ),
        _Command(
          l10n.menuFindPrevious,
          id: 'findPrevious',
          () => active?.editor.previousMatch(),
          mnemonic: 'p',
          shortcut: mac
              ? _shortcut(LogicalKeyboardKey.keyG, shift: true)
              : const SingleActivator(LogicalKeyboardKey.f3, shift: true),
          enabled: ready,
        ),
        _Command(
          strings.findInSelection,
          id: 'findInSelection',
          () => active?.editor.findInSelection(),
          mnemonic: 's',
          enabled: hasSelection,
        ),
        _Command(
          strings.textToolMenuLabel('extractMatches'),
          () => active?.editor.openFindTool('extractMatches'),
          mnemonic: 'x',
          enabled: lineCommands,
          id: 'extractMatches',
        ),
        const _Separator(),
        _Command(
          strings.editorCommandLabel(EditorCommand.goToMatchingBracket),
          id: 'goToMatchingBracket',
          () => active?.editor.goToMatchingBracket(),
          mnemonic: 'g',
          shortcut: _shortcut(LogicalKeyboardKey.keyB),
          enabled: inDocument,
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.selectToMatchingBracket),
          id: 'selectToMatchingBracket',
          () => active?.editor.goToMatchingBracket(extend: true),
          mnemonic: 't',
          shortcut: _shortcut(LogicalKeyboardKey.keyB, shift: true),
          enabled: inDocument,
        ),
        const _Separator(),
        _Command(
          l10n.menuGoToLine,
          id: 'goToLine',
          () => workspace.active?.editor.openGoToLine(),
          mnemonic: 'l',
          shortcut: _shortcut(
            mac ? LogicalKeyboardKey.keyL : LogicalKeyboardKey.keyG,
          ),
          enabled: ready,
        ),
        // F8 on every platform, as in the common code editors; the editor
        // binds the same keys for hosts without menus.
        _Command(
          strings.editorCommandLabel(EditorCommand.nextProblem),
          id: 'nextProblem',
          () => active?.editor.nextProblem(),
          mnemonic: 'o',
          shortcut: const SingleActivator(LogicalKeyboardKey.f8),
          enabled: hasProblems,
        ),
        _Command(
          strings.editorCommandLabel(EditorCommand.previousProblem),
          id: 'previousProblem',
          () => active?.editor.previousProblem(),
          mnemonic: 'v',
          shortcut: const SingleActivator(LogicalKeyboardKey.f8, shift: true),
          enabled: hasProblems,
        ),
        const _Separator(),
        _Command(
          l10n.menuCompareWithSaved,
          _compareWithSaved,
          // A deleted file has no saved version on disk to compare with,
          // the same rule Revert to Saved follows.
          mnemonic: 'c',
          enabled:
              ready &&
              active?.path != null &&
              active?.disk != DiskState.missing,
          id: 'compareWithSaved',
        ),
      ], mnemonic: 'n'),
      _ShellMenu(_ShellMenuId.view, l10n.menuView, [
        if (workspace.folders.isOpen) ...[
          _Command(
            settings.value.sidebarVisible
                ? l10n.menuHideSidebar
                : l10n.menuShowSidebar,
            id: 'toggleSidebar',
            _toggleSidebar,
            mnemonic: 's',
            shortcut: sidebarShortcut(defaultTargetPlatform),
            // The chord layer stands it down while the right Alt (AltGr)
            // is held, off Apple platforms; see _Command.leftAltOnly.
            leftAltOnly: !mac,
            enabled: unlocked,
          ),
          const _Separator(),
        ],
        _zoomCommand(l10n.menuZoomIn, EditorZoom.zoomIn, mnemonic: 'i'),
        _zoomCommand(l10n.menuZoomOut, EditorZoom.zoomOut, mnemonic: 'o'),
        _zoomCommand(l10n.menuActualSize, EditorZoom.actualSize, mnemonic: 'a'),
      ], mnemonic: 'v'),
      _ShellMenu(_ShellMenuId.window, l10n.menuWindow, [
        _Command(
          l10n.menuCommandPalette,
          id: 'commandPalette',
          _openPalette,
          mnemonic: 'c',
          shortcut: _shortcut(LogicalKeyboardKey.keyP, shift: true),
          enabled: unlocked,
        ),
        const _Separator(),
        _Command(
          l10n.menuNextTab,
          id: 'nextTab',
          _nextTab,
          mnemonic: 'n',
          shortcut: const SingleActivator(
            LogicalKeyboardKey.tab,
            control: true,
          ),
          enabled: unlocked && workspace.documents.length > 1,
        ),
        _Command(
          l10n.menuPreviousTab,
          id: 'previousTab',
          () => _nextTab(previous: true),
          mnemonic: 'p',
          shortcut: const SingleActivator(
            LogicalKeyboardKey.tab,
            control: true,
            shift: true,
          ),
          enabled: unlocked && workspace.documents.length > 1,
        ),
        // The app's windows, front-marked: choosing one raises it.
        if (window case final w?) ...[
          const _Separator(),
          for (final other in w.owner.windows)
            _Command(
              other.isActive
                  ? l10n.menuActiveWindow(other.workspace.windowTitle)
                  : other.workspace.windowTitle,
              () => unawaited(other.activate()),
              enabled: true,
              inPalette: false,
              id: 'window:${other.serial}',
            ),
        ],
      ], mnemonic: 'w'),
    ];
  }

  /// The shared snapshot for one command: the primary shortcut first so
  /// hint and native key equivalent spell it, the aliases after.
  GhostCommandSpec _commandSpec(_Command command) => GhostCommandSpec(
    id: command.id,
    label: command.label,
    enabled: command.enabled && !_appLocked,
    mnemonic: command.mnemonic,
    activators: [?command.shortcut, ...command.aliases],
    onSelected: command.run,
  );

  /// One menu's entries as shared model groups, split at separators.
  /// A submenu's items are commands only — menus never nest deeper.
  List<List<GhostMenuRow>> _menuGroups(List<_MenuEntry> entries) {
    final groups = <List<GhostMenuRow>>[];
    var group = <GhostMenuRow>[];
    void flush() {
      if (group.isEmpty) return;
      groups.add(group);
      group = [];
    }

    for (final entry in entries) {
      switch (entry) {
        case _Separator():
          flush();
        case _Submenu():
          // A submenu is one item to its parent; it shares the current
          // group so adjacent submenus are not separated by dividers.
          group.add(
            GhostSubmenuRow(
              title: entry.label,
              mnemonic: entry.mnemonic,
              items: [
                for (final item in entry.items)
                  GhostCommandRow(_commandSpec(item)),
              ],
            ),
          );
        case _Command():
          group.add(GhostCommandRow(_commandSpec(entry)));
      }
    }
    flush();
    return groups;
  }

  /// The menu as the shared model sees it, for both renderers.
  GhostMenu _ghostMenu(_ShellMenu menu) => GhostMenu(
    title: menu.label,
    mnemonic: menu.mnemonic,
    groups: _menuGroups(menu.items),
  );

  List<PlatformMenuItem> _nativeItems(List<_MenuEntry> entries) =>
      ghostPlatformMenuGroups(_menuGroups(entries));

  /// The full native menu tree this window would show — the application
  /// menu plus every top-level menu. With several windows the root renders
  /// the single bar these are published into; in the one-window app they go
  /// to this window's own `PlatformMenuBar`.
  List<PlatformMenuItem> _nativeMenus(List<_ShellMenu> menus) => [
    PlatformMenu(
      label: _productName,
      menus: [
        const PlatformProvidedMenuItem(
          type: PlatformProvidedMenuItemType.about,
        ),
        // Settings belong in the application menu on macOS.
        PlatformMenuItemGroup(
          members: [
            PlatformMenuItem(
              label: AppLocalizations.of(context).menuSettings,
              shortcut: _shortcut(LogicalKeyboardKey.comma),
              onSelected: workspace.interactionLocked || _appLocked
                  ? null
                  : _showSettings,
            ),
          ],
        ),
        const PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.servicesSubmenu,
            ),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hideOtherApplications,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.showAllApplications,
            ),
          ],
        ),
        PlatformMenuItem(
          label: AppLocalizations.of(context).menuQuitApp,
          shortcut: _shortcut(LogicalKeyboardKey.keyQ),
          onSelected: widget.onQuit == null
              ? null
              : () => unawaited(widget.onQuit!()),
        ),
      ],
    ),
    for (final menu in menus)
      PlatformMenu(
        label: menu.label,
        menus: [
          ..._nativeItems(menu.items),
          if (menu.id == _ShellMenuId.window) ...const [
            PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.minimizeWindow,
                ),
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.zoomWindow,
                ),
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.arrangeWindowsInFront,
                ),
              ],
            ),
          ],
        ],
      ),
  ];

  /// Reusing items keeps unrelated rebuilds from replacing an open AppKit
  /// menu. Captured document, history and window targets must stay current.
  List<Object?>? _nativeMenuSignature;
  List<PlatformMenuItem>? _cachedNativeMenus;

  List<PlatformMenuItem> _syncedNativeMenus(List<_ShellMenu> menus) {
    final signature = <Object?>[
      workspace.active,
      workspace.interactionLocked,
      _appLocked,
      widget.onQuit != null,
      ...workspace.toolHistory.recent,
      ...?window?.owner.windows,
      ...ghostMenuSignature([for (final menu in menus) _ghostMenu(menu)]),
    ];
    final cached = _cachedNativeMenus;
    if (cached != null && listEquals(signature, _nativeMenuSignature)) {
      return cached;
    }

    final rebuilt = _nativeMenus(menus);
    _nativeMenuSignature = signature;
    return _cachedNativeMenus = rebuilt;
  }

  Widget _nativeMenu(List<_ShellMenu> menus, Widget child) =>
      PlatformMenuBar(menus: _syncedNativeMenus(menus), child: child);

  /// The latest native menu tree this build made: the post-frame publish
  /// checks identity so a newer build's items win over a stale callback.
  List<PlatformMenuItem>? _latestNativeMenus;

  /// Hands this window's menus to the root's one menu bar after the frame
  /// (a slot change rebuilds the root, which must not happen mid-build).
  /// Only the active window publishes, and only its newest items land.
  void _publishMenu(MenuBarSlot slot, List<PlatformMenuItem> menus) {
    _latestNativeMenus = menus;
    final window = this.window;
    if (window == null || !window.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !window.isActive) return;
      if (!identical(_latestNativeMenus, menus)) return;
      slot.publish(window, menus);
    });
  }

  Widget _menuBar(List<_ShellMenu> menus) => MenuBar(
    style: MenuStyle(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(
        Theme.of(context).colorScheme.surface,
      ),
    ),
    children: ghostMenuBarChildren([
      for (final menu in menus) _ghostMenu(menu),
    ], divider: const Divider(height: 8)),
  );

  @override
  Widget build(BuildContext context) {
    final menus = _menus();
    final tabs = workspace.documents;
    final active = workspace.active;
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final shortcuts = <ShortcutActivator, VoidCallback>{};
    final chords = <GhostChordBinding>[];
    void bindShortcuts(List<_MenuEntry> items) {
      for (final entry in items) {
        switch (entry) {
          case _Submenu(:final items):
            bindShortcuts(items);
          case _Command() when entry.shortcut != null:
            for (final shortcut in [entry.shortcut!, ...entry.aliases]) {
              if (entry.leftAltOnly) {
                // CallbackShortcuts cannot tell AltGr from the left Alt;
                // the chord layer below can (see _Command.leftAltOnly).
                chords.add(
                  GhostChordBinding(
                    activator: shortcut,
                    leftAltOnly: true,
                    onInvoke: () {
                      if (entry.enabled) entry.run();
                    },
                  ),
                );
                continue;
              }
              shortcuts[shortcut] = () {
                if (entry.enabled) entry.run();
              };
            }
          case _Command() || _Separator():
        }
      }
    }

    for (final menu in menus) {
      // The field owns Edit's chords, so they are not bound here.
      if (menu.id != _ShellMenuId.edit) bindShortcuts(menu.items);
    }
    for (var number = 1; number <= 9; number++) {
      shortcuts[_shortcut(_digits[number])] = () => _selectNumbered(number);
    }
    Widget body = CallbackShortcuts(
      bindings: shortcuts,
      // Keep focus below the shortcuts when the final editor is disposed.
      child: FocusScope(
        autofocus: true,
        child: DropTarget(
          // While a dialog or quit review owns the workspace the file must
          // not sneak in behind it, so the target unregisters outright.
          enable: _supportsDrop && !workspace.interactionLocked,
          onDragEntered: (_) => _dropHover(true),
          onDragExited: (_) => _dropHover(false),
          onDragDone: (details) {
            _dropHover(false);
            final paths = [for (final item in details.files) item.path];
            if (paths.isEmpty) return;
            final registry = window?.owner;
            unawaited(
              registry != null
                  ? registry.openDocuments(paths)
                  : workspace.openAll(paths),
            );
          },
          child: DecoratedBox(
            key: const ValueKey('window-drop-highlight'),
            // The border sits over the shell — as a background decoration the
            // Scaffold's opaque Material would cover it. Disabling the target
            // makes desktop_drop report the drag's exit during the update, so
            // the flag is already false before a locked frame ever paints.
            position: DecorationPosition.foreground,
            decoration: _dropping
                ? BoxDecoration(
                    border: Border.all(color: scheme.primary, width: 2),
                  )
                : const BoxDecoration(),
            child: Scaffold(
              appBar: android
                  ? AppBar(
                      title: const Text(_productName),
                      actions: [
                        // The gear the sibling apps' phone bars carry, so
                        // Settings is one tap away, not only in Commands.
                        IconButton(
                          tooltip: AppLocalizations.of(context).settingsTitle,
                          onPressed: workspace.interactionLocked
                              ? null
                              : _showSettings,
                          icon: const Icon(Icons.settings_outlined),
                        ),
                        IconButton(
                          tooltip: AppLocalizations.of(context).commandsTooltip,
                          onPressed: workspace.interactionLocked
                              ? null
                              : _openPalette,
                          icon: const Icon(Icons.more_vert),
                        ),
                      ],
                    )
                  : null,
              body: _workspaceLayout(
                menus,
                Column(
                  // Chrome rows span the window and start at the leading edge;
                  // a centered column floated the menu bar mid-window.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TabStrip(
                      tabs: [
                        for (final tab in tabs)
                          (
                            id: tab.id,
                            name: workspace.labelFor(tab),
                            tooltip: tab.displayPath,
                            dirty: tab.hasUnsavedChanges,
                            closable: !tab.busy,
                            flashRequest: tab.flashRequest,
                          ),
                      ],
                      activeId: active?.id,
                      enabled: !workspace.interactionLocked,
                      busy: active?.busy == true,
                      onSelect: (id) =>
                          _select(tabs.firstWhere((t) => t.id == id)),
                      onClose: (id) => unawaited(
                        workspace.closeTab(tabs.firstWhere((t) => t.id == id)),
                      ),
                      onContextMenu: (id, position) => _showTabMenu(
                        position,
                        tabs.firstWhere((t) => t.id == id),
                      ),
                      // The sidebar's way back while its browser is
                      // hidden; the workspace itself stays open.
                      leading:
                          workspace.folders.isOpen &&
                              !settings.value.sidebarVisible
                          ? WorkspaceSidebarToggle(
                              visible: false,
                              onToggle: _toggleSidebar,
                              visualDensity: VisualDensity.compact,
                            )
                          : null,
                      onNew: _new,
                      onOpen: () => unawaited(workspace.openDialog()),
                      onSave: _documentReady ? _save : null,
                      newTooltip: l10n.tabStripNewTooltip(
                        _keyLabel(LogicalKeyboardKey.keyN),
                      ),
                      openTooltip: l10n.tabStripOpenTooltip(
                        _keyLabel(LogicalKeyboardKey.keyO),
                      ),
                      saveTooltip: l10n.tabStripSaveTooltip(
                        _keyLabel(LogicalKeyboardKey.keyS),
                      ),
                    ),
                    if (workspace.error case final error?)
                      _errorBanner(
                        key: const ValueKey('workspace-error-banner'),
                        message: error,
                        onDismiss: workspace.clearError,
                        action: switch (workspace.reopenWithEncodingPath) {
                          final path? => _reopenWithEncoding(path),
                          null => null,
                        },
                      ),
                    if (settings.error case final error?)
                      _errorBanner(
                        key: const ValueKey('settings-error-banner'),
                        message: error,
                        onDismiss: settings.clearError,
                      ),
                    if (widget.updates case final updates?)
                      UpdateBanner(
                        updates: updates,
                        openRelease: (url) async {
                          await launchUrl(url);
                        },
                      ),
                    if (active?.publication != null) _remoteNotice(active!),
                    Expanded(
                      child: tabs.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.description_outlined,
                                    size: 48,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    l10n.emptyStateTitle,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                  const SizedBox(height: 20),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // Offered only when they would act, like the
                                      // strip's buttons (from #36).
                                      FilledButton(
                                        onPressed: workspace.interactionLocked
                                            ? null
                                            : _new,
                                        child: Text(l10n.emptyStateNew),
                                      ),
                                      const SizedBox(width: 12),
                                      OutlinedButton(
                                        onPressed: workspace.interactionLocked
                                            ? null
                                            : () => unawaited(
                                                workspace.openDialog(),
                                              ),
                                        child: Text(l10n.emptyStateOpen),
                                      ),
                                    ],
                                  ),
                                  ..._emptyStateRecents(context),
                                ],
                              ),
                            )
                          : IndexedStack(
                              index: tabs.indexOf(active!),
                              children: [
                                for (final tab in tabs)
                                  PlanchetteEditor(
                                    key: ValueKey(tab.id),
                                    // Only what the user chose: the editor supplies
                                    // the platform's monospace stack and the line
                                    // height beneath it.
                                    textStyle: TextStyle(
                                      fontFamily: settings.value.fontFamily,
                                      fontSize: _fontSize.toDouble(),
                                    ),
                                    ligatures: settings.value.ligatures,
                                    controller: tab.editor,
                                    strings: _editorStrings,
                                    isActive: tab == active,
                                    banner: _diskNotice(tab),
                                    // App-only clickable status; the shared
                                    // editor keeps its passive default.
                                    statusBuilder: (context, controller) =>
                                        DocumentStatusBar(
                                          controller: controller,
                                          strings: _editorStrings,
                                        ),
                                    // No editingLocked here: the workspace locks
                                    // each controller the moment a dialog opens
                                    // and unlocks it the moment it closes. A view
                                    // lock would clear only on the next rebuild,
                                    // refusing a save made before it.
                                    //
                                    // A locked field cannot take the typing the
                                    // placeholder invites.
                                    placeholder:
                                        tab.path == null &&
                                            !workspace.interactionLocked
                                        ? ghostLineFor(l10n, tab.id)
                                        : null,
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (chords.isNotEmpty) {
      body = GhostChordScope(
        bindings: chords,
        // The bound chords are window commands that must work with the
        // document focused; ghost_ui's AltGr guard, not an editing
        // stand-down, keeps them off typed characters.
        suspendWhileEditing: false,
        child: body,
      );
    }
    if (mac) {
      final slot = widget.menuSlot;
      if (slot != null && window != null) {
        // The root renders the one native menu bar; this window's items go
        // there while it is the active one.
        _publishMenu(slot, _syncedNativeMenus(menus));
      } else {
        body = _nativeMenu(menus, body);
      }
    }
    if (android) {
      // With nothing unsaved, Back is the platform's and leaves the app, as
      // in the sibling apps. With unsaved documents it runs the same guard
      // as Quit first.
      return PopScope(
        canPop: !workspace.documents.any((tab) => tab.hasUnsavedChanges),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(widget.onQuit?.call());
        },
        child: SafeArea(child: body),
      );
    }
    return body;
  }

  Widget _workspaceLayout(List<_ShellMenu> menus, Widget editor) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!mac && !android) _menuBar(menus),
      Expanded(
        child: workspace.folders.isOpen
            ? WorkspaceSplitView(
                browser: FolderBrowser(
                  workspace: workspace.folders,
                  onOpen: _openBrowserEntry,
                  onToggleSidebar: _toggleSidebar,
                  enabled: !workspace.interactionLocked && !_openingWorkspace,
                ),
                editor: editor,
                browserShown: settings.value.sidebarVisible,
                initialBrowserWidth: settings.value.sidebarWidth,
                onBrowserWidthSettled: _sidebarWidthSettled,
              )
            : editor,
      ),
    ],
  );

  Widget _remoteNotice(DocumentTab tab) {
    final pending = tab.publication!.pending;
    final l10n = AppLocalizations.of(context);
    final state = tab.busy
        ? l10n.remoteSaving
        : tab.editor.isDirty
        ? l10n.remoteUnsaved
        : pending
        ? l10n.remoteUploadPending
        : l10n.remoteSaved;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: pending
            ? Theme.of(context).colorScheme.secondaryContainer
            : Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.remoteNotice(tab.displayPath, state),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (pending && _documentReady)
                TextButton(
                  onPressed: _save,
                  child: Text(l10n.remoteRetryUpload),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tabs without edits take an outside change silently; everything else
  /// the disk check found is explained here.
  Widget? _diskNotice(DocumentTab tab) {
    if (tab.disk == DiskState.current) return null;
    return DiskNotice(
      key: ValueKey('disk-notice-${tab.id}'),
      state: tab.disk,
      name: tab.name,
      // A reload in flight would replace the text after Keep Mine.
      enabled: !workspace.interactionLocked && !tab.busy && !tab.editor.isBusy,
      onReload: () => unawaited(workspace.reloadFromDisk(tab)),
      onKeepMine: tab.editor.isDirty ? () => workspace.keepMine(tab) : null,
      onSave: () => unawaited(workspace.save(tab)),
    );
  }

  /// The banner's answer to a file refused as not UTF-8: read it in an
  /// encoding the user names. Never offered as a guess.
  Widget _reopenWithEncoding(String path) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<TextEncoding>(
      key: const ValueKey('reopen-with-encoding'),
      tooltip: l10n.reopenWithEncodingTooltip,
      onSelected: (encoding) =>
          unawaited(workspace.reopenWithEncoding(path, encoding)),
      itemBuilder: (_) => [
        for (final encoding in TextEncoding.reopenChoices)
          PopupMenuItem(value: encoding, child: Text(encoding.label)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Text(
          l10n.reopenWithEncoding,
          style: TextStyle(
            color: scheme.onErrorContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _errorBanner({
    required Key key,
    required String message,
    required VoidCallback onDismiss,
    Widget? action,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      key: key,
      liveRegion: true,
      child: Material(
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              ?action,
              IconButton(
                tooltip: AppLocalizations.of(context).dismissErrorTooltip,
                onPressed: onDismiss,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    workspace.removeListener(_changed);
    settings.removeListener(_settingsChanged);
    workspace.toolHistory.removeListener(_toolHistoryChanged);
    // A closing window retracts only its own menu; the next active one
    // publishes its own after this frame.
    final window = this.window;
    // Detaching notifies the owner; the listener has to go first or the
    // notification reaches a defunct State.
    window?.owner.removeListener(_changed);
    widget.appLock?.removeListener(_appLockChanged);
    window?.detachContent(this);
    if (window != null) widget.menuSlot?.clear(window);
    FocusManager.instance.removeListener(_rememberTextFocus);
    super.dispose();
  }
}

/// What an untitled document shows while it is empty. Each line leads with
/// the instruction, which is what a screen reader announces first; the rest
/// is the board talking.
List<String> _ghostLines(AppLocalizations l10n) => [
  l10n.ghostLineSpirits,
  l10n.ghostLineBoard,
  l10n.ghostLineWritten,
  l10n.ghostLineFinger,
  l10n.ghostLineAnswer,
];

/// The ghost line for a tab: fixed for that tab, and different for the tab
/// created right after it.
@visibleForTesting
String ghostLineFor(AppLocalizations l10n, int tabId) {
  final lines = _ghostLines(l10n);
  return lines[tabId % lines.length];
}

/// The product name: the window, application menu and app bar title. A
/// name, so it is not translated.
const _productName = 'Planchette';

const _digits = [
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// A top-level menu's identity, which code matches on; the label is display
/// text only and changes with the locale.
enum _ShellMenuId { file, edit, text, find, view, window }

class _ShellMenu {
  const _ShellMenu(this.id, this.label, this.items, {this.mnemonic});
  final _ShellMenuId id;
  final String label;
  final List<_MenuEntry> items;

  /// The Alt-access letter on the in-window menu bar, Windows and Linux
  /// only. Null leaves the label unmarked; the native macOS menu and the
  /// palette never see it.
  final String? mnemonic;
}

sealed class _MenuEntry {
  const _MenuEntry();
}

final class _Separator extends _MenuEntry {
  const _Separator();
}

/// A labelled group of entries nested one level under its menu. Menus
/// never go deeper: Apple's and Windows' guidance both stop at one level
/// of submenus.
final class _Submenu extends _MenuEntry {
  const _Submenu(this.label, this.items, {this.mnemonic});
  final String label;

  /// Commands only: the shared menu model renders a submenu's items as
  /// leaf rows, with no separators or nested menus.
  final List<_Command> items;

  /// The Alt-access letter on the in-window menu bar, Windows and Linux
  /// only. Null leaves the label unmarked.
  final String? mnemonic;
}

final class _Command extends _MenuEntry {
  const _Command(
    this.label,
    this.run, {
    this.shortcut,
    this.aliases = const [],
    this.enabled = true,
    required this.id,
    this.inPalette = true,
    this.mnemonic,
    this.leftAltOnly = false,
  });

  /// The stable identifier the palette resolves the command by, so a row
  /// whose label changes (Repeat names its target, a locale renames
  /// everything) still resolves. Never display text.
  final String id;
  final String label;
  final VoidCallback run;
  final SingleActivator? shortcut;

  /// More key combinations for the same command, not shown in menus.
  final List<SingleActivator> aliases;
  final bool enabled;

  /// Placeholder rows such as "No Recent Runs" fill an empty menu but are
  /// not commands; they do not belong in the palette.
  final bool inPalette;

  /// The Alt-access letter on the in-window menu bar, Windows and Linux
  /// only. Assigned to the app's own static commands — File, Edit, Find,
  /// View, Window and the Text menu's head — never to per-tool rows, whose
  /// labels come from the localizable shared catalog. Null leaves the label
  /// unmarked.
  final String? mnemonic;

  /// Whether the chord stands down while the right Alt is held, as
  /// ghost_ui's chord layer enforces: Windows reports AltGr as Ctrl + right
  /// Alt, so a plain binding would swallow typed characters (AltGr+S is ś
  /// on Polish layouts). Such chords bind through [GhostChordScope], not
  /// the CallbackShortcuts map.
  final bool leftAltOnly;
}

/// The placeholder for an empty Recent submenu — it can never be chosen.
void _noop() {}
