import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets file work the app started inside the test's fake-async zone run to
/// its end: real IO completes only while real time passes, and what follows
/// it only on a pump. A write or listing left halfway holds a handle that
/// stops Windows from deleting the temporary folder.
Future<void> settleFiles(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

/// Mocks the Android runner over a temporary files folder, answering how
/// many times the app asked to exit.
({Directory directory, int Function() exits}) mockAndroidRunner() {
  final directory = Directory.systemTemp.createTempSync(
    'planchette-android-test-',
  );
  addTearDown(() => directory.deleteSync(recursive: true));
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const documents = MethodChannel('planchette/documents');
  messenger.setMockMethodCallHandler(
    documents,
    (call) async => switch (call.method) {
      'settingsPath' => '${directory.path}/settings.json',
      'recoveries' => <String>[],
      _ => throw StateError('Unexpected Android startup call: ${call.method}'),
    },
  );
  var exits = 0;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') exits++;
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(documents, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  return (directory: directory, exits: () => exits);
}
