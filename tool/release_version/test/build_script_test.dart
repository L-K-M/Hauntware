@TestOn('posix')
library;

// Release tooling stays outside the shipped applications.
// ignore_for_file: avoid_relative_lib_imports

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory sandbox;

  setUp(() {
    sandbox = Directory.systemTemp.createTempSync(
      'hauntware-build-script-test-',
    );
    _writeProducts(sandbox);
  });

  tearDown(() {
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  test('--check prints the resolved config without building', () async {
    final result = await _runBuild(sandbox, ['--check']);

    expect(result.exitCode, 0, reason: result.stderr as String);
    expect(result.stdout, contains('planchette'));
    expect(result.stdout, contains('seance'));
    expect(result.stdout, contains('poltergeist'));
    expect(result.stdout, contains('klabautermann'));
    expect(result.stdout, contains('ready'));
    expect(result.stdout, contains('missing'));
    // --check builds nothing.
    expect(Directory(p.join(sandbox.path, 'dist')).existsSync(), isFalse);
  });

  test('--help prints the contract header', () async {
    final result = await _runBuild(sandbox, ['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Usage'));
  });

  test('unknown arguments fail with a usage hint', () async {
    final result = await _runBuild(sandbox, ['--bogus']);

    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('Unknown argument'));
  });

  test(
    'a default run builds feasible products, skips missing, stages dist',
    () async {
      final result = await _runBuild(sandbox, const []);

      expect(result.exitCode, 0, reason: result.stderr as String);
      // The fake product builds emitted their marker artifacts.
      expect(
        File(p.join(sandbox.path, 'dist', 'planchette-artifact')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(sandbox.path, 'dist', 'seance-artifact')).existsSync(),
        isTrue,
      );
      // poltergeist and klabautermann have no build script in this
      // fixture: skipped.
      expect(result.stdout, contains('skip poltergeist'));
      expect(result.stdout, contains('skip klabautermann'));
      expect(result.stdout, contains('Build summary'));
    },
  );

  test('an explicitly named missing product fails', () async {
    final result = await _runBuild(sandbox, ['poltergeist']);

    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('poltergeist'));
  });

  test('klabautermann can be named explicitly', () async {
    final script = File(
      p.join(sandbox.path, 'klabautermann', 'scripts', 'build.sh'),
    )..parent.createSync(recursive: true);
    script.writeAsStringSync('''#!/usr/bin/env bash
set -euo pipefail
dist="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")/.." && pwd)/dist"
mkdir -p "\$dist"
touch "\$dist/klabautermann-artifact"
''');
    Process.runSync('chmod', ['+x', script.path]);

    final result = await _runBuild(sandbox, ['klabautermann']);

    expect(result.exitCode, 0, reason: result.stderr as String);
    expect(result.stdout, contains('klabautermann  built'));
    expect(
      File(p.join(sandbox.path, 'dist', 'klabautermann-artifact')).existsSync(),
      isTrue,
    );
    // Only the named product runs.
    expect(result.stdout, isNot(contains('planchette')));
  });

  test('a failing product build propagates a nonzero exit', () async {
    final result = await _runBuild(
      sandbox,
      const [],
      environment: {'FAKE_BUILD_FAIL': 'seance'},
    );

    expect(result.exitCode, isNot(0));
    expect(result.stdout, contains('seance  FAILED'));
    // The summary still reports the products that built.
    expect(result.stdout, contains('planchette  built'));
  });

  test('--debug forwards the debug profile to each product', () async {
    final result = await _runBuild(sandbox, ['--debug', 'seance']);

    expect(result.exitCode, 0, reason: result.stderr as String);
    expect(
      File(p.join(sandbox.path, 'seance', 'mode.marker')).readAsStringSync(),
      contains('--debug'),
    );
  });

  group('--install', () {
    test('forwards --install to each product and opens /Applications on '
        'macOS', () async {
      final host = _fakeHost(sandbox, 'Darwin');
      final result = await _runBuild(sandbox, [
        '--install',
        '--debug',
      ], environment: host.environment);

      expect(result.exitCode, 0, reason: result.stderr as String);
      for (final product in ['planchette', 'seance']) {
        final args = File(
          p.join(sandbox.path, product, 'mode.marker'),
        ).readAsStringSync();
        expect(args, contains('--install'), reason: product);
        expect(args, contains('--debug'), reason: product);
      }
      // One Finder window: /Applications, not dist/.
      expect(host.opened(), ['/Applications']);
    });

    test('opens nothing on other hosts', () async {
      final host = _fakeHost(sandbox, 'Linux');
      final result = await _runBuild(sandbox, [
        '--install',
      ], environment: host.environment);

      expect(result.exitCode, 0, reason: result.stderr as String);
      expect(host.opened(), isEmpty);
    });

    test('--check reports the install mode', () async {
      final result = await _runBuild(sandbox, ['--check', '--install']);

      expect(result.exitCode, 0, reason: result.stderr as String);
      expect(result.stdout, contains('Install: yes'));
    });
  });

  test('a default macOS run opens dist/ once, not per product', () async {
    final host = _fakeHost(sandbox, 'Darwin');
    final result = await _runBuild(
      sandbox,
      const [],
      environment: host.environment,
    );

    expect(result.exitCode, 0, reason: result.stderr as String);
    expect(host.opened(), [p.join(sandbox.path, 'dist')]);
    // Products learn they are orchestrated, so they reveal nothing.
    expect(
      File(
        p.join(sandbox.path, 'seance', 'orchestrated.marker'),
      ).readAsStringSync(),
      '1',
    );
  });

  test('Séance stops before Flutter on macOS without CocoaPods', () async {
    // A copy of the real product script in a scratch tree, so a regression
    // cannot reach Flutter or write into the checkout.
    final seance = Directory(p.join(sandbox.path, 'seance-real'));
    Directory(
      p.join(seance.path, 'app', 'seance_app', 'macos'),
    ).createSync(recursive: true);
    final script = _copyProductBuild('seance', seance.path);
    final host = _fakeHost(sandbox, 'Darwin');
    final bin = p.join(sandbox.path, 'fake-bin');
    final flutterLog = File(p.join(sandbox.path, 'flutter.log'));
    Directory(bin).createSync(recursive: true);
    File(p.join(bin, 'flutter')).writeAsStringSync('''#!/usr/bin/env bash
printf '%s\\n' "\$*" >> "${flutterLog.path}"
''');
    Process.runSync('chmod', ['+x', p.join(bin, 'flutter')]);

    final result = await Process.run(
      'bash',
      [script.path, 'app'],
      environment: {
        ...Platform.environment,
        ...host.environment,
        // System directories only: no CocoaPods, whatever the test host has.
        'PATH': '$bin:/usr/bin:/bin',
      },
    );

    expect(
      result.exitCode,
      isNot(0),
      reason: '${result.stdout}${result.stderr}',
    );
    expect(result.stderr, contains('CocoaPods'));
    expect(flutterLog.existsSync(), isFalse);
  });

  // An incremental Xcode build does not re-seal an existing bundle after
  // Flutter's embed phase rewrites its frameworks, so each product script
  // must hand Flutter a build tree without the previous app.
  group('a macOS build starts without the previous app bundle', () {
    for (final (product, appDir, bundle) in const [
      ('planchette', 'planchette_app', 'Planchette.app'),
      ('seance', 'seance_app', 'Seance.app'),
      ('poltergeist', 'poltergeist_app', 'Poltergeist.app'),
      ('klabautermann', 'klabautermann_app', 'Klabautermann.app'),
    ]) {
      test(product, () async {
        final root = Directory(p.join(sandbox.path, '$product-real'));
        final app = p.join(root.path, 'app', appDir);
        Directory(p.join(app, 'macos')).createSync(recursive: true);
        // Seed a minimal ad-hoc signing project so the missing-project guard
        // passes; the test focuses on bundle cleanup, not signing.
        File(
          p.join(app, 'macos', 'Runner.xcodeproj', 'project.pbxproj'),
        ).parent.createSync(recursive: true);
        File(
          p.join(app, 'macos', 'Runner.xcodeproj', 'project.pbxproj'),
        ).writeAsStringSync('''
buildSettings = {
  "CODE_SIGN_IDENTITY[sdk=macosx*]" = "-";
  CODE_SIGN_STYLE = Manual;
  DEVELOPMENT_TEAM = "";
};
''');
        final products = p.join(app, 'build', 'macos', 'Build', 'Products');
        Directory(
          p.join(products, 'Release', bundle, 'Contents'),
        ).createSync(recursive: true);
        final script = _copyProductBuild(product, root.path);

        final host = _fakeHost(sandbox, 'Darwin');
        final bin = p.join(sandbox.path, 'fake-bin');
        final buildLog = File(p.join(sandbox.path, 'flutter-build.log'));
        // At `flutter build`, record which bundles the build tree still has.
        File(p.join(bin, 'flutter')).writeAsStringSync('''#!/usr/bin/env bash
if [[ "\$1" == build ]]; then
  ls "${p.join(products, 'Release')}" > "${buildLog.path}"
fi
''');
        File(p.join(bin, 'pod')).writeAsStringSync('#!/usr/bin/env bash\n');
        Process.runSync('chmod', [
          '+x',
          p.join(bin, 'flutter'),
          p.join(bin, 'pod'),
        ]);

        final result = await Process.run(
          'bash',
          [script.path, 'app'],
          environment: {...Platform.environment, ...host.environment},
        );

        expect(
          buildLog.existsSync(),
          isTrue,
          reason: '${result.stdout}${result.stderr}',
        );
        expect(buildLog.readAsStringSync(), isNot(contains(bundle)));
        // Only the bundle goes; the rest of the build tree is the cache.
        expect(Directory(p.join(products, 'Release')).existsSync(), isTrue);
      });
    }
  });

  // A step that fails after its build succeeded must still fail the run:
  // the suite build reads the exit status to decide what it ships.
  group('a product build fails when a later step fails', () {
    for (final (product, appDir) in const [
      ('seance', 'seance_app'),
      ('poltergeist', 'poltergeist_app'),
      ('klabautermann', 'klabautermann_app'),
    ]) {
      test('$product: the app cannot be copied into dist/', () async {
        final build = _realProductBuild(sandbox, product, appDir, 'Linux');
        // A file where dist/ belongs makes every copy into it fail.
        File(p.join(build.root, 'dist')).writeAsStringSync('');

        final result = await build.run(['app']);

        expect(result.exitCode, isNot(0), reason: '${result.stdout}');
        expect(result.stdout, contains('app: FAILED (copy to dist/)'));
      });

      test('$product: the APK cannot be copied into dist/', () async {
        final build = _realProductBuild(sandbox, product, appDir, 'Linux');
        File(p.join(build.root, 'dist')).writeAsStringSync('');

        final result = await build.run(['apk']);

        expect(result.exitCode, isNot(0), reason: '${result.stdout}');
        expect(result.stdout, contains('apk: FAILED (copy to dist/)'));
      });

      test(
        '$product: a stale debug APK is not staged as the release',
        () async {
          final build = _realProductBuild(sandbox, product, appDir, 'Linux');
          final outputs = Directory(
            p.join(
              build.root,
              'app',
              appDir,
              'build',
              'app',
              'outputs',
              'flutter-apk',
            ),
          )..createSync(recursive: true);
          // A debug build's leftover, which sorts before app-release.apk.
          File(
            p.join(outputs.path, 'app-debug.apk'),
          ).writeAsStringSync('debug');

          final result = await build.run(['apk']);

          expect(result.exitCode, 0, reason: '${result.stdout}');
          final staged = Directory(p.join(build.root, 'dist'))
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.apk'))
              .single;
          expect(staged.readAsStringSync(), isEmpty);
        },
      );

      test('$product: Linux packaging fails', () async {
        final build = _realProductBuild(sandbox, product, appDir, 'Linux');
        final packager = File(p.join(build.root, 'scripts', 'package-linux.sh'))
          ..writeAsStringSync('#!/usr/bin/env bash\nexit 1\n');
        Process.runSync('chmod', ['+x', packager.path]);

        final result = await build.run(['app']);

        expect(result.exitCode, isNot(0), reason: '${result.stdout}');
        expect(result.stdout, contains('packages: FAILED'));
      });
    }

    test('seance: the server binary cannot be copied into dist/', () async {
      final build = _realProductBuild(sandbox, 'seance', 'seance_app', 'Linux');
      // The script runs `dart build cli` inside the server package.
      Directory(
        p.join(build.root, 'packages', 'seance_sync_server'),
      ).createSync(recursive: true);
      File(p.join(build.root, 'dist')).writeAsStringSync('');

      final result = await build.run(['server']);

      expect(result.exitCode, isNot(0), reason: '${result.stdout}');
      expect(result.stdout, contains('server: FAILED (copy to dist/)'));
      expect(result.stdout, isNot(contains('server: built')));
    });
  });

  // --install also puts each product on the connected Android device:
  // the shared body builds the APK beside the host's app and installs the
  // staged copy through adb, and Planchette's own build.sh does the same.
  group('--install on an Android device', () {
    for (final (product, appDir, apk) in const [
      ('seance', 'seance_app', 'seance.apk'),
      ('poltergeist', 'poltergeist_app', 'poltergeist.apk'),
      ('klabautermann', 'klabautermann_app', 'klabautermann-preview.apk'),
    ]) {
      test('$product: installs the app and the APK', () async {
        final build = _realProductBuild(sandbox, product, appDir, 'Linux');

        final result = await build.run(['--install']);

        expect(result.exitCode, 0, reason: _output(result));
        expect(result.stdout, contains('targets: app apk\n'));
        expect(build.flutterBuilds(), ['build linux', 'build apk']);
        expect(
          Directory(p.join(build.home, '.local', 'opt', product)).existsSync(),
          isTrue,
        );
        expect(_installs(build.adbCalls()), [
          '-s phone-1 install -r ${p.join(build.root, 'dist', apk)}',
        ]);
        expect(result.stdout, contains('apk: installed -> phone-1'));
      });
    }

    test('seance: named targets without app or apk get the app', () async {
      final build = _realProductBuild(sandbox, 'seance', 'seance_app', 'Linux');
      Directory(
        p.join(build.root, 'packages', 'seance_sync_server'),
      ).createSync(recursive: true);

      final result = await build.run(['server', '--install']);

      expect(result.exitCode, 0, reason: _output(result));
      expect(result.stdout, contains('targets: server app\n'));
      expect(result.stdout, contains('app: installed'));
      expect(build.adbCalls(), isEmpty);
    });

    // The device rules are the shared helper's, so one product covers
    // them for the suite.
    group('poltergeist', () {
      _ProductBuild poltergeist() =>
          _realProductBuild(sandbox, 'poltergeist', 'poltergeist_app', 'Linux');
      String apk(_ProductBuild build) =>
          p.join(build.root, 'dist', 'poltergeist.apk');

      test('apk --install builds and installs only the APK', () async {
        final build = poltergeist();

        final result = await build.run(['apk', '--install']);

        expect(result.exitCode, 0, reason: _output(result));
        expect(result.stdout, contains('targets: apk\n'));
        expect(build.flutterBuilds(), ['build apk']);
        expect(Directory(p.join(build.home, '.local')).existsSync(), isFalse);
        expect(_installs(build.adbCalls()), [
          '-s phone-1 install -r ${apk(build)}',
        ]);
      });

      test('a build without --install never runs adb', () async {
        final build = poltergeist();

        final result = await build.run(['apk']);

        expect(result.exitCode, 0, reason: _output(result));
        expect(build.adbCalls(), isEmpty);
      });

      test('with no device connected the APK stays in dist/', () async {
        final build = poltergeist();

        final result = await build.run(['--install'], {'FAKE_ADB_DEVICES': ''});

        expect(result.exitCode, 0, reason: _output(result));
        expect(
          result.stdout,
          contains('apk: install skipped (no connected device)'),
        );
        expect(result.stdout, contains('app: installed'));
        expect(File(apk(build)).existsSync(), isTrue);
        expect(_installs(build.adbCalls()), isEmpty);
      });

      test("adb's daemon notices and CRLF lines are not devices", () async {
        final build = poltergeist();

        final result = await build.run(
          ['apk', '--install'],
          {
            'FAKE_ADB_DEVICES':
                '* daemon not running; starting now at tcp:5037\n'
                '* daemon started successfully\n'
                'phone-1\tdevice\r',
          },
        );

        expect(result.exitCode, 0, reason: _output(result));
        expect(_installs(build.adbCalls()), [
          '-s phone-1 install -r ${apk(build)}',
        ]);
      });

      for (final state in ['unauthorized', 'offline']) {
        test('an $state device fails the install', () async {
          final build = poltergeist();

          final result = await build.run(
            ['apk', '--install'],
            {'FAKE_ADB_DEVICES': 'phone-1\t$state'},
          );

          expect(result.exitCode, isNot(0), reason: _output(result));
          expect(
            result.stdout,
            contains('apk: install FAILED (device not ready)'),
          );
          expect(result.stderr, contains('authorize USB debugging'));
          expect(_installs(build.adbCalls()), isEmpty);
        });
      }

      test('several ready devices need ANDROID_SERIAL', () async {
        final build = poltergeist();
        const devices = 'phone-1\tdevice\nphone-2\tdevice';

        final ambiguous = await build.run(
          ['apk', '--install'],
          {'FAKE_ADB_DEVICES': devices},
        );

        expect(ambiguous.exitCode, isNot(0), reason: _output(ambiguous));
        expect(
          ambiguous.stdout,
          contains('apk: install FAILED (several devices)'),
        );
        expect(ambiguous.stderr, contains('ANDROID_SERIAL'));
        expect(_installs(build.adbCalls()), isEmpty);

        final chosen = await build.run(
          ['apk', '--install'],
          {'FAKE_ADB_DEVICES': devices, 'ANDROID_SERIAL': 'phone-2'},
        );

        expect(chosen.exitCode, 0, reason: _output(chosen));
        expect(_installs(build.adbCalls()), [
          '-s phone-2 install -r ${apk(build)}',
        ]);
      });

      for (final (name, devices) in const [
        ('a missing', 'phone-1\tdevice'),
        ('an offline', 'phone-1\tdevice\nphone-2\toffline'),
      ]) {
        test('$name ANDROID_SERIAL device fails the install', () async {
          final build = poltergeist();

          final result = await build.run(
            ['apk', '--install'],
            {'FAKE_ADB_DEVICES': devices, 'ANDROID_SERIAL': 'phone-2'},
          );

          expect(result.exitCode, isNot(0), reason: _output(result));
          expect(result.stderr, contains('ANDROID_SERIAL=phone-2'));
          expect(_installs(build.adbCalls()), isEmpty);
        });
      }

      test('a failing adb devices fails the install', () async {
        final build = poltergeist();

        final result = await build.run(
          ['apk', '--install'],
          {'FAKE_ADB_DEVICES_FAIL': '1'},
        );

        expect(result.exitCode, isNot(0), reason: _output(result));
        expect(result.stdout, contains('apk: install FAILED (adb devices)'));
        expect(_installs(build.adbCalls()), isEmpty);
      });

      test('a failed adb install fails the run', () async {
        final build = poltergeist();

        final result = await build.run(
          ['apk', '--install'],
          {'FAKE_ADB_INSTALL_FAIL': '1'},
        );

        expect(result.exitCode, isNot(0), reason: _output(result));
        expect(result.stdout, contains('apk: install FAILED (adb install)'));
        expect(result.stdout, isNot(contains('apk: installed')));
      });

      test("uses the SDK's adb, else the one on PATH", () async {
        final build = poltergeist();
        final sdkAdb = p.join(build.sdk, 'platform-tools', 'adb');
        final pathAdb = p.join(build.bin, 'adb');
        _writeFakeAdb(pathAdb);

        final fromSdk = await build.run(['apk', '--install']);

        expect(fromSdk.exitCode, 0, reason: _output(fromSdk));
        expect({for (final call in build.adbCalls()) call.adb}, {sdkAdb});

        File(sdkAdb).deleteSync();
        final fromPath = await build.run(['apk', '--install']);

        expect(fromPath.exitCode, 0, reason: _output(fromPath));
        expect(build.adbCalls().last.adb, pathAdb);
        expect(build.adbCalls().last.args, contains(' install '));
      });

      test('without adb the install fails', () async {
        final build = poltergeist();
        File(p.join(build.sdk, 'platform-tools', 'adb')).deleteSync();

        final result = await build.run(
          ['apk', '--install'],
          // The fakes and the system directories: no adb anywhere.
          {'PATH': '${build.bin}:/usr/bin:/bin'},
        );

        expect(result.exitCode, isNot(0), reason: _output(result));
        expect(result.stdout, contains('apk: install FAILED (adb not found)'));
      }, skip: _systemAdb ? 'this host has adb in /usr/bin or /bin' : false);

      test('without an Android SDK --install still installs the app', () async {
        final build = poltergeist();

        final result = await build.run(['--install'], {'ANDROID_SDK_ROOT': ''});

        expect(result.exitCode, 0, reason: _output(result));
        expect(result.stdout, contains('apk: skipped'));
        expect(result.stdout, contains('app: installed'));
        expect(build.flutterBuilds(), ['build linux']);
        expect(build.adbCalls(), isEmpty);
      });

      test('a failed APK build or copy installs nothing', () async {
        final build = poltergeist();
        // An earlier run's APK must not stand in for this run's.
        File(apk(build))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('stale');

        final failedBuild = await build.run(
          ['apk', '--install'],
          {'FAKE_APK_BUILD_FAIL': '1'},
        );

        expect(failedBuild.exitCode, isNot(0), reason: _output(failedBuild));

        Directory(p.join(build.root, 'dist')).deleteSync(recursive: true);
        File(p.join(build.root, 'dist')).writeAsStringSync('');
        final failedCopy = await build.run(['apk', '--install']);

        expect(failedCopy.exitCode, isNot(0), reason: _output(failedCopy));
        expect(build.adbCalls(), isEmpty);
      });
    });

    // Planchette's own build.sh, on a fake Windows host: its desktop
    // "install" there only names the portable build, so nothing outside
    // the scratch tree changes.
    group('planchette', () {
      _ProductBuild planchette() => _realProductBuild(
        sandbox,
        'planchette',
        'planchette_app',
        'MINGW64_NT-10.0',
      );
      String apk(_ProductBuild build) =>
          p.join(build.root, 'dist', 'planchette-android.apk');

      test('--install builds and installs the app and the APK', () async {
        final build = planchette();

        final result = await build.run(['--install']);

        expect(result.exitCode, 0, reason: _output(result));
        expect(build.flutterBuilds(), [
          'build windows --release',
          'build apk --release',
        ]);
        expect(result.stdout, contains('The Windows build is portable'));
        expect(_installs(build.adbCalls()), [
          '-s phone-1 install -r ${apk(build)}',
        ]);
      });

      test('--install without an Android SDK skips the APK', () async {
        final build = planchette();

        final result = await build.run(['--install'], {'ANDROID_SDK_ROOT': ''});

        expect(result.exitCode, 0, reason: _output(result));
        expect(build.flutterBuilds(), ['build windows --release']);
        expect(result.stdout, contains('Skipped the APK'));
        expect(build.adbCalls(), isEmpty);
      });

      test('app --install builds no APK', () async {
        final build = planchette();

        final result = await build.run(['app', '--install']);

        expect(result.exitCode, 0, reason: _output(result));
        expect(build.flutterBuilds(), ['build windows --release']);
        expect(build.adbCalls(), isEmpty);
      });

      test(
        'android --install with no device connected keeps the APK',
        () async {
          final build = planchette();

          final result = await build.run(
            ['android', '--install'],
            {'FAKE_ADB_DEVICES': ''},
          );

          expect(result.exitCode, 0, reason: _output(result));
          expect(build.flutterBuilds(), ['build apk --release']);
          expect(result.stdout, contains('no Android device connected'));
          expect(File(apk(build)).existsSync(), isTrue);
          expect(_installs(build.adbCalls()), isEmpty);
        },
      );

      test('android --install fails when adb cannot install', () async {
        final build = planchette();

        final result = await build.run(
          ['android', '--install'],
          {'FAKE_ADB_INSTALL_FAIL': '1'},
        );

        expect(result.exitCode, isNot(0), reason: _output(result));
        expect(_installs(build.adbCalls()), hasLength(1));
      });
    });
  });

  test('runs from an arbitrary working directory', () async {
    final elsewhere = Directory(p.join(sandbox.path, 'elsewhere'))
      ..createSync();
    final script = File(p.join(_repositoryRoot().path, 'scripts', 'build.sh'));
    final result = await Process.run(
      'bash',
      [script.path, '--check'],
      workingDirectory: elsewhere.path,
      environment: {
        ...Platform.environment,
        'HAUNTWARE_BUILD_ROOT': sandbox.path,
      },
    );

    expect(result.exitCode, 0, reason: result.stderr as String);
    expect(result.stdout, contains('Root:  ${sandbox.path}'));
  });
}

