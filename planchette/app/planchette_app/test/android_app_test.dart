import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_ui/ghost_ui.dart' show commandPaletteQueryKey;
import 'package:planchette_app/android_app.dart';
import 'package:planchette_app/planchette_app.dart';
import 'package:planchette_app/services/document_workspace.dart';
import 'package:planchette_app/services/settings_dialog.dart';

import 'services/document_workspace_test.dart'
    show FakeDialogs, MemoryDocuments;
import 'services/memory_settings.dart';
import 'support/android_runner.dart';

void main() {
  testWidgets(
    'Android Back keeps unsaved edits for the next launch without asking',
    (tester) async {
      final runner = mockAndroidRunner();
      await tester.runAsync(runAndroidApp);
      await tester.pumpAndSettle();
      final app = tester.widget<PlanchetteApp>(find.byType(PlanchetteApp));
      app.workspace.active!.editor.text.text = 'keep my edits';
      await tester.pumpAndSettle();
      // The journal writes real files: let real time pass for them, and
      // frames for what waits on them.
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 200 && runner.exits() == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pumpAndSettle();
      expect(runner.exits(), 1);
      expect(find.textContaining('Save changes'), findsNothing);
      final kept = Directory(
        '${runner.directory.path}/session',
      ).listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
      expect(kept.single.readAsStringSync(), contains('keep my edits'));
      await tester.pumpWidget(const SizedBox.shrink());
      await settleFiles(tester);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'with nothing unsaved, Back is the platform\'s and leaves the app',
    (tester) async {
      final runner = mockAndroidRunner();
      // Hot exit off, so no journal writes behind the test's back.
      File(
        '${runner.directory.path}/settings.json',
      ).writeAsStringSync('{"unsavedOnQuit":"ask"}');
      await tester.runAsync(runAndroidApp);
      await tester.pumpAndSettle();
      final app = tester.widget<PlanchetteApp>(find.byType(PlanchetteApp));
      bool backLeaves() => tester
          .widget<PopScope<Object?>>(
            find.byWidgetPredicate((widget) => widget is PopScope),
          )
          .canPop;
      expect(backLeaves(), isTrue);

      // Unsaved text hands Back to the guard instead.
      app.workspace.active!.editor.text.text = 'unsaved';
      await tester.pumpAndSettle();
      expect(backLeaves(), isFalse);
      app.workspace.active!.editor.text.text = '';
      await tester.pumpAndSettle();
      expect(backLeaves(), isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(runner.exits(), 1);
      expect(find.textContaining('Save changes'), findsNothing);
      expect(app.workspace.interactionLocked, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleFiles(tester);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('Android opens server files from Commands, as the desktop does', (
    tester,
  ) async {
    final runner = mockAndroidRunner();
    // Hot exit off: no journal for this second Android app in the file.
    File(
      '${runner.directory.path}/settings.json',
    ).writeAsStringSync('{"unsavedOnQuit":"ask"}');
    await tester.runAsync(runAndroidApp);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Commands'));
    await tester.pumpAndSettle();
    expect(find.text('Open Server…'), findsOneWidget);
    expect(find.text('Recover Remote Edits…'), findsOneWidget);
    // Folders stay a desktop feature: Android has no folder to list.
    expect(find.text('Open Folder…'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await settleFiles(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets(
    'Android starts without desktop channels and guards system Back',
    (tester) async {
      final runner = mockAndroidRunner();
      // With hot exit off, Back asks as it always did.
      File(
        '${runner.directory.path}/settings.json',
      ).writeAsStringSync('{"unsavedOnQuit":"ask"}');
      await tester.runAsync(runAndroidApp);
      await tester.pumpAndSettle();
      final app = tester.widget<PlanchetteApp>(find.byType(PlanchetteApp));
      final tab = app.workspace.active!;
      tab.editor.text.text = 'keep my edits';
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Save changes to “Untitled”?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(runner.exits(), 0);
      expect(tab.editor.text.text, 'keep my edits');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Don’t save'));
      await tester.runAsync(app.settings.flush);
      await tester.pumpAndSettle();
      expect(runner.exits(), 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleFiles(tester);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('the Android app bar opens Settings from its gear', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final workspace = DocumentWorkspace(
      store: MemoryDocuments(),
      dialogs: FakeDialogs(),
    );
    addTearDown(workspace.dispose);
    workspace.newDocument();
    await tester.pumpWidget(
      PlanchetteApp(workspace: workspace, settings: testSettings()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('Android commands fit a phone above the keyboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final workspace = DocumentWorkspace(
      store: MemoryDocuments(),
      dialogs: FakeDialogs(),
    );
    addTearDown(workspace.dispose);
    final tab = workspace.newDocument()!;
    await tester.pumpWidget(
      PlanchetteApp(workspace: workspace, settings: testSettings()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MenuBar), findsNothing);
    await tester.tap(find.byTooltip('Commands'));
    await tester.pumpAndSettle();
    expect(find.text('Save As…'), findsOneWidget);
    expect(find.text('Settings…'), findsOneWidget);
    expect(find.text('Open Containing Folder'), findsNothing);
    expect(find.text('Open Folder…'), findsNothing);
    // Built here without the app's remote files, unlike runAndroidApp.
    expect(find.text('Open Server…'), findsNothing);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byKey(commandPaletteQueryKey), 'Settings');
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.tap(find.text('Settings…'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final field = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.controller == tab.editor.text,
    );
    await tester.enterText(field, 'Android editing');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(tab.editor.text.text, 'Android editing');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));
}
