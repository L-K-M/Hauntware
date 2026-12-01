// The Settings screen (02 §10): the sections the app has, as tabs in
// [SettingsWindowTab] order. The desktop Settings window fills itself with
// it over the link's copies of the models; everywhere else (phones,
// tablets, and a desktop whose window cannot open) it is a route over the
// app with the app's own models, so every platform finds the same tabs.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ghost_keystore/ghost_keystore.dart' show AppLockSettings;

import '../../l10n/app_localizations.dart';
import '../../services/settings_models.dart';
import '../../services/settings_window/settings_window_link.dart';
import '../../services/sync_account_gate.dart';
import '../../theme/family_hues.dart';
import '../selected_tab_view.dart';
import 'app_lock_settings.dart';
import 'appearance_settings.dart';
import 'backup_settings.dart';
import 'directory_grouping_settings.dart';
import 'double_click_action_settings.dart';
import 'editor_font_settings.dart';
import 'editor_settings.dart';
import 'editor_text_size_settings.dart';
import 'general_settings.dart';
import 'preview_settings.dart';

/// The models a Settings screen shows. Each is optional: a boot without
/// the seam has nothing to set there, and the screen leaves the section
/// out.
final class SettingsSections {
  const SettingsSections({
    this.general,
    this.appLock,
    this.directoryGrouping,
    this.appearance,
    this.editorTextSize,
    this.editorFont,
    this.doubleClickAction,
    this.editors,
    this.pickEditor,
    this.previewDownloads,
    this.backup,
    this.recovery,
    this.gate = const SyncAccountGate.production(),
  });

  /// The General rows: the update check, the version and the licenses.
  final GeneralSettings? general;

  /// The app lock, shown in General beside [general].
  final AppLockSettings? appLock;

  /// Whether lists keep folders on top: General's file-list row.
  final DirectoryGroupingModel? directoryGrouping;

  /// This device's theme.
  final AppearanceSettingsModel? appearance;

  /// The built-in editor's text size, in Appearance after the theme.
  final EditorTextSizeModel? editorTextSize;

  /// The built-in editor's font, after its text size.
  final EditorFontModel? editorFont;

  /// What opening a file does: Editing's first row.
  final DoubleClickActionModel? doubleClickAction;

  /// The external editors.
  final EditorRegistryModel? editors;

  /// `Add Editor…`'s platform picker, run in the app's engine: the
  /// Settings window has no plugins or runner channels of its own.
  final EditorPicker? pickEditor;

  /// The Preview & downloads rows.
  final PreviewDownloadsSettings? previewDownloads;

  /// The Backup section: the sync account's enrollment and status.
  final BackupSettingsModel? backup;

  /// CRED-05's Recovery section, after Backup.
  final RecoverySettingsModel? recovery;

  final SyncAccountGate gate;

  /// The tabs with something to show, in [SettingsWindowTab] order.
  List<SettingsWindowTab> get tabs => [
    if (general != null || appLock != null || directoryGrouping != null)
      SettingsWindowTab.general,
    if (appearance != null || editorTextSize != null || editorFont != null)
      SettingsWindowTab.appearance,
    if (doubleClickAction != null ||
        editors != null ||
        previewDownloads != null)
      SettingsWindowTab.editing,
    if (backup != null) SettingsWindowTab.sync,
  ];
}

/// Where the screen is shown, which decides its chrome.
enum SettingsPresentation {
  /// A route over the app: an app bar with the title and a back button.
  route,

  /// The desktop Settings window, whose own title bar names it and closes
  /// it: the tabs alone.
  window,
}

/// Opens Settings on a tab: the desktop Settings window where there is
/// one, otherwise the Settings route over [context]'s navigator.
typedef OpenSettings =
    Future<void> Function(BuildContext context, SettingsWindowTab tab);

/// Opens the Settings window on [tab] through [openWindow], or, where
/// there is no window to open, pushes the Settings route showing
/// [sections] and completes when it closes. [changes] moves a value the
/// sections read, such as the update-check switch behind
/// [SettingsSections.general].
Future<void> openSettings(
  BuildContext context, {
  required SettingsWindowTab tab,
  required SettingsSections Function() sections,
  Listenable? changes,
  OpenSettingsWindow? openWindow,
}) async {
  if (await openWindow?.call(tab) ?? false) return;
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          SettingsScreen(sections: sections, changes: changes, initialTab: tab),
    ),
  );
}