Future<ProcessResult> _runBuild(
  Directory root,
  List<String> arguments, {
  Map<String, String> environment = const {},
}) {
  return Process.run(
    'bash',
    [p.join(_repositoryRoot().path, 'scripts', 'build.sh'), ...arguments],
    environment: {
      ...Platform.environment,
      ...environment,
      'HAUNTWARE_BUILD_ROOT': root.path,
    },
  );
}

/// A product build in a scratch tree; see [_realProductBuild].
typedef _ProductBuild = ({
  String root,
  String home,
  String sdk,
  String bin,
  Future<ProcessResult> Function(List<String>, [Map<String, String>]) run,
  List<String> Function() flutterBuilds,
  List<({String adb, String args})> Function() adbCalls,
});

/// A copy of [product]'s real build script in a scratch tree on a fake
/// [system] host whose tools succeed: `dart` and `flutter` write the
/// artifact each build step stages, and an Android SDK is present whose
/// `adb` lists one ready device, phone-1, and installs on it. HOME is a
/// scratch directory. Tests break one step and run the script with [run],
/// whose environment argument overrides these settings and the fakes':
///
///   FAKE_APK_BUILD_FAIL    `flutter build apk` fails
///   FAKE_ADB_DEVICES       the device lines `adb devices` prints
///   FAKE_ADB_DEVICES_FAIL  `adb devices` fails
///   FAKE_ADB_INSTALL_FAIL  `adb install` fails
///
/// [_ProductBuild.flutterBuilds] lists the `flutter build` calls and
/// [_ProductBuild.adbCalls] each adb call's binary and arguments.
_ProductBuild _realProductBuild(
  Directory sandbox,
  String product,
  String appDir,
  String system,
) {
  final root = p.join(sandbox.path, '$product-real');
  final app = p.join(root, 'app', appDir);
  for (final platform in ['linux', 'windows', 'android']) {
    Directory(p.join(app, platform)).createSync(recursive: true);
  }
  final script = _copyProductBuild(product, root);
  final packager = File(p.join(root, 'scripts', 'package-linux.sh'))
    ..writeAsStringSync('#!/usr/bin/env bash\n');
  final sdk = p.join(sandbox.path, 'android-sdk');
  Directory(p.join(sdk, 'platforms')).createSync(recursive: true);
  _writeFakeAdb(p.join(sdk, 'platform-tools', 'adb'));
  final home = Directory(p.join(sandbox.path, 'home'))..createSync();
  final flutterLog = File(p.join(sandbox.path, 'flutter-builds.log'));
  final adbLog = File(p.join(sandbox.path, 'adb.log'));

  final host = _fakeHost(sandbox, system);
  final bin = p.join(sandbox.path, 'fake-bin');
  File(p.join(bin, 'flutter')).writeAsStringSync(r'''#!/usr/bin/env bash
[[ "$1" == build ]] || exit 0
printf '%s\n' "$*" >> "$FAKE_FLUTTER_LOG"
case "$2" in
  linux) mkdir -p build/linux/x64/release/bundle ;;
  windows) mkdir -p build/windows/x64/runner/Release ;;
  apk) [[ -z "${FAKE_APK_BUILD_FAIL:-}" ]] || exit 1
       mkdir -p build/app/outputs/flutter-apk
       touch build/app/outputs/flutter-apk/app-release.apk ;;
esac
''');
  // `dart build cli -o <dir>` writes <dir>/bundle/{bin,lib}.
  File(p.join(bin, 'dart')).writeAsStringSync(r'''#!/usr/bin/env bash
[[ "$1 $2" == "build cli" ]] || exit 0
while [[ $# -gt 0 && "$1" != -o ]]; do shift; done
mkdir -p "$2/bundle/bin" "$2/bundle/lib"
touch "$2/bundle/bin/seance_sync_server"
''');
  Process.runSync('chmod', [
    '+x',
    packager.path,
    p.join(bin, 'flutter'),
    p.join(bin, 'dart'),
  ]);

  List<String> lines(File log) =>
      log.existsSync() ? log.readAsLinesSync() : <String>[];

  return (
    root: root,
    home: home.path,
    sdk: sdk,
    bin: bin,
    run: (arguments, [environment = const {}]) => Process.run(
      'bash',
      [script.path, ...arguments],
      environment: {
        ...Platform.environment,
        ...host.environment,
        'ANDROID_SDK_ROOT': sdk,
        'ANDROID_HOME': '',
        'ANDROID_SERIAL': '',
        'HOME': home.path,
        'FAKE_FLUTTER_LOG': flutterLog.path,
        'FAKE_ADB_LOG': adbLog.path,
        ...environment,
      },
    ),
    flutterBuilds: () => lines(flutterLog),
    adbCalls: () => [
      for (final line in lines(adbLog))
        (adb: line.split('\t').first, args: line.split('\t').last),
    ],
  );
}

