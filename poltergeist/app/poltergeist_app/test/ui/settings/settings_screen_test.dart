import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_keystore/app_lock.dart'
    show AppLockChange, AppLockSettings, AppLockSupport;
import 'package:planchette_editor/planchette_editor.dart' show EditorLigatures;
import 'package:poltergeist_app/l10n/app_localizations.dart';
import 'package:poltergeist_app/services/appearance_controller.dart';
import 'package:poltergeist_app/services/directory_grouping_controller.dart';
import 'package:poltergeist_app/services/double_click_action_controller.dart';
import 'package:poltergeist_app/services/editor_font_controller.dart';
import 'package:poltergeist_app/services/editor_text_size_controller.dart';
import 'package:poltergeist_app/services/settings_window/settings_window_link.dart';
import 'package:poltergeist_app/ui/settings/app_lock_settings.dart';
import 'package:poltergeist_app/ui/settings/appearance_settings.dart';
import 'package:poltergeist_app/ui/settings/backup_settings.dart';
import 'package:poltergeist_app/ui/settings/double_click_action_settings.dart';
import 'package:poltergeist_app/ui/settings/editor_font_settings.dart';
import 'package:poltergeist_app/ui/settings/editor_text_size_settings.dart';
import 'package:poltergeist_app/ui/settings/general_settings.dart';
import 'package:poltergeist_app/ui/settings/preview_settings.dart';
import 'package:poltergeist_app/ui/settings/recovery_settings.dart';
import 'package:poltergeist_app/ui/settings/settings_screen.dart';

import '../../support/fake_backup_settings.dart';
import '../../support/fake_recovery_settings.dart';

final class _AppLock extends ChangeNotifier implements AppLockSettings {
  @override
  bool enabled = false;

  @override
  bool get locked => false;

  @override
  AppLockSupport get support => AppLockSupport.available;

  @override
  Future<AppLockChange> setEnabled(bool enabled) async {
    this.enabled = enabled;
    notifyListeners();
    return AppLockChange.changed;
  }
}