/// The Settings sections as tabs: those [sections] has, in
/// [SettingsWindowTab] order.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.sections,
    required this.initialTab,
    this.changes,
    this.tabRequests,
    this.presentation = SettingsPresentation.route,
  });

  /// Read at each build, so the rows show the values as they are now.
  final SettingsSections Function() sections;

  /// What else moves a value [sections] reads; the sections' own models
  /// are listened to by their rows.
  final Listenable? changes;

  /// The tab the screen opens on; the first tab when it has none of its
  /// own.
  final SettingsWindowTab initialTab;

  /// Tabs to switch to while open: the Settings window receives these
  /// when Settings is chosen again on another tab.
  final Stream<SettingsWindowTab>? tabRequests;

  final SettingsPresentation presentation;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin {
  /// Which tabs exist is fixed while the screen shows: each follows a seam
  /// the app either has or has not.
  late final List<SettingsWindowTab> _tabs = widget.sections().tabs;

  late final TabController _controller = TabController(
    length: _tabs.length,
    initialIndex: _indexOf(widget.initialTab),
    vsync: this,
  );
  StreamSubscription<SettingsWindowTab>? _tabRequests;

  int _indexOf(SettingsWindowTab tab) {
    final index = _tabs.indexOf(tab);
    return index < 0 ? 0 : index;
  }

  @override
  void initState() {
    super.initState();
    _tabRequests = widget.tabRequests?.listen(
      (tab) => _controller.animateTo(_indexOf(tab)),
    );
  }

  @override
  void dispose() {
    unawaited(_tabRequests?.cancel());
    _controller.dispose();
    super.dispose();
  }

  String _label(AppLocalizations l10n, SettingsWindowTab tab) => switch (tab) {
    SettingsWindowTab.general => l10n.settingsGeneralTab,
    SettingsWindowTab.appearance => l10n.settingsAppearanceTab,
    SettingsWindowTab.editing => l10n.settingsEditingTab,
    SettingsWindowTab.sync => l10n.settingsSyncTab,
  };

  /// Séance's tab glyphs: General and Appearance in the tab bar's ink,
  /// the others in their family hue (D34), files blue and sync indigo.
  Icon _icon(FamilyPalette palette, SettingsWindowTab tab) => switch (tab) {
    SettingsWindowTab.general => const Icon(Icons.tune_outlined),
    SettingsWindowTab.appearance => const Icon(Icons.palette_outlined),
    SettingsWindowTab.editing => Icon(
      Icons.edit_note,
      color: palette.glyph(FamilyHue.blue),
    ),
    SettingsWindowTab.sync => Icon(
      Icons.cloud_sync,
      color: palette.glyph(FamilyHue.indigo),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = FamilyPalette.of(context);
    final tabBar = _tabs.isEmpty
        ? null
        : TabBar(
            controller: _controller,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              for (final tab in _tabs)
                Tab(icon: _icon(palette, tab), text: _label(l10n, tab)),
            ],
          );
    return Scaffold(
      appBar: switch (widget.presentation) {
        SettingsPresentation.route => AppBar(
          title: Text(l10n.settingsTitle),
          bottom: tabBar,
        ),
        SettingsPresentation.window => AppBar(
          automaticallyImplyLeading: false,
          toolbarHeight: 0,
          bottom: tabBar,
        ),
      },
      body: _tabs.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.settingsWindowEmpty,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListenableBuilder(
              listenable: widget.changes ?? const _NoChanges(),
              builder: (context, _) {
                final sections = widget.sections();
                return SelectedTabView(
                  controller: _controller,
                  children: [for (final tab in _tabs) _page(sections, tab)],
                );
              },
            ),
    );
  }

  Widget _page(SettingsSections sections, SettingsWindowTab tab) {
    final List<Widget> children;
    switch (tab) {
      case SettingsWindowTab.general:
        final general = sections.general;
        final appLock = sections.appLock;
        final directoryGrouping = sections.directoryGrouping;
        children = [
          if (general != null) GeneralSection(settings: general),
          if (appLock != null) ...[
            if (general != null) const SizedBox(height: 16),
            AppLockSection(lock: appLock),
          ],
          if (directoryGrouping != null) ...[
            const SizedBox(height: 16),
            DirectoryGroupingSection(model: directoryGrouping),
          ],
        ];
      case SettingsWindowTab.appearance:
        final appearance = sections.appearance;
        final editorTextSize = sections.editorTextSize;
        final editorFont = sections.editorFont;
        children = [
          if (appearance != null) AppearanceSection(model: appearance),
          if (appearance != null && editorTextSize != null)
            const SizedBox(height: 32),
          if (editorTextSize != null)
            EditorTextSizeSection(model: editorTextSize),
          if (editorFont != null)
            EditorFontSection(model: editorFont, textSize: editorTextSize),
        ];
      case SettingsWindowTab.editing:
        final doubleClickAction = sections.doubleClickAction;
        final editors = sections.editors;
        final preview = sections.previewDownloads;
        children = [
          if (doubleClickAction != null) ...[
            DoubleClickActionSection(model: doubleClickAction),
            if (editors != null || preview != null) const SizedBox(height: 20),
          ],
          if (editors != null)
            EditorsSettingsSection(
              controller: editors,
              picker: sections.pickEditor,
            ),
          if (editors != null && preview != null) const SizedBox(height: 20),
          if (preview != null) PreviewDownloadsSection(settings: preview),
        ];
      case SettingsWindowTab.sync:
        children = [
          BackupSettingsSection(
            service: sections.backup!,
            recovery: sections.recovery,
            gate: sections.gate,
          ),
        ];
    }
    // A centred column, in a window or on a tablet the user may widen.
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          key: PageStorageKey(tab),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: children,
        ),
      ),
    );
  }
}

/// A [Listenable] that never notifies, for a screen with no [changes].
final class _NoChanges implements Listenable {
  const _NoChanges();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
