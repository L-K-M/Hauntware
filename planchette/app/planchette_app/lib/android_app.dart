import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ghost_keystore/app_lock.dart' show AppLockController;
import 'package:ghost_update/ghost_update.dart' show UpdateCheckController;
import 'package:path/path.dart' as paths;
import 'package:planchette_editor/planchette_editor.dart';

import 'planchette_app.dart';
import 'services/android_documents.dart';
import 'services/android_workspace_documents.dart';
import 'services/app_lock.dart';
import 'services/app_settings.dart';
import 'services/document_dialogs.dart';
import 'services/document_workspace.dart';
import 'services/session_journal.dart';
import 'services/update_check.dart';
import 'services/workspace_catalog.dart';
import 'services/workspace_remote_files.dart';
import 'ui/workspace_connection_prompts.dart';

/// The phone owns one workspace and uses the system document provider. Desktop
/// window channels must never run before this app's first frame.
Future<void> runAndroidApp({String? appVersion}) async {
  final documents = AndroidDocuments();
  final settingsPath = await documents.settingsPath();
  final settings = SettingsController(
    store: LocalSettingsStore(File(settingsPath)),
  );
  await settings.load();
  final appLock = openAppLock(settings);
  final updates = openUpdateCheck(settings, android: true);
  // Beside the settings in the app's files folder, which is private and,
  // with backup off, never leaves the device.
  final journal = SessionJournal(
    store: SessionJournalStore(
      Directory(paths.join(paths.dirname(settingsPath), 'session')),
    ),
    settings: settings,
    onError: (workspace, error) =>
        workspace.reportError(workspace.strings.journalWriteFailed(error)),
  );
  final kept = await journal.open();
  final navigatorKey = GlobalKey<NavigatorState>();
  final dialogs = AppDocumentDialogs(navigatorKey, android: documents);
  // Open Server…'s workspaces, catalog and managed copies, beside the
  // settings as on the desktop's support folder.
  final workspaces = Directory(
    paths.join(paths.dirname(settingsPath), 'workspaces'),
  );
  final workspace = DocumentWorkspace(
    store: AndroidWorkspaceDocuments(
      providers: documents,
      recoveries: documents,
      checkoutRoot: paths.join(workspaces.path, 'checkouts'),
    ),
    dialogs: dialogs,
    strings: () => dialogs.strings,
    toolHistory: TextToolHistory.decode(settings.value.recentTextTools),
    recoveries: documents,
  );
  await journal.restoreWorkspace(workspace, kept);
  final recoveryPaths = await documents.recoveries();
  if (recoveryPaths.isNotEmpty) {
    await workspace.openAll(recoveryPaths);
  } else if (workspace.documents.isEmpty) {
    workspace.newDocument();
  }
  Future<WorkspaceRemoteFiles>? remoteFiles;
  // Built at the first Open Server…, as on the desktop: a launch that only
  // edits documents never starts the vault, sync transport or SSH pool.
  Future<WorkspaceRemoteFiles> openRemoteFiles() => remoteFiles ??= Future(
    () => WorkspaceRemoteFiles(
      directory: workspaces,
      catalog: WorkspaceCatalog(
        directory: Directory(paths.join(workspaces.path, 'catalog')),
        // A locked app hands the catalog no credential.
        credentialReads: appLock.read,
      ),
      prompts: AppWorkspaceConnectionPrompts(() {
        final context = navigatorKey.currentContext;
        if (context == null) return null;
        return (context: context, workspace: workspace);
      }, pickKeyText: (_) => dialogs.pickKeyText()),
      isDocumentOpen: (path) => workspace.tabForPath(path) != null,
      onError: (error, stack) =>
          workspace.reportError(workspace.strings.remoteFileFailed(error)),
    ),
  );
  runApp(
    _AndroidApp(
      workspace,
      settings,
      journal,
      navigatorKey,
      appLock,
      updates,
      openRemoteFiles,
      appVersion,
    ),
  );
  unawaited(checkForUpdateAtLaunch(updates, appVersion));
}

class _AndroidApp extends StatefulWidget {
  const _AndroidApp(
    this.workspace,
    this.settings,
    this.journal,
    this.navigatorKey,
    this.appLock,
    this.updates,
    this.remoteFiles,
    this.appVersion,
  );

  final DocumentWorkspace workspace;
  final SettingsController settings;
  final SessionJournal journal;
  final GlobalKey<NavigatorState> navigatorKey;
  final AppLockController appLock;
  final UpdateCheckController updates;

  /// Open Server…'s workspaces, built at its first use.
  final Future<WorkspaceRemoteFiles> Function() remoteFiles;
  final String? appVersion;

  @override
  State<_AndroidApp> createState() => _AndroidAppState();
}

class _AndroidAppState extends State<_AndroidApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _resumed,
      onInactive: _keep,
      // Android may end a paused process without warning: what is open
      // must already be on disk.
      onPause: _keep,
      onHide: _keep,
    );
  }

  void _keep() {
    unawaited(widget.settings.flush());
    unawaited(widget.journal.flushAll());
  }

  /// Whether the app last left through [_quit]: Android only moves it to
  /// the background, and a process it does not end resumes as it was.
  bool _left = false;

  void _resumed() {
    // Back in the app after leaving it: the quit did not happen after all,
    // so the editors unlock and the journal records again, as when a
    // desktop quit is called off.
    if (_left) {
      _left = false;
      widget.workspace.releaseQuit();
      widget.journal.thaw();
    }
    unawaited(widget.workspace.checkDisk());
  }

  /// File › Quit, and Back with unsaved documents: leaves the app the
  /// platform's way, as the sibling apps do, once the unsaved-document
  /// guard agrees.
  Future<void> _quit() async {
    if (!await widget.workspace.confirmQuit()) return;
    widget.journal.freeze();
    try {
      await widget.settings.flush();
    } on Object {
      // The app stays open, so its windows must be kept again.
      widget.workspace.releaseQuit();
      widget.journal.thaw();
      rethrow;
    }
    _left = true;
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) => PlanchetteApp(
    workspace: widget.workspace,
    settings: widget.settings,
    navigatorKey: widget.navigatorKey,
    onQuit: _quit,
    appVersion: widget.appVersion,
    appLock: widget.appLock,
    updates: widget.updates,
    remoteFiles: widget.remoteFiles,
  );

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.appLock.dispose();
    widget.journal.dispose();
    widget.updates.dispose();
    widget.workspace.dispose();
    widget.settings.dispose();
    super.dispose();
  }
}