/// An `adb` at [path] that appends `<its path><TAB><arguments>` to
/// FAKE_ADB_LOG and answers as [_realProductBuild] describes.
void _writeFakeAdb(String path) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\t%s\n' "$0" "$*" >> "$FAKE_ADB_LOG"
case "$1" in
  devices)
    [[ -z "${FAKE_ADB_DEVICES_FAIL:-}" ]] || exit 1
    printf 'List of devices attached\n%s\n\n' \
      "${FAKE_ADB_DEVICES-$(printf 'phone-1\tdevice')}" ;;
  -s)
    [[ "$3 $4" == "install -r" && -f "$5" ]] ||
      { echo "unexpected adb call: $*" >&2; exit 2; }
    [[ -z "${FAKE_ADB_INSTALL_FAIL:-}" ]] ||
      { echo 'Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]'; exit 1; }
    echo Success ;;
  *) echo "unexpected adb call: $*" >&2; exit 2 ;;
esac
''');
  Process.runSync('chmod', ['+x', path]);
}

/// The `adb install` calls among [calls], as their arguments.
List<String> _installs(List<({String adb, String args})> calls) => [
  for (final call in calls)
    if (call.args.contains(' install ')) call.args,
];

/// Whether this host has an adb that a restricted PATH still reaches.
bool get _systemAdb =>
    ['/usr/bin/adb', '/bin/adb'].any((path) => File(path).existsSync());

String _output(ProcessResult result) => '${result.stdout}${result.stderr}';

/// Copies [product]'s real build script to [root]/scripts/build.sh and
/// the suite's shared body and Android helpers it sources to the sibling
/// ../scripts, the layout of the checkout.
File _copyProductBuild(String product, String root) {
  final repository = _repositoryRoot().path;
  final script = File(p.join(root, 'scripts', 'build.sh'))
    ..parent.createSync(recursive: true);
  File(
    p.join(repository, product, 'scripts', 'build.sh'),
  ).copySync(script.path);
  for (final shared in ['product-build-common.sh', 'android-common.sh']) {
    final copy = File(p.join(p.dirname(root), 'scripts', shared))
      ..parent.createSync(recursive: true);
    File(p.join(repository, 'scripts', shared)).copySync(copy.path);
  }
  return script;
}

/// A fake host on PATH: `uname -s` reports [system], and `open` and
/// `xdg-open` record their arguments instead of opening a file manager.
({Map<String, String> environment, List<String> Function() opened}) _fakeHost(
  Directory root,
  String system,
) {
  final bin = Directory(p.join(root.path, 'fake-bin'))..createSync();
  final log = File(p.join(root.path, 'open.log'));
  void writeTool(String name, String body) {
    final tool = File(p.join(bin.path, name))..writeAsStringSync(body);
    Process.runSync('chmod', ['+x', tool.path]);
  }

  writeTool('uname', '''#!/usr/bin/env bash
