import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show
        LicenseEntryWithLineBreaks,
        LicenseRegistry,
        debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_fonts/ghost_fonts.dart' show BundledMonoFont;
import 'package:ghost_keystore/app_lock.dart';
import 'package:planchette_editor/planchette_editor.dart' show EditorLigatures;
import 'package:seance_app/services/app_settings.dart';
import 'package:seance_app/services/external_file_opener.dart';
import 'package:seance_app/services/secrets_recovery.dart';
import 'package:seance_app/services/settings_backend.dart';
import 'package:seance_app/services/system_fonts.dart';
import 'package:seance_app/theme.dart';
import 'package:seance_app/theme/app_appearance.dart';
import 'package:seance_app/theme/theme_palette.dart';
import 'package:seance_app/theme/theme_presets.dart';
import 'package:seance_app/ui/settings_screen.dart';
import 'package:seance_app/ui/terminal_appearance.dart';
import 'package:seance_core/catalog.dart' show HostKeyConflict;
import 'package:seance_core/seance_core.dart';

/// Records what the screen asks for and answers with what the test says.
class _FakeBackend extends ChangeNotifier implements SettingsBackend {
  @override
  AppSettings settings = AppSettings();

  @override
  int llmConfigVersion = 3;

  @override
  SyncStatus syncStatus = const SyncStatus();

  @override
  String? appVersion;

  @override
  AppLockAvailability appLockAvailability = AppLockAvailability.unavailable;

  @override
  Future<void> setAppLock(AppLockMode mode) async {
    await _write('setAppLock(${mode.name})');
    settings.appLock = mode;
    notifyListeners();
  }

  final List<String> calls = [];
  AssistantDraft? lastDraft;
  AssistantSaveResult Function(AssistantDraft draft)? onSave;
  Object? failWrites;

  Future<void> _write(String call) async {
    calls.add(call);
    if (failWrites != null) throw failWrites!;
  }

  /// The platform's answer for the local-shell section, pinned per test.
  @override
  LocalShellInfo localShell = const LocalShellInfo(
    supported: true,
    sandboxed: false,
    shellName: 'zsh',
    unavailableReason: '',
  );

  @override
  Future<void> setCheckForUpdates(bool enabled) =>
      _write('setCheckForUpdates($enabled)');

  @override
  Future<void> setLocalShellEnabled(bool enabled) =>
      _write('setLocalShellEnabled($enabled)');

  @override
  Future<void> setKeepSessionsAlive(bool enabled) =>
      _write('setKeepSessionsAlive($enabled)');

  @override
  Future<void> setCommandSuggestions(bool enabled) =>
      _write('setCommandSuggestions($enabled)');

  @override
  Future<void> setTerminalAppearance({
    required double fontSize,
    required String fontFamily,
    required TerminalPalette palette,
    required TerminalLigatures ligatures,
  }) => _write(
    'setTerminalAppearance($fontSize, $fontFamily, $palette, $ligatures)',
  );

  @override
  Future<void> setEditorFontSize(int size) =>
      _write('setEditorFontSize($size)');

  @override
  Future<void> setEditorFont({
    required String fontFamily,
    required EditorLigatures ligatures,
  }) => _write('setEditorFont($fontFamily, $ligatures)');

  /// Every theme written, in order.
  final List<(ThemePalette, ThemeModePreference)> appearances = [];

  /// When set, theme writes wait for it: a write still in flight.
  Completer<void>? holdAppearance;

  @override
  Future<void> setAppearance(
    ThemePalette palette,
    ThemeModePreference mode,
  ) async {
    appearances.add((palette, mode));
    await holdAppearance?.future;
    return _write('setAppearance');
  }

  /// The last registry a write carried.
  EditorRegistry? savedRegistry;

  /// Holds the next editor registry write open until completed.
  Completer<void>? holdEditorRegistry;

  @override
  Future<void> setEditorRegistry(EditorRegistry registry) async {
    final hold = holdEditorRegistry;
    holdEditorRegistry = null;
    await hold?.future;
    await _write('setEditorRegistry');
    savedRegistry = registry;
  }

  @override
  Future<ExternalEditorDefinition?> pickEditor() async => null;

  @override
  Future<List<String>> fetchModels(ModelQuery query) async => const [];

  @override
  Future<AssistantSaveResult> saveAssistant(AssistantDraft draft) async {
    lastDraft = draft;
    return onSave!(draft);
  }

  @override
  Future<SyncPrefsResult> setSyncPrefs({
    required bool autoSync,
    required bool syncSecrets,
    required bool syncAssistant,
  }) async => SyncPrefsResult(
    autoSync: autoSync,
    syncSecrets: syncSecrets,
    syncAssistant: syncAssistant,
    current: AssistantFields.of(settings),
    version: llmConfigVersion,
  );

  @override
  Future<void> enrollSync(SyncEnrollment enrollment) async {}

  @override
  Future<SyncCounts> syncNow() async => const SyncCounts(pulled: 0, pushed: 0);

  bool unsentChanges = false;
  int signOuts = 0;
  Object? failSignOut;

  @override
  Future<bool> syncHasUnsentChanges() async => unsentChanges;

  @override
  Future<void> signOutSync() async {
    signOuts++;
    if (failSignOut != null) throw failSignOut!;
    syncStatus = const SyncStatus();
    notifyListeners();
  }

  final pinResolutions = <(String locator, bool keepLocal)>[];
  PulledPinResolution pinResolution = PulledPinResolution.resolved;

  @override
  Future<PulledPinResolution> resolvePinConflict(
    HostKeyConflict conflict, {
    required bool keepLocal,
  }) async {
    pinResolutions.add((conflict.locator, keepLocal));
    return pinResolution;
  }

  InboxAppsView inbox = const InboxAppsView(
    syncConfigured: true,
    apps: [],
    servers: [InboxServerChoice(id: 's1', label: 'prod-db-1')],
  );
  final List<InboxAppDraft> addedApps = [];
  final List<String> removedApps = [];

  /// A real pairing string, so the dialog can derive the docs URL from it.
  final String pairing = InboxPairing(
    url: 'https://sync.example.com',
    appId: newInboxAppId(),
    token: newInboxToken(),
    key: newInboxKey(),
  ).encode();

  /// Makes the next inbox load fail once, as an unreachable backend would.
  Object? failInboxLoadOnce;