/// Settings where there is no Settings window (phones, tablets, a desktop
/// whose window cannot open): a route with the window's tabs, over the
/// app's own models.
void main() {
  GeneralSettings general() => GeneralSettings(
    checkForUpdates: true,
    onCheckForUpdatesChanged: (_) async {},
  );

  PreviewDownloadsSettings preview() => PreviewDownloadsSettings(
    available: true,
    capacityBytes: 512 << 20,
    thresholdBytes: 100 << 20,
    onCapacityChanged: (_) async {},
    onThresholdChanged: (_) async {},
    onClearCache: () async => 0,
  );

  /// Opens Settings on [tab] from a button, as a command does.
  Future<void> open(
    WidgetTester tester,
    SettingsSections sections, {
    SettingsWindowTab tab = SettingsWindowTab.general,
    OpenSettingsWindow? openWindow,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openSettings(
                context,
                tab: tab,
                sections: () => sections,
                openWindow: openWindow,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  List<String?> tabLabels(WidgetTester tester) => [
    for (final tab in tester.widget<TabBar>(find.byType(TabBar)).tabs)
      (tab as Tab).text,
  ];

  /// A tab's sections in order, read from its list rather than its layout:
  /// the list builds lazily, so a row below the fold may not exist yet.
  List<Type> rowsOf(WidgetTester tester, SettingsWindowTab tab) => [
    for (final row
        in (tester
                    .widget<ListView>(find.byKey(PageStorageKey(tab)))
                    .childrenDelegate
                as SliverChildListDelegate)
            .children)
      if (row is! SizedBox) row.runtimeType,
  ];

  testWidgets('opens as a route on the tab asked for, with every tab the app '
      'has, and closes with Back', (tester) async {
    final backup = FakeBackupSettings();
    addTearDown(backup.dispose);
    final recovery = FakeRecoverySettings();
    addTearDown(recovery.dispose);
    final appearance = AppearanceController();
    addTearDown(appearance.dispose);
    final doubleClickAction = DoubleClickActionController();
    addTearDown(doubleClickAction.dispose);
    await open(
      tester,
      SettingsSections(
        general: general(),
        appearance: appearance,
        doubleClickAction: doubleClickAction,
        backup: backup,
        recovery: recovery,
      ),
      tab: SettingsWindowTab.sync,
    );

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Settings')),
      findsOneWidget,
    );
    expect(tabLabels(tester), ['General', 'Appearance', 'Editing', 'Sync']);
    // Sync: the account's enrollment, then Recovery.
    expect(find.byType(BackupSettingsSection), findsOneWidget);
    expect(find.text('Bookmark backup'), findsOneWidget);
    expect(find.byType(RecoverySection), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('opens the Settings window instead where there is one', (
    tester,
  ) async {
    final opened = <SettingsWindowTab>[];
    await open(
      tester,
      SettingsSections(general: general()),
      tab: SettingsWindowTab.editing,
      openWindow: (tab) async {
        opened.add(tab);
        return true;
      },
    );

    expect(opened, [SettingsWindowTab.editing]);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('falls back to the route when the window cannot open', (
    tester,
  ) async {
    await open(
      tester,
      SettingsSections(general: general()),
      openWindow: (_) async => false,
    );

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('updates.checkEnabled')), findsOneWidget);
  });

  testWidgets('General carries the update check, the app lock and the '
      'folders switch, in that order', (tester) async {
    final lock = _AppLock();
    addTearDown(lock.dispose);
    final grouping = DirectoryGroupingController();
    addTearDown(grouping.dispose);
    await open(
      tester,
      SettingsSections(
        general: general(),
        appLock: lock,
        directoryGrouping: grouping,
      ),
    );

    final updates = tester.getRect(
      find.byKey(const ValueKey('updates.checkEnabled')),
    );
    final appLock = tester.getRect(find.byType(AppLockSection));
    expect(appLock.top, greaterThan(updates.top));
    final folders = find.byKey(const ValueKey('view.foldersOnTop'));
    await tester.ensureVisible(folders);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(folders).top,
      greaterThan(tester.getRect(find.byType(AppLockSection)).top),
    );
  });

  testWidgets('Appearance carries the theme, then the editor text size, '
      'which writes through as the slider moves, then the font', (
    tester,
  ) async {
    final appearance = AppearanceController();
    addTearDown(appearance.dispose);
    final textSize = EditorTextSizeController();
    addTearDown(textSize.dispose);
    final font = EditorFontController();
    addTearDown(font.dispose);
    await open(
      tester,
      SettingsSections(
        general: general(),
        appearance: appearance,
        editorTextSize: textSize,
        editorFont: font,
      ),
      tab: SettingsWindowTab.appearance,
    );

    // The theme editor above is tall: each row is scrolled to before use.
    expect(rowsOf(tester, SettingsWindowTab.appearance), [
      AppearanceSection,
      EditorTextSizeSection,
      EditorFontSection,
    ]);
    final list = find.descendant(
      of: find.byKey(const PageStorageKey(SettingsWindowTab.appearance)),
      matching: find.byType(Scrollable),
    );

    final slider = find.byKey(const ValueKey('editor.textSize'));
    await tester.scrollUntilVisible(slider, 200, scrollable: list.first);
    await tester.pumpAndSettle();
    expect(find.text('14 pt'), findsOneWidget);
    tester.widget<Slider>(slider).onChanged!(20);
    await tester.pump();
    expect(textSize.value, 20);
    expect(find.text('20 pt'), findsOneWidget);

    final ligatures = find.byKey(const ValueKey('editor.ligatures'));
    await tester.scrollUntilVisible(ligatures, 200, scrollable: list.first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.ligatures')));
    await tester.pump();
    expect(font.value.ligatures, EditorLigatures.off);
  });

  testWidgets('Editing carries the double-click action, then the preview '
      'and download rows', (tester) async {
    final doubleClickAction = DoubleClickActionController();
    addTearDown(doubleClickAction.dispose);
    await open(
      tester,
      SettingsSections(
        doubleClickAction: doubleClickAction,
        previewDownloads: preview(),
      ),
      tab: SettingsWindowTab.editing,
    );

    expect(tabLabels(tester), ['Editing']);
    expect(rowsOf(tester, SettingsWindowTab.editing), [
      DoubleClickActionSection,
      PreviewDownloadsSection,
    ]);
    expect(find.byType(DoubleClickActionSection), findsOneWidget);
  });

  testWidgets('an app lock alone gives Settings its General tab', (
    tester,
  ) async {
    final lock = _AppLock();
    addTearDown(lock.dispose);
    await open(tester, SettingsSections(appLock: lock));

    expect(tabLabels(tester), ['General']);
    expect(find.byType(AppLockSection), findsOneWidget);
    expect(find.byKey(const ValueKey('updates.checkEnabled')), findsNothing);
  });

  testWidgets('with only a theme to set, Settings is Appearance alone', (
    tester,
  ) async {
    final appearance = AppearanceController();
    addTearDown(appearance.dispose);
    await open(tester, SettingsSections(appearance: appearance));

    expect(tabLabels(tester), ['Appearance']);
    expect(find.byKey(const ValueKey('updates.checkEnabled')), findsNothing);
    expect(find.byType(AppearanceSection), findsOneWidget);
  });

  testWidgets('the tabs a section-less boot has: none, and it says so', (
    tester,
  ) async {
    await open(tester, const SettingsSections());

    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Nothing to set here yet.'), findsOneWidget);
  });
}