if [[ "\${1:-}" == -s ]]; then echo $system; else echo fake; fi
''');
  for (final opener in ['open', 'xdg-open']) {
    writeTool(opener, '''#!/usr/bin/env bash
printf '%s\\n' "\$*" >> "${log.path}"
''');
  }

  return (
    environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}'},
    opened: () => log.existsSync()
        ? log.readAsLinesSync().where((line) => line.isNotEmpty).toList()
        : <String>[],
  );
}

/// Fake product scripts: planchette and seance build (each emits a dist
/// marker and records its args in mode.marker), seance fails on demand via
/// FAKE_BUILD_FAIL, and poltergeist and klabautermann have no script at
/// all.
void _writeProducts(Directory root) {
  void writeScript(String product, String body) {
    final script = File(p.join(root.path, product, 'scripts', 'build.sh'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(body);
    Process.runSync('chmod', ['+x', script.path]);
  }

  writeScript('planchette', '''#!/usr/bin/env bash
set -euo pipefail
dist="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")/.." && pwd)/dist"
printf '%s' "\$*" > "\$(dirname "\${BASH_SOURCE[0]}")/../mode.marker"
mkdir -p "\$dist"
touch "\$dist/planchette-artifact"
''');
  writeScript('seance', '''#!/usr/bin/env bash
set -euo pipefail
[[ "\${FAKE_BUILD_FAIL:-}" == seance ]] && exit 1
printf '%s' "\${HAUNTWARE_BUILD_ORCHESTRATED:-}" > "\$(dirname "\${BASH_SOURCE[0]}")/../orchestrated.marker"
dist="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")/.." && pwd)/dist"
printf '%s' "\$*" > "\$(dirname "\${BASH_SOURCE[0]}")/../mode.marker"
mkdir -p "\$dist"
touch "\$dist/seance-artifact"
''');
}

Directory _repositoryRoot() {
  var candidate = Directory.current.absolute;
  while (true) {
    if (File(p.join(candidate.path, 'scripts', 'build.sh')).existsSync() &&
        File(p.join(candidate.path, 'pubspec.yaml')).existsSync()) {
      return candidate;
    }

    final parent = candidate.parent;
    if (p.equals(parent.path, candidate.path)) {
      throw StateError('repository root not found from ${Directory.current}');
    }
    candidate = parent;
  }
}
