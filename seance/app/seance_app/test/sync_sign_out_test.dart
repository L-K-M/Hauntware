import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seance_app/services/app_services.dart';
import 'package:seance_app/services/secure_master_key.dart';
import 'package:seance_core/seance_core.dart';

import 'support/atomic_write_blocker.dart';

const _pathChannel = MethodChannel('plugins.flutter.io/path_provider');
const _tokenKey = 'seance.apikey.sync.token';

/// A keystore in memory that can refuse to delete the sync session.
class _Keystore extends FlutterSecureStorage {
  final Map<String, String> _map = {};
  bool refuseTokenDelete = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _map[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _map.remove(key);
      return;
    }
    _map[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (refuseTokenDelete && key == _tokenKey) {
      throw PlatformException(code: 'KeyringLocked');
    }
    _map.remove(key);
  }
}

/// Signing a device out of sync (AppServices.signOutSync): the account,
/// its session and its sync state go; everything on the device stays; and
/// a step that fails leaves the device signed in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Keystore keystore;
  late AppServices services;
  const secret = Secret(
    id: 'local',
    kind: SecretKind.password,
    value: 'local-password',
  );

  Future<AppServices> boot() async {
    final booted = await AppServices.initialize(
      masterKeyManager: MasterKeyManager(keystore),
    );
    addTearDown(() => booted.probe.dispose());
    return booted;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('seance-sign-out-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathChannel, (call) async => directory.path);
    keystore = _Keystore();
    services = await boot();
    services.settings
      ..syncBaseUrl = 'https://sync.test'
      ..syncUsername = 'user';
    await services.saveSettings();
    await services.masterKeys.putApiKey('sync.token', 'session-token');
    await services.vault.putSecret(secret);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathChannel, null);
    await directory.delete(recursive: true);
  });

  test('forgets the account and its session, for good, and keeps the vault '
      'and its key', () async {
    final key = List<int>.of(services.vaultKey!);

    await services.signOutSync();

    expect(services.isSyncConfigured, isFalse);
    expect(services.settings.syncBaseUrl, isNull);
    expect(services.settings.syncUsername, isNull);
    expect(await services.masterKeys.getApiKey('sync.token'), isNull);
    expect(services.vaultKey, key);
    expect((await services.vault.getSecret('local'))?.value, 'local-password');
    await expectLater(
      services.runSync(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Sync is not set up',
        ),
      ),
    );

    // Signed out across a restart too.
    final restarted = await boot();
    expect(restarted.isSyncConfigured, isFalse);
    expect(restarted.vaultKey, key);
    expect(await restarted.masterKeys.getApiKey('sync.token'), isNull);
  });

  test(
    'a keystore that keeps the session leaves the device signed in',
    () async {
      keystore.refuseTokenDelete = true;

      await expectLater(
        services.signOutSync(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('This device is still signed in'),
          ),
        ),
      );

      expect(services.isSyncConfigured, isTrue);
      expect(
        await services.masterKeys.getApiKey('sync.token'),
        'session-token',
      );
      expect((await boot()).isSyncConfigured, isTrue);
    },
  );

  test('a settings write that fails puts the session back', () async {
    final blocked = await AtomicWriteBlocker(
      services.settingsStore.file,
    ).create();
    addTearDown(blocked.delete);

    await expectLater(services.signOutSync(), throwsA(anything));

    expect(services.settings.syncBaseUrl, 'https://sync.test');
    expect(services.settings.syncUsername, 'user');
    expect(services.isSyncConfigured, isTrue);
    expect(await services.masterKeys.getApiKey('sync.token'), 'session-token');
  });

  test('a device with no records waiting has nothing unsent', () async {
    expect(await services.hasUnsentSyncRecords(), isFalse);
  });
}
