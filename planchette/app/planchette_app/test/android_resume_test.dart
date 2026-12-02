import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planchette_app/android_app.dart';
import 'package:planchette_app/planchette_app.dart';

import 'support/android_runner.dart';

/// Android only moves the app to the background when it leaves, and a
/// process it does not end resumes as it was. In a file of its own: of
/// two apps started with hot exit on, one after the other in one test
/// isolate, the second does not finish starting.
void main() {
  testWidgets(
    'back in the app after leaving it, the editor edits and the journal '
    'records again',
    (tester) async {
      final runner = mockAndroidRunner();
      await tester.runAsync(runAndroidApp);
      await tester.pumpAndSettle();
      final app = tester.widget<PlanchetteApp>(find.byType(PlanchetteApp));
      final workspace = app.workspace;
      workspace.active!.editor.text.text = 'before leaving';
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 200 && runner.exits() == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(runner.exits(), 1);
      // Left: the quit's lock holds while Android keeps the process.
      expect(workspace.interactionLocked, isTrue);

      // Android brings the same process back.
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(workspace.interactionLocked, isFalse);

      workspace.active!.editor.text.text = 'after coming back';
      File kept() => Directory('${runner.directory.path}/session')
          .listSync()
          .whereType<File>()
          .singleWhere((file) => file.path.endsWith('.json'));
      for (
        var i = 0;
        i < 300 && !kept().readAsStringSync().contains('after coming back');
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(kept().readAsStringSync(), contains('after coming back'));

      // Leaving again freezes the journal, so nothing writes as the test
      // tears the app down.
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 200 && runner.exits() < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(runner.exits(), 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleFiles(tester);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