  @override
  Future<InboxAppsView> inboxApps() async {
    final failure = failInboxLoadOnce;
    failInboxLoadOnce = null;
    if (failure != null) throw failure;
    return inbox;
  }

  @override
  Future<String> addInboxApp(InboxAppDraft draft) async {
    await _write('addInboxApp');
    addedApps.add(draft);
    inbox = InboxAppsView(
      syncConfigured: true,
      apps: [
        ...inbox.apps,
        InboxAppSummary(
          id: 'a${addedApps.length}',
          name: draft.name,
          allowedServerIds: draft.allowedServerIds,
          refused: 0,
        ),
      ],
      servers: inbox.servers,
    );
    return pairing;
  }

  final List<(String, InboxAppDraft)> updatedApps = [];

  @override
  Future<void> updateInboxApp(String appId, InboxAppDraft draft) async {
    await _write('updateInboxApp');
    updatedApps.add((appId, draft));
    inbox = InboxAppsView(
      syncConfigured: inbox.syncConfigured,
      apps: [
        for (final a in inbox.apps)
          a.id == appId
              ? InboxAppSummary(
                  id: a.id,
                  name: draft.name,
                  allowedServerIds: draft.allowedServerIds,
                  refused: a.refused,
                )
              : a,
      ],
      servers: inbox.servers,
    );
  }

  @override
  Future<void> removeInboxApp(String appId) async {
    await _write('removeInboxApp');
    removedApps.add(appId);
    inbox = InboxAppsView(
      syncConfigured: true,
      apps: [
        for (final a in inbox.apps)
          if (a.id != appId) a,
      ],
      servers: inbox.servers,
    );
  }

  bool recoveryOn = false;
  String recoveryCode = 'AAAA-BBBB-CCCC';
  String? exportedTo = '/home/me/seance-secrets.json';
  SecretsRestoreSummary? restoreResult = const SecretsRestoreSummary(
    added: 2,
    replaced: 0,
    kept: 1,
    unreadable: 0,
  );
  String? lastRestoreCode;
  RestoreConflictPolicy? lastRestorePolicy;

  @override
  Future<bool> recoveryConfigured() async => recoveryOn;

  String? savedCode;

  @override
  Future<String> newRecoveryCode() async {
    await _write('newRecoveryCode');
    return recoveryCode;
  }

  @override
  Future<void> saveRecoveryCode(String code) async {
    await _write('saveRecoveryCode');
    savedCode = code;
    recoveryOn = true;
  }

  @override
  Future<String?> exportSecrets() async {
    await _write('exportSecrets');
    return exportedTo;
  }

  @override
  Future<SecretsRestoreSummary?> restoreSecrets({
    required String code,
    required RestoreConflictPolicy policy,
  }) async {
    await _write('restoreSecrets');
    lastRestoreCode = code;
    lastRestorePolicy = policy;
    return restoreResult;
  }
}

AssistantFields _fields(String model) => AssistantFields(
  kind: LlmProviderKind.anthropic,
  baseUrl: 'https://api.anthropic.com',
  model: model,
  searxngUrl: '',
  zaiEnabled: false,
  redactionEnabled: true,
);

