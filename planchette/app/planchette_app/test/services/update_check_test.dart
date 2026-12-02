import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_update/ghost_update.dart';
import 'package:planchette_app/l10n/app_localizations.dart';
import 'package:planchette_app/services/app_settings.dart';
import 'package:planchette_app/services/settings_dialog.dart';
import 'package:planchette_app/services/update_check.dart';
import 'package:planchette_app/widgets/update_banner.dart';
import 'package:seance_core/seance_core.dart' show UpdateChecker, UpdateInfo;

import 'memory_settings.dart';

/// Answers every check with [info], or with nothing.
class _FixedChecker extends UpdateChecker {
  _FixedChecker(this.info);

  final UpdateInfo? info;

  @override
  Future<UpdateInfo?> check(String currentVersion) async => info;
}

final _release = UpdateInfo(
  latestVersion: '9.9.9',
  releasesUrl: Uri.parse('https://github.com/L-K-M/Hauntware/releases'),
);

/// Planchette's launch update check, as the sibling apps run theirs: the
/// opt-out setting, its switch in Settings, and the banner.
void main() {
  group('the setting', () {
    test('is on by default and stored only when turned off', () {
      expect(const AppSettings().checkForUpdates, isTrue);
      expect(
        const AppSettings().toJson().containsKey('checkForUpdates'),
        isFalse,
      );
      const off = AppSettings(checkForUpdates: false);
      expect(off.toJson()['checkForUpdates'], isFalse);
      expect(AppSettings.fromJson(off.toJson()).checkForUpdates, isFalse);
    });

    test('an absent or damaged value reads as on', () {
      expect(AppSettings.fromJson(const {}).checkForUpdates, isTrue);
      expect(
        AppSettings.fromJson(const {'checkForUpdates': 'no'}).checkForUpdates,
        isTrue,
      );
    });

    test('a save that fails throws and keeps the value in force', () async {
      final store = MemorySettings()..failSaves = true;
      final settings = SettingsController(store: store);
      addTearDown(settings.dispose);

      await expectLater(
        settings.saveCheckForUpdates(false),
        throwsA(isA<SettingsNotSavedException>()),
      );
      expect(settings.value.checkForUpdates, isTrue);
    });
  });

  test('every release publishes the asset installed builds look up', () {
    // Renaming it would strand every installed Android build on its
    // version: they look the old name up for good.
    final manifest = File('../../../scripts/release-manifest.txt');
    expect(
      manifest.readAsLinesSync().map((line) => line.trim()),
      contains(planchetteAndroidReleaseAsset),
    );
  });

  Widget host(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('the Settings switch turns the check off, saved at once and '
      'kept through Cancel', (tester) async {
    final store = MemorySettings();
    final settings = SettingsController(store: store);
    addTearDown(settings.dispose);
    final updates = UpdateCheckController(
      checker: _FixedChecker(null),
      androidReleaseAsset: planchetteAndroidReleaseAsset,
      enabled: settings.value.checkForUpdates,
      onEnabledChanged: settings.saveCheckForUpdates,
    );
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => SettingsDialog.show(
              context,
              settings: settings,
              updates: updates,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('settings.checkForUpdates'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(updates.enabled, isFalse);
    expect(settings.value.checkForUpdates, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await settings.flush();
    expect(settings.value.checkForUpdates, isFalse);
    expect(store.stored, contains('"checkForUpdates":false'));
  });

  group('the banner', () {
    Future<UpdateCheckController> pumpBanner(
      WidgetTester tester, {
      required List<Uri> opened,
    }) async {
      final updates = UpdateCheckController(
        checker: _FixedChecker(_release),
        androidReleaseAsset: planchetteAndroidReleaseAsset,
      );
      addTearDown(updates.dispose);
      await tester.pumpWidget(
        host(
          UpdateBanner(
            updates: updates,
            openRelease: (url) async => opened.add(url),
          ),
        ),
      );
      return updates;
    }

    testWidgets('shows nothing until a newer release is found', (tester) async {
      await pumpBanner(tester, opened: []);

      expect(find.byKey(const ValueKey('update-banner')), findsNothing);
    });

    testWidgets('names the release, links to it off Android, and dismisses', (
      tester,
    ) async {
      final opened = <Uri>[];
      final updates = await pumpBanner(tester, opened: opened);

      await updates.checkForUpdate('1.0.0');
      await tester.pump();
      expect(find.text('Planchette 9.9.9 is available'), findsOneWidget);

      await tester.tap(find.text('View Release'));
      await tester.pump();
      expect(opened, [_release.releasesUrl]);

      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      expect(find.byKey(const ValueKey('update-banner')), findsNothing);
    });

    testWidgets('an opted-out check shows nothing', (tester) async {
      final updates = await pumpBanner(tester, opened: []);

      await updates.setEnabled(false);
      await updates.checkForUpdate('1.0.0');
      await tester.pump();
      expect(find.byKey(const ValueKey('update-banner')), findsNothing);
    });
  });

  test('a launch with no known version asks nothing', () async {
    var checks = 0;
    final updates = UpdateCheckController(
      checker: _CountingChecker(() => checks++),
      androidReleaseAsset: planchetteAndroidReleaseAsset,
    );
    addTearDown(updates.dispose);

    await checkForUpdateAtLaunch(updates, null);
    expect(checks, 0);
    await checkForUpdateAtLaunch(updates, '1.0.0');
    expect(checks, 1);
  });
}

class _CountingChecker extends UpdateChecker {
  _CountingChecker(this.onCheck);

  final void Function() onCheck;

  @override
  Future<UpdateInfo?> check(String currentVersion) async {
    onCheck();
    return null;
  }
}
