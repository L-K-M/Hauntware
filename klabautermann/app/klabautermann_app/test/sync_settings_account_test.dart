import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klabautermann_app/controllers/sync_secrets_controller.dart';
import 'package:klabautermann_core/klabautermann_core.dart';

import 'support/harness.dart';
import 'support/sync_sign_in.dart';

/// Settings > Sync's account section on a phone (03 §4.3): the sign-in in
/// place, as Séance's and Poltergeist's Sync tabs have it, then the
/// account with how the latest sync went, Sync now and the sign-out.
void main() {
  const phone = Size(400, 860);

  Future<AppHarness> openSync(
    WidgetTester tester, {
    SyncAccountInfo? syncAccount,
  }) async {
    final syncSecrets = SyncSecretsController(apply: (_) {});
    addTearDown(syncSecrets.dispose);
    final harness = await pumpApp(
      tester,
      size: phone,
      syncAccount: syncAccount,
      syncSecrets: syncSecrets,
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    return harness;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
  }

  testWidgets('signs in from Settings > Sync, then offers Sync now and the '
      'sign-out', (tester) async {
    final harness = await openSync(tester);

    expect(find.text('Sign in to your Séance account'), findsOneWidget);
    expect(find.text('Sync now'), findsNothing);
    // In place, nothing takes the focus as the tab opens.
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Server address'))
          .autofocus,
      isFalse,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Server address'),
      testSyncAccount.baseUrl,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Account name'),
      testSyncAccount.username,
    );
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await tester.enterText(
      find.widgetWithText(TextField, 'Encryption passphrase'),
      'pp',
    );
    // Nothing to cancel in place.
    expect(find.text('Cancel'), findsNothing);
    await tapVisible(tester, find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Before you sign in'), findsOneWidget);
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);
    await tapVisible(tester, find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tapVisible(tester, signIn);
    await tester.pump();

    final request =
        harness.engine.sentOfType<EnrollSync>().single as EnrollSync;
    expect(
      (
        request.baseUrl,
        request.username,
        request.password,
        request.encryptionPassphrase,
      ),
      (testSyncAccount.baseUrl, testSyncAccount.username, 'pw', 'pp'),
    );
    harness.engine.emit(
      const SyncStatus(
        SyncPhase.succeeded,
        operation: SyncOperation.enroll,
        account: testSyncAccount,
      ).answering(request.requestId),
    );
    await tester.pumpAndSettle();

    expect(find.text('Account'), findsOneWidget);
    expect(
      find.text('Signed in as ops on https://sync.example.com'),
      findsOneWidget,
    );
    expect(find.textContaining('Last synced at'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Password'), findsNothing);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('Sync now runs a round, and the status line says why one '
      'failed until one succeeds', (tester) async {
    final harness = await openSync(tester, syncAccount: testSyncAccount);
    expect(find.text('Server address'), findsNothing);

    await tapVisible(tester, find.text('Sync now'));
    await tester.pump();
    expect(find.text('Syncing…'), findsOneWidget);
    final first =
        harness.engine.sentOfType<RunSyncRound>().single as RunSyncRound;
    harness.engine.emit(
      const SyncStatus(
        SyncPhase.failed,
        operation: SyncOperation.round,
        account: testSyncAccount,
        failure: SyncFailure.unreachable,
      ).answering(first.requestId),
    );
    await tester.pumpAndSettle();
    const unreachable =
        'The sync server could not be reached. Check the address and your '
        'connection.';
    // The status line, and the toast the sync control shows.
    expect(find.text(unreachable), findsNWidgets(2));
    await tester.pumpAndSettle(const Duration(seconds: 10));
    expect(find.text(unreachable), findsOneWidget);

    await tapVisible(tester, find.text('Sync now'));
    await tester.pump();
    final second =
        harness.engine.sentOfType<RunSyncRound>().last as RunSyncRound;
    harness.engine.emit(
      const SyncStatus(
        SyncPhase.succeeded,
        operation: SyncOperation.round,
        account: testSyncAccount,
      ).answering(second.requestId),
    );
    await tester.pumpAndSettle();
    expect(find.text(unreachable), findsNothing);
    expect(find.textContaining('Last synced at'), findsOneWidget);
  });

  testWidgets('an account whose passphrase no record confirmed offers the '
      'sign-in again, filled in', (tester) async {
    final harness = await openSync(tester, syncAccount: testSyncAccount);

    harness.engine.emit(
      const SyncStatus(
        SyncPhase.succeeded,
        operation: SyncOperation.round,
        account: testSyncAccount,
        passphraseUnverified: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No record on the account has confirmed'),
      findsOneWidget,
    );
    expect(find.text('Sync now'), findsNothing);
    expect(find.text('Sign out'), findsOneWidget);
    final address = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Server address'),
    );
    expect(address.controller!.text, testSyncAccount.baseUrl);
  });
}