void main() {
  late _FakeBackend backend;

  setUp(() => backend = _FakeBackend());

  Future<void> pumpScreen(
    WidgetTester tester, {
    SettingsTab tab = SettingsTab.general,
    SettingsPresentation presentation = SettingsPresentation.route,
    Stream<SettingsTab>? tabRequests,
  }) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          backend: backend,
          initialTab: tab,
          presentation: presentation,
          tabRequests: tabRequests,
          systemFonts: const NoSystemFonts(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );

  for (final presentation in SettingsPresentation.values) {
    testWidgets(
      'app lock ${presentation.name} authenticates through the backend',
      (tester) async {
        backend.appLockAvailability = AppLockAvailability.available;
        await pumpScreen(tester, presentation: presentation);
        final row = find.widgetWithText(
          SwitchListTile,
          'Require device authentication',
        );
        expect(tester.widget<SwitchListTile>(row).value, isFalse);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(backend.calls, ['setAppLock(on)']);
        expect(tester.widget<SwitchListTile>(row).value, isTrue);

        backend.failWrites = const AppLockException('Auth cancelled');
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(row).value, isTrue);
        expect(find.text('Auth cancelled'), findsOneWidget);
        backend.failWrites = null;
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(row).value, isFalse);
      },
    );
  }

  testWidgets('app lock is hidden when device authentication is unavailable', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('Require device authentication'), findsNothing);
  });

  testWidgets('the window shows the tabs without the route\'s title bar', (
    tester,
  ) async {
    await pumpScreen(tester, presentation: SettingsPresentation.window);

    expect(find.text('Settings'), findsNothing);
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Assistant'), findsOneWidget);
  });

  testWidgets('Files adds a per-extension default through the backend, '
      'and shows nothing a failed write did not store', (tester) async {
    await pumpScreen(tester, tab: SettingsTab.files);
    expect(
      find.text('Every extension opens in the default editor.'),
      findsOneWidget,
    );

    Future<void> addBinding(String extension) async {
      await tester.ensureVisible(
        find.byKey(const ValueKey('editors.binding.add')),
      );
      await tester.tap(find.byKey(const ValueKey('editors.binding.add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('editors.binding.extension')),
        extension,
      );
      await tester.tap(find.byKey(const ValueKey('editors.binding.save')));
      await tester.pumpAndSettle();
    }

    await addBinding('log');
    expect(backend.calls, ['setEditorRegistry']);
    expect(backend.savedRegistry!.extensionDefaults, {
      'log': EditorRegistry.builtInId,
    });
    expect(find.byKey(const ValueKey('editors.binding.log')), findsOneWidget);

    backend.failWrites = StateError('disk full');
    await addBinding('md');
    expect(find.byKey(const ValueKey('editors.binding.md')), findsNothing);
    expect(find.textContaining('disk full'), findsOneWidget);
  });

  testWidgets('an editor change made while an earlier write is in flight '
      'keeps both changes', (tester) async {
    await pumpScreen(tester, tab: SettingsTab.files);

    Future<void> addBinding(String extension) async {
      await tester.ensureVisible(
        find.byKey(const ValueKey('editors.binding.add')),
      );
      await tester.tap(find.byKey(const ValueKey('editors.binding.add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('editors.binding.extension')),
        extension,
      );
      await tester.tap(find.byKey(const ValueKey('editors.binding.save')));
      await tester.pumpAndSettle();
    }

    final hold = backend.holdEditorRegistry = Completer<void>();
    await addBinding('log');
    await addBinding('md');
    hold.complete();
    await tester.pumpAndSettle();

    expect(backend.savedRegistry!.extensionDefaults, {
      'log': EditorRegistry.builtInId,
      'md': EditorRegistry.builtInId,
    });
    expect(find.byKey(const ValueKey('editors.binding.log')), findsOneWidget);
    expect(find.byKey(const ValueKey('editors.binding.md')), findsOneWidget);
  });

  testWidgets('the route keeps its title', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('a switch writes through the backend', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();

    expect(backend.calls, ['setCheckForUpdates(false)']);
  });

  testWidgets('General opens the open-source licenses', (tester) async {
    // A known entry instead of the bundle's NOTICES, which tests lack.
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(
      () => Stream.value(
        const LicenseEntryWithLineBreaks(['bundled_component'], 'Its text.'),
      ),
    );
    addTearDown(LicenseRegistry.reset);
    await pumpScreen(tester);

    // The list builds its rows lazily: scroll to the last one.
    final licenses = find.byKey(const ValueKey('settings.licenses'));
    await tester.scrollUntilVisible(
      licenses,
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('general-settings')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(licenses);
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('bundled_component'), findsWidgets);
  });

  testWidgets('General shows the running version', (tester) async {
    backend.appVersion = '1.2.3';
    await pumpScreen(tester);

    // The list builds its rows lazily: scroll to the About section.
    final licenses = find.byKey(const ValueKey('settings.licenses'));
    await tester.scrollUntilVisible(
      licenses,
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('general-settings')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Version 1.2.3'), findsOneWidget);
  });

  testWidgets('the editor text size writes through when the slider settles', (
    tester,
  ) async {
    await pumpScreen(tester);
    final slider = find.byKey(const ValueKey('editor.textSize'));
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    expect(find.text('14 pt'), findsOneWidget);

    final widget = tester.widget<Slider>(slider);
    widget.onChanged!(20);
    await tester.pump();
    expect(find.text('20 pt'), findsOneWidget);
    expect(backend.calls, isEmpty);
    widget.onChangeEnd!(20);
    await tester.pumpAndSettle();

    expect(backend.calls, ['setEditorFontSize(20)']);
  });

  testWidgets('the editor ligature switch writes the editor font', (
    tester,
  ) async {
    await pumpScreen(tester);
    final ligatures = find.byKey(const ValueKey('editor.ligatures'));
    await tester.ensureVisible(ligatures);
    await tester.pumpAndSettle();
    await tester.tap(ligatures);
    await tester.pumpAndSettle();

    expect(backend.calls, ['setEditorFont(, ${EditorLigatures.off})']);
  });

  testWidgets('the editor font field writes a submitted family', (
    tester,
  ) async {
    await pumpScreen(tester);
    final field = find.byKey(const ValueKey('editor.font'));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, ' Fira Code ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(backend.calls, ['setEditorFont(Fira Code, ${EditorLigatures.on})']);
  });

  testWidgets('a failed write says so instead of failing silently', (
    tester,
  ) async {
    backend.failWrites = const SettingsBackendException('disk full');
    await pumpScreen(tester);

    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();

    expect(find.text('Update check not saved — disk full'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed keep-alive write says so and turns the switch back', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      backend.failWrites = const SettingsBackendException('disk full');
      await pumpScreen(tester);
      final toggle = find.widgetWithText(
        SwitchListTile,
        'Keep sessions alive in the background',
      );
      final before = tester.widget<SwitchListTile>(toggle).value;

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(
        find.text('Keep sessions alive not saved — disk full'),
        findsOneWidget,
      );
      expect(tester.widget<SwitchListTile>(toggle).value, before);
      await tester.pump(const Duration(seconds: 5));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the API keys keep the keyboard from learning them', (
    tester,
  ) async {
    await pumpScreen(tester, tab: SettingsTab.assistant);

    void expectNoLearning(String label) {
      final secret = tester.widget<TextField>(field(label));
      expect(secret.autocorrect, isFalse, reason: label);
      expect(secret.enableSuggestions, isFalse, reason: label);
      expect(secret.enableIMEPersonalizedLearning, isFalse, reason: label);
    }

    expectNoLearning('API key (OS keystore; synced if assistant sync is on)');

    // The Z.AI key shows only once its search is on.
    final zai = find.widgetWithText(SwitchListTile, 'Z.AI Web Search Prime');
    await tester.ensureVisible(zai);
    await tester.pumpAndSettle();
    await tester.tap(zai);
    await tester.pumpAndSettle();
    expectNoLearning(
      'Z.AI API key (OS keystore; synced if assistant sync is on)',
    );
  });

  testWidgets('Save sends the form and clears a key once it is stored', (
    tester,
  ) async {
    backend.onSave = (draft) => AssistantSaveResult(
      status: AssistantSaveStatus.saved,
      current: draft.fields,
      version: draft.versionSeen + 1,
      keysStored: true,
    );
    await pumpScreen(tester, tab: SettingsTab.assistant);

    await tester.enterText(
      field('API key (OS keystore; synced if assistant sync is on)'),
      'sk-typed',
    );
    await tester.tap(find.text('Save assistant settings'));
    await tester.pumpAndSettle();

    expect(backend.lastDraft?.llmApiKey, 'sk-typed');
    expect(backend.lastDraft?.versionSeen, 3);
    expect(find.text('sk-typed'), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a refused save reloads the fields and keeps the typed key', (
    tester,
  ) async {
    backend.settings.llmModel = 'old-model';
    backend.onSave = (draft) => AssistantSaveResult(
      status: AssistantSaveStatus.adoptedBeforeSave,
      current: _fields('adopted-model'),
      version: 9,
    );
    await pumpScreen(tester, tab: SettingsTab.assistant);

    await tester.enterText(
      field('API key (OS keystore; synced if assistant sync is on)'),
      'sk-typed',
    );
    await tester.tap(find.text('Save assistant settings'));
    await tester.pumpAndSettle();

    expect(find.text('adopted-model'), findsOneWidget);
    expect(find.text('sk-typed'), findsOneWidget);
    expect(find.textContaining('changed on another device'), findsOneWidget);

    // The next save is made against the version the fields now show.
    backend.onSave = (draft) => AssistantSaveResult(
      status: AssistantSaveStatus.saved,
      current: draft.fields,
      version: 10,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('Save assistant settings'));
    await tester.pumpAndSettle();
    expect(backend.lastDraft?.versionSeen, 9);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a keystore failure names the key that failed', (tester) async {
    backend.onSave = (draft) => AssistantSaveResult(
      status: AssistantSaveStatus.keystoreFailed,
      current: draft.fields,
      version: draft.versionSeen,
      failedKey: AssistantKey.zai,
      error: 'keyring locked',
    );
    await pumpScreen(tester, tab: SettingsTab.assistant);

    await tester.tap(find.text('Save assistant settings'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Settings not saved — could not store the Z.AI key: keyring locked',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a tab request switches the open screen', (tester) async {
    final requests = StreamController<SettingsTab>();
    addTearDown(requests.close);
    await pumpScreen(tester, tabRequests: requests.stream);
    expect(find.text('Check for updates'), findsOneWidget);

    requests.add(SettingsTab.sync);
    await tester.pumpAndSettle();

    expect(find.text('Sync automatically'), findsOneWidget);
  });

  testWidgets('a tab swaps its page in place instead of sliding to it', (
    tester,
  ) async {
    await pumpScreen(tester);
    final general = tester.getRect(
      find.byKey(const PageStorageKey('general-settings')),
    );

    await tester.tap(find.widgetWithText(Tab, 'Sync'));
    await tester.pump();

    // The first frame after the tap: all of the new page, where the old one
    // was, and none of the old.
    expect(find.text('Check for updates'), findsNothing);
    expect(
      tester.getRect(find.byKey(const PageStorageKey('sync-settings'))),
      general,
    );
  });

  testWidgets('a sideways swipe does not change the tab', (tester) async {
    await pumpScreen(tester);

    await tester.fling(
      find.text('Check for updates'),
      const Offset(-600, 0),
      2000,
    );
    await tester.pumpAndSettle();

    expect(find.text('Check for updates'), findsOneWidget);
  });

  testWidgets('the sync status line follows the backend', (tester) async {
    await pumpScreen(tester, tab: SettingsTab.sync);
    expect(find.textContaining('Last sync failed'), findsNothing);

    backend
      ..syncStatus = const SyncStatus(lastSyncError: 'server down')
      ..notifyListeners();
    await tester.pumpAndSettle();

    expect(find.text('Last sync failed: server down'), findsOneWidget);
  });

  group('a pulled host key that disagrees (Séance #56)', () {
    const conflict = HostKeyConflict(
      locator: 'alpha.example.com:22',
      local: HostKey(
        host: 'alpha.example.com',
        type: 'ssh-ed25519',
        fingerprintSha256: 'SHA256:local',
        pinnedAt: 10,
      ),
      pulled: HostKey(
        host: 'alpha.example.com',
        type: 'ssh-ed25519',
        fingerprintSha256: 'SHA256:pulled',
        pinnedAt: 20,
      ),
    );

    Future<void> pumpConflict(WidgetTester tester) async {
      await pumpScreen(tester, tab: SettingsTab.sync);
      tester.view.physicalSize = const Size(1000, 4200);
      backend
        ..syncStatus = const SyncStatus(pinConflicts: [conflict])
        ..notifyListeners();
      await tester.pumpAndSettle();
    }

    testWidgets('shows both fingerprints and keeps the local key', (
      tester,
    ) async {
      await pumpConflict(tester);
      expect(find.textContaining('alpha.example.com:22'), findsOneWidget);
      expect(find.text('SHA256:local'), findsOneWidget);
      expect(find.text('SHA256:pulled'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('sync.pin.keep.alpha.example.com:22')),
      );
      await tester.pumpAndSettle();
      expect(backend.pinResolutions, [('alpha.example.com:22', true)]);
      expect(
        find.text("Kept this device's key for alpha.example.com:22."),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('trusting the new key that changed meanwhile says so', (
      tester,
    ) async {
      backend.pinResolution = PulledPinResolution.stale;
      await pumpConflict(tester);
      await tester.tap(
        find.byKey(const ValueKey('sync.pin.accept.alpha.example.com:22')),
      );
      await tester.pumpAndSettle();
      expect(backend.pinResolutions, [('alpha.example.com:22', false)]);
      expect(find.textContaining('so nothing was changed'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    test('crosses the settings window as JSON', () {
      final status = SyncStatus.fromJson(
        jsonDecode(
              jsonEncode(const SyncStatus(pinConflicts: [conflict]).toJson()),
            )
            as Map<String, dynamic>,
      );
      final back = status.pinConflicts.single;
      expect(back.locator, conflict.locator);
      expect(back.local.fingerprintSha256, 'SHA256:local');
      expect(back.pulled.fingerprintSha256, 'SHA256:pulled');
    });
  });

  group('Appearance', () {
    /// Tall enough that the whole tab is built at once.
    Future<void> pumpAppearance(WidgetTester tester) async {
      await pumpScreen(tester, tab: SettingsTab.appearance);
      tester.view.physicalSize = const Size(1000, 4200);
      await tester.pumpAndSettle();
    }

    ThemePalette lastPalette() => backend.appearances.last.$1;

    Finder automatic(String label) => find.byWidgetPredicate(
      (w) => w is Checkbox && w.semanticLabel == '$label: Automatic',
    );

    /// What the clipboard holds, as the platform channel answers for it.
    String? clipboard;
    setUp(() {
      clipboard = null;
      // Start from Séance, the all-Automatic preset, rather than the
      // Terminal a new device starts in: most of these are about
      // Automatic colours and the mode they follow.
      backend.settings.themePalette = ThemePresets.seance;
    });

    void mockClipboard(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String?;
            case 'Clipboard.getData':
              return clipboard == null ? null : {'text': clipboard};
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    testWidgets('sits second, after General', (tester) async {
      await pumpScreen(tester);
      final tabs = tester.widget<TabBar>(find.byType(TabBar)).tabs;
      expect(tabs.map((tab) => (tab as Tab).text), [
        'General',
        'Appearance',
        'Assistant',
        'Files',
        'Sync',
        'Inbox',
      ]);
      expect(SettingsTab.values.map((tab) => tab.name), [
        'general',
        'appearance',
        'assistant',
        'files',
        'sync',
        'inbox',
      ]);
    });

    testWidgets('picking a preset writes that preset', (tester) async {
      await pumpAppearance(tester);
      expect(find.text('Using Séance.'), findsOneWidget);

      await tester.tap(find.byTooltip('Use the Midnight theme'));
      await tester.pumpAndSettle();

      expect(backend.appearances, [
        (ThemePresets.midnight, ThemeModePreference.system),
      ]);
      expect(find.text('Using Midnight.'), findsOneWidget);
      // A surface of its own decides the brightness, so the mode is moot.
      final mode = tester.widget<SegmentedButton<ThemeModePreference>>(
        find.byType(SegmentedButton<ThemeModePreference>),
      );
      expect(mode.onSelectionChanged, isNull);
      expect(find.textContaining('always dark'), findsOneWidget);
    });

    testWidgets('the selected preset says so to a screen reader', (
      tester,
    ) async {
      backend.settings.themePalette = ThemePresets.paper;
      // Released in `finally`, not by a tear-down: the tester checks for a
      // live handle before tear-downs run.
      final handle = tester.ensureSemantics();
      try {
        await pumpAppearance(tester);

        expect(
          tester.getSemantics(find.byTooltip('Use the Paper theme')),
          matchesSemantics(
            label: 'Paper',
            tooltip: 'Use the Paper theme',
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            isFocusable: true,
            hasTapAction: true,
            hasFocusAction: true,
          ),
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('the mode writes through while the surface is Automatic', (
      tester,
    ) async {
      await pumpAppearance(tester);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      expect(backend.appearances.last.$2, ThemeModePreference.dark);
      expect(lastPalette(), ThemePresets.seance);
    });

    testWidgets('Automatic hands a colour back, and back again restores it', (
      tester,
    ) async {
      backend.settings.themePalette = ThemePresets.paper;
      await pumpAppearance(tester);

      await tester.tap(automatic('Sidebar'));
      await tester.pumpAndSettle();
      expect(lastPalette().sidebar, isNull);
      expect(lastPalette().name, ThemePalette.customName);
      expect(find.text('Using your own colours.'), findsOneWidget);

      await tester.tap(automatic('Sidebar'));
      await tester.pumpAndSettle();
      expect(lastPalette().sidebar, ThemePresets.paper.sidebar);
      // Back to exactly the preset, it is the preset again.
      expect(lastPalette(), ThemePresets.paper);
    });

    testWidgets('leaving Automatic starts from the colour drawn now', (
      tester,
    ) async {
      await pumpAppearance(tester);

      await tester.tap(automatic('Text'));
      await tester.pumpAndSettle();

      // The test's platform is light, so Automatic text is the light
      // table's, not black and not the dark table's.
      expect(
        lastPalette().text,
        SeanceTheme.resolvedSlots(
          ThemePresets.seance,
          Brightness.light,
        )[ThemeSlot.text],
      );
    });

    testWidgets('a swatch opens the picker and writes what it returns', (
      tester,
    ) async {
      await pumpAppearance(tester);

      await tester.tap(find.byTooltip('Choose the Accent colour'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AlertDialog, 'Accent'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '1e90ff',
      );
      await tester.tap(find.text('Use colour'));
      await tester.pumpAndSettle();

      expect(lastPalette().accent, const Color(0xFF1E90FF));
      expect(lastPalette().name, ThemePalette.customName);
    });

    testWidgets('the lines colour may be translucent', (tester) async {
      await pumpAppearance(tester);

      await tester.tap(find.byTooltip('Choose a Lines colour (now Automatic)'));
      await tester.pumpAndSettle();
      // Hue, saturation, brightness and opacity.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Slider),
        ),
        findsNWidgets(4),
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '11223380',
      );
      await tester.tap(find.text('Use colour'));
      await tester.pumpAndSettle();

      expect(lastPalette().hairline, const Color(0x80112233));
    });

    testWidgets('the terminal switch starts from the built-in colours', (
      tester,
    ) async {
      await pumpAppearance(tester);
      expect(find.text('Normal'), findsNothing);

      await tester.tap(find.text("Use the theme's terminal colours"));
      await tester.pumpAndSettle();

      expect(
        lastPalette().terminal,
        SeanceTerminalThemes.toColors(SeanceTerminalThemes.light),
      );
      expect(find.text('Normal'), findsOneWidget);
      expect(find.byTooltip('Choose the Bright cyan colour'), findsOneWidget);

      await tester.tap(find.text("Use the theme's terminal colours"));
      await tester.pumpAndSettle();
      expect(lastPalette().terminal, isNull);
    });

    final preview = find.byWidgetPredicate(
      (w) => w is Text && w.semanticsLabel == 'Terminal preview',
    );

    /// The preview's text style: what the terminal draws with.
    TextStyle previewStyle(WidgetTester tester) =>
        tester.widget<Text>(preview).textSpan!.style!;

    Color previewBackground(WidgetTester tester) {
      final box = tester.widget<Container>(
        find.ancestor(of: preview, matching: find.byType(Container)).first,
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    testWidgets('holds the terminal text, which General no longer does', (
      tester,
    ) async {
      final hint = find.text(
        'e.g. Fira Code — blank uses ${kDefaultTerminalFont.displayName}',
      );
      await pumpScreen(tester);
      tester.view.physicalSize = const Size(1000, 4200);
      await tester.pumpAndSettle();
      expect(hint, findsNothing);

      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      expect(hint, findsOneWidget);
    });

    testWidgets('the preview draws in the terminal font, not the code font', (
      tester,
    ) async {
      backend.settings.terminalFontSize = 15;
      await pumpAppearance(tester);
      expect(previewStyle(tester).fontFamily, kDefaultTerminalFont.family);
      expect(previewStyle(tester).fontSize, 15);

      await tester.enterText(
        find.byKey(const ValueKey('terminal.font')),
        ' Fira Code ',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(previewStyle(tester).fontFamily, BundledMonoFont.firaCode.family);
      expect(backend.calls, [
        'setTerminalAppearance(15.0, Fira Code, '
            '${TerminalPalette.followApp}, ${TerminalLigatures.on})',
      ]);
    });

    testWidgets('the ligature switch writes through and shows in the preview', (
      tester,
    ) async {
      await pumpAppearance(tester);
      expect(previewStyle(tester).fontFeatures, isNull);

      await tester.tap(find.byKey(const ValueKey('terminal.ligatures')));
      await tester.pumpAndSettle();

      expect(
        previewStyle(tester).fontFeatures,
        contains(const FontFeature.disable('calt')),
      );
      expect(backend.calls, [
        'setTerminalAppearance(${kDefaultTerminalFontSize.toDouble()}, , '
            '${TerminalPalette.followApp}, ${TerminalLigatures.off})',
      ]);
    });

    testWidgets('the picker confirms font and ligatures together', (
      tester,
    ) async {
      await pumpAppearance(tester);
      await tester.tap(find.byTooltip('Choose a font'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('font.search')),
        'Geist Mono',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('font.choice.Geist Mono')));
      await tester.pumpAndSettle();
      expect(backend.calls, isEmpty);

      final samples = tester.widgetList<Text>(preview);
      expect(
        samples.last.textSpan!.style!.fontFamily,
        BundledMonoFont.geistMono.family,
      );
      expect(
        samples.last.textSpan!.style!.fontFeatures,
        contains(const FontFeature('ss11')),
      );
      await tester.tap(find.byKey(const ValueKey('font.ligatures')));
      await tester.tap(find.byKey(const ValueKey('font.apply')));
      await tester.pumpAndSettle();

      expect(
        previewStyle(tester).fontFeatures,
        contains(const FontFeature.disable('ss11')),
      );
      expect(backend.calls, [
        'setTerminalAppearance(${kDefaultTerminalFontSize.toDouble()}, Geist Mono, '
            '${TerminalPalette.followApp}, ${TerminalLigatures.off})',
      ]);
    });

    testWidgets('the terminal size slider writes through when it settles', (
      tester,
    ) async {
      await pumpAppearance(tester);
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('terminal.textSize')),
      );

      slider.onChanged!(20);
      await tester.pump();
      expect(previewStyle(tester).fontSize, 20);
      expect(backend.calls, isEmpty);
      slider.onChangeEnd!(20);
      await tester.pumpAndSettle();

      expect(backend.calls, [
        'setTerminalAppearance(20.0, , '
            '${TerminalPalette.followApp}, ${TerminalLigatures.on})',
      ]);
    });

    testWidgets('the preview follows the terminal colour choice', (
      tester,
    ) async {
      backend.settings.themePalette = ThemePresets.seance.withTerminal(
        SeanceTerminalThemes.toColors(SeanceTerminalThemes.dark),
      );
      await pumpAppearance(tester);
      expect(previewBackground(tester), SeanceTerminalThemes.dark.background);

      await tester.tap(find.text('Follow the app theme'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Always light').last);
      await tester.pumpAndSettle();

      expect(previewBackground(tester), SeanceTerminalThemes.light.background);
      expect(backend.calls, [
        'setTerminalAppearance(${kDefaultTerminalFontSize.toDouble()}, , '
            '${TerminalPalette.alwaysLight}, ${TerminalLigatures.on})',
      ]);
    });

    testWidgets('the corners slider writes the scale', (tester) async {
      await pumpAppearance(tester);
      final slider = find.byWidgetPredicate(
        (w) => w is Slider && w.max == ThemePalette.maxCornerScale,
      );

      await tester.drag(slider, Offset(-tester.getSize(slider).width, 0));
      await tester.pumpAndSettle();

      expect(lastPalette().cornerScale, 0);
      expect(find.text('Square'), findsWidgets);
    });

    testWidgets('reset asks first, and keeps the mode', (tester) async {
      backend.settings
        ..themePalette = ThemePresets.vapor
        ..themeMode = ThemeModePreference.dark;
      await pumpAppearance(tester);

      await tester.tap(find.text('Reset to Terminal'));
      await tester.pumpAndSettle();
      expect(find.text('Reset the theme?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.appearances, isEmpty);

      await tester.tap(find.text('Reset to Terminal'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
      await tester.pumpAndSettle();
      expect(backend.appearances, [
        (ThemePresets.initial, ThemeModePreference.dark),
      ]);
    });

    testWidgets('copy puts the theme on the clipboard as JSON', (tester) async {
      mockClipboard(tester);
      backend.settings.themePalette = ThemePresets.solarized;
      await pumpAppearance(tester);

      await tester.tap(find.text('Copy theme'));
      await tester.pumpAndSettle();

      expect(
        seanceThemeCodec.decodeStored(jsonDecode(clipboard!)),
        ThemePresets.solarized,
      );
      expect(find.text('Theme copied.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('pasting something that is not a theme changes nothing', (
      tester,
    ) async {
      mockClipboard(tester);
      clipboard = 'ssh deploy@web.example.com';
      await pumpAppearance(tester);

      await tester.tap(find.text('Paste theme'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('The clipboard does not hold a theme'),
        findsOneWidget,
      );
      expect(backend.appearances, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('pasting a theme adopts it whole', (tester) async {
      mockClipboard(tester);
      clipboard = jsonEncode(ThemePresets.terminal.toJson());
      await pumpAppearance(tester);

      await tester.tap(find.text('Paste theme'));
      await tester.pumpAndSettle();

      expect(lastPalette(), ThemePresets.terminal);
      expect(find.text('Using Terminal.'), findsOneWidget);
    });

    testWidgets('fits a phone', (tester) async {
      backend.settings.themePalette = ThemePresets.paper;
      await pumpScreen(tester, tab: SettingsTab.appearance);
      tester.view.physicalSize = const Size(360, 4200);
      await tester.pumpAndSettle();

      // Two presets to a row, and every section drawn without overflowing.
      final first = tester.getRect(find.byTooltip('Use the Séance theme'));
      final second = tester.getRect(find.byTooltip('Use the Graphite theme'));
      final third = tester.getRect(find.byTooltip('Use the Paper theme'));
      expect(second.top, first.top);
      expect(third.top, greaterThan(first.bottom));
      expect(find.byTooltip('Choose the Bright white colour'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed write says so', (tester) async {
      backend.failWrites = const SettingsBackendException('disk full');
      await pumpAppearance(tester);

      await tester.tap(find.byTooltip('Use the Graphite theme'));
      await tester.pumpAndSettle();

      expect(find.text('Appearance not saved: disk full'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a failing streak says so once, for the last write', (
      tester,
    ) async {
      backend.failWrites = const SettingsBackendException('disk full');
      backend.holdAppearance = Completer<void>();
      await pumpAppearance(tester);

      await tester.tap(find.byTooltip('Use the Graphite theme'));
      await tester.pump();
      await tester.tap(find.byTooltip('Use the Paper theme'));
      await tester.pump();
      backend.holdAppearance!.complete();
      await tester.pumpAndSettle();

      expect(backend.appearances, hasLength(2));
      expect(find.text('Appearance not saved: disk full'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('Inbox tab', () {
    // The same fake serves every test; start each from the default view.
    setUp(() {
      backend.inbox = const InboxAppsView(
        syncConfigured: true,
        apps: [],
        servers: [InboxServerChoice(id: 's1', label: 'prod-db-1')],
      );
      backend.addedApps.clear();
      backend.removedApps.clear();
      backend.updatedApps.clear();
    });

    testWidgets('an app whose servers were deleted cannot save as "any"', (
      tester,
    ) async {
      backend.inbox = const InboxAppsView(
        syncConfigured: true,
        apps: [
          InboxAppSummary(
            id: 'a1',
            name: 'bots',
            allowedServerIds: ['gone'],
            refused: 0,
          ),
        ],
        servers: [InboxServerChoice(id: 's1', label: 'prod-db-1')],
      );
      await pumpScreen(tester, tab: SettingsTab.inbox);
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();

      // Renaming alone would save an empty list, which means any server.
      await tester.enterText(
        find.byKey(const ValueKey('inbox.app.name')),
        'renamed',
      );
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('inbox.app.save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.tap(find.widgetWithText(CheckboxListTile, 'prod-db-1'));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(backend.updatedApps.single.$2.allowedServerIds, ['s1']);
    });

    testWidgets('Return in the name field saves a valid app and ignores an '
        'empty one', (tester) async {
      await pumpScreen(tester, tab: SettingsTab.inbox);

      await tester.tap(find.byKey(const ValueKey('inbox.add')));
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(backend.addedApps, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('inbox.app.name')),
        'bots',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(backend.addedApps.single.name, 'bots');
    });

    testWidgets('connecting an app shows its pairing string once', (
      tester,
    ) async {
      await pumpScreen(tester, tab: SettingsTab.inbox);
      expect(find.text('No apps connected.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('inbox.add')));
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('inbox.app.save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('inbox.app.name')),
        '  bots  ',
      );
      // Limiting the app to picked servers needs at least one pick.
      await tester.tap(find.byKey(const ValueKey('inbox.app.any')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.tap(find.text('prod-db-1'));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(backend.addedApps.single.name, 'bots');
      expect(backend.addedApps.single.allowedServerIds, ['s1']);
      final shown = tester.widget<SelectableText>(
        find.byKey(const ValueKey('inbox.pairing')),
      );
      expect(shown.data, backend.pairing);
      expect(
        find.textContaining('https://sync.example.com/llms.txt'),
        findsOneWidget,
      );
      // The hash comes from Séance, not from the server it pins.
      expect(find.textContaining(kInboxReferenceClientSha256), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('inbox.pairing.done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inbox.pairing')), findsNothing);
      expect(find.text('bots'), findsOneWidget);
      expect(find.text('prod-db-1'), findsOneWidget);
    });

    testWidgets('removing an app asks first', (tester) async {
      backend.inbox = const InboxAppsView(
        syncConfigured: true,
        apps: [
          InboxAppSummary(
            id: 'a1',
            name: 'bots',
            allowedServerIds: [],
            refused: 2,
          ),
        ],
        servers: [],
      );
      await pumpScreen(tester, tab: SettingsTab.inbox);
      expect(
        find.textContaining('2 proposals could not be opened'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.removedApps, isEmpty);

      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(backend.removedApps, ['a1']);
      expect(find.text('No apps connected.'), findsOneWidget);
    });

    testWidgets('a failed action keeps its error after the reload', (
      tester,
    ) async {
      backend.inbox = const InboxAppsView(
        syncConfigured: true,
        apps: [
          InboxAppSummary(
            id: 'a1',
            name: 'bots',
            allowedServerIds: [],
            refused: 0,
          ),
        ],
        servers: [],
      );
      await pumpScreen(tester, tab: SettingsTab.inbox);
      backend.failWrites = StateError('the server said no');
      addTearDown(() => backend.failWrites = null);

      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.textContaining('the server said no'), findsOneWidget);
    });

    testWidgets('a failed first load offers a retry', (tester) async {
      backend.failInboxLoadOnce = StateError('offline');
      addTearDown(() => backend.failInboxLoadOnce = null);
      await pumpScreen(tester, tab: SettingsTab.inbox);
      expect(find.textContaining('offline'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.byKey(const ValueKey('inbox.retry')));
      await tester.pumpAndSettle();
      expect(find.textContaining('offline'), findsNothing);
      expect(find.text('No apps connected.'), findsOneWidget);
    });

    testWidgets('without sync there is nothing to connect', (tester) async {
      backend.inbox = const InboxAppsView(
        syncConfigured: false,
        apps: [],
        servers: [],
      );
      await pumpScreen(tester, tab: SettingsTab.inbox);
      expect(find.textContaining('Set up sync first'), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox.add')), findsNothing);
    });
  });

  group('Recovery', () {
    Future<void> tap(WidgetTester tester, String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    String message(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('recovery.message')))
        .data!;

    FilledButton done(WidgetTester tester) => tester.widget<FilledButton>(
      find.byKey(const ValueKey('recovery.code.done')),
    );

    testWidgets('recovery codes keep the keyboard from learning them', (
      tester,
    ) async {
      void expectNoLearning(String key) {
        final secret = tester.widget<TextField>(find.byKey(ValueKey(key)));
        expect(secret.autocorrect, isFalse, reason: key);
        expect(secret.enableSuggestions, isFalse, reason: key);
        expect(secret.enableIMEPersonalizedLearning, isFalse, reason: key);
      }

      await pumpScreen(tester, tab: SettingsTab.sync);
      await tap(tester, 'recovery.setUp');
      expectNoLearning('recovery.code.confirm');
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      await tester.pumpAndSettle();

      await tap(tester, 'recovery.restore');
      expectNoLearning('recovery.restore.code');
    });

    testWidgets('the code shows once and is kept only after its first group', (
      tester,
    ) async {
      await pumpScreen(tester, tab: SettingsTab.sync);
      expect(
        find.text('This device has no recovery code yet.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('recovery.export')),
            )
            .onPressed,
        isNull,
        reason: 'nothing to open an export with yet',
      );

      await tap(tester, 'recovery.setUp');
      expect(backend.calls, ['newRecoveryCode']);
      expect(find.text('AAAA-BBBB-CCCC'), findsOneWidget);
      expect(done(tester).onPressed, isNull);

      // The last group is only the checksum; the first is the key itself.
      await tester.enterText(
        find.byKey(const ValueKey('recovery.code.confirm')),
        'CCCC',
      );
      await tester.pump();
      expect(done(tester).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('recovery.code.confirm')),
        ' aaaa ',
      );
      await tester.pump();
      await tap(tester, 'recovery.code.done');
      expect(backend.savedCode, 'AAAA-BBBB-CCCC');

      expect(find.text('AAAA-BBBB-CCCC'), findsNothing);
      expect(find.text('This device has a recovery code.'), findsOneWidget);
      expect(find.text('Replace recovery code…'), findsOneWidget);
    });

    testWidgets('replacing a code asks first', (tester) async {
      backend.recoveryOn = true;
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tap(tester, 'recovery.setUp');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.calls, isEmpty);

      await tap(tester, 'recovery.setUp');
      await tap(tester, 'recovery.replace.confirm');
      expect(backend.calls, ['newRecoveryCode']);
      expect(find.text('AAAA-BBBB-CCCC'), findsOneWidget);

      // Escape does not close it: only Cancel or "I saved it" do.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('AAAA-BBBB-CCCC'), findsOneWidget);

      // Cancelling the new code keeps the earlier one.
      await tap(tester, 'recovery.code.cancel');
      expect(backend.calls, ['newRecoveryCode']);
      expect(backend.savedCode, isNull);
      expect(find.text('Replace recovery code…'), findsOneWidget);
    });

    testWidgets('export says where it went; a cancel says nothing', (
      tester,
    ) async {
      backend.recoveryOn = true;
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tap(tester, 'recovery.export');
      expect(message(tester), contains('/home/me/seance-secrets.json'));

      backend.exportedTo = null;
      await tap(tester, 'recovery.export');
      expect(find.byKey(const ValueKey('recovery.message')), findsNothing);
    });

    testWidgets('restore sends the code and the choice, and reports counts', (
      tester,
    ) async {
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tap(tester, 'recovery.restore');
      final choose = find.byKey(const ValueKey('recovery.restore.choose'));
      expect(tester.widget<FilledButton>(choose).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('recovery.restore.code')),
        ' AAAA-BBBB ',
      );
      await tester.tap(find.text('Use the export\'s'));
      await tester.pump();
      await tap(tester, 'recovery.restore.choose');

      expect(backend.lastRestoreCode, 'AAAA-BBBB');
      expect(backend.lastRestorePolicy, RestoreConflictPolicy.replaceExisting);
      expect(
        message(tester),
        startsWith('Restored: 2 added, 0 replaced, 1 kept.'),
      );
    });

    testWidgets('Return in the code field chooses the export, once a code '
        'is entered', (tester) async {
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tap(tester, 'recovery.restore');
      final field = find.byKey(const ValueKey('recovery.restore.code'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(field, findsOneWidget);

      await tester.enterText(field, 'AAAA-BBBB');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(backend.lastRestoreCode, 'AAAA-BBBB');
    });

    testWidgets('a failed restore shows its sentence', (tester) async {
      await pumpScreen(tester, tab: SettingsTab.sync);
      backend.failWrites = const SettingsBackendException(
        'That recovery code does not open this export.',
      );

      await tap(tester, 'recovery.restore');
      await tester.enterText(
        find.byKey(const ValueKey('recovery.restore.code')),
        'AAAA',
      );
      await tester.pump();
      await tap(tester, 'recovery.restore.choose');

      expect(message(tester), 'That recovery code does not open this export.');
      expect(backend.lastRestoreCode, isNull);
    });
  });

  group('the Sync tab\'s sign-out', () {
    const account = SyncStatus(
      username: 'ops',
      baseUrl: 'https://sync.example.com',
    );
    const unsentWarning =
        'Some changes made on this device may not have reached the server. '
        'They stay on this device and sync when you sign in again.';

    testWidgets('a device that is not signed in shows no account', (
      tester,
    ) async {
      await pumpScreen(tester, tab: SettingsTab.sync);

      expect(find.textContaining('Signed in as'), findsNothing);
      expect(find.byKey(const ValueKey('sync.signOut')), findsNothing);
    });

    testWidgets('shows the account, asks, warns of unsent changes and signs '
        'out', (tester) async {
      backend
        ..syncStatus = account
        ..unsentChanges = true;
      await pumpScreen(tester, tab: SettingsTab.sync);
      expect(
        find.text('Signed in as ops on https://sync.example.com'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('sync.signOut')));
      await tester.pumpAndSettle();
      expect(find.text('Sign out of sync?'), findsOneWidget);
      expect(find.text(unsentWarning), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();
      expect(backend.signOuts, 1);
      expect(
        find.text(
          'Signed out. This device keeps its servers and saved passwords.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Signed in as'), findsNothing);
    });

    testWidgets('Cancel signs nothing out, and with nothing unsent there is '
        'no warning', (tester) async {
      backend.syncStatus = account;
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tester.tap(find.byKey(const ValueKey('sync.signOut')));
      await tester.pumpAndSettle();
      expect(find.text(unsentWarning), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(backend.signOuts, 0);
      expect(
        find.text('Signed in as ops on https://sync.example.com'),
        findsOneWidget,
      );
    });

    testWidgets('Return signs out: it is the dialog\'s default', (
      tester,
    ) async {
      backend.syncStatus = account;
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tester.tap(find.byKey(const ValueKey('sync.signOut')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(backend.signOuts, 1);
    });

    testWidgets('a sign-out that fails says so and keeps the account', (
      tester,
    ) async {
      backend
        ..syncStatus = account
        ..failSignOut = StateError('the keyring is locked');
      await pumpScreen(tester, tab: SettingsTab.sync);

      await tester.tap(find.byKey(const ValueKey('sync.signOut')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();

      expect(
        find.text('Sign-out failed: Bad state: the keyring is locked'),
        findsOneWidget,
      );
      expect(
        find.text('Signed in as ops on https://sync.example.com'),
        findsOneWidget,
      );
    });
  });
}
