import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:klabautermann_core/klabautermann_core.dart';

import 'account_size.dart';
import 'engine_reads.dart';
import 'pin_publication_controller.dart' show PinPublicationSettings;

/// What Settings reads and resolves of the host-key quarantine diff, apart
/// from where it runs: [SyncController] in the app, and a copy kept over the
/// settings link in the desktop settings window.
abstract interface class PinConflictsSettings implements Listenable {
  /// The conflicts the engine reports, in its order.
  List<SyncPinConflict> get conflicts;

  /// Whether a resolution is in flight; the cards disable their buttons
  /// while it is, so a double tap cannot send two.
  bool get resolving;

  /// Resolves the conflict at [locator]: [keepLocal] keeps this device's pin
  /// and re-pushes it, false trusts the pulled key. Throws
  /// [PinConflictNotResolvedException] when the engine refuses or the
  /// conflict no longer stands.
  Future<void> resolvePinConflict(
    SyncPinConflict conflict, {
    required bool keepLocal,
  });
}

/// What the sign-in (03 §4.3 steps 1 and 2) and Settings > Sync read and
/// run of the sync account, apart from where it runs: [SyncController] in
/// the app, and a copy kept over the settings link in the desktop settings
/// window.
abstract interface class SyncSignInSettings implements Listenable {
  /// The enrolled account, or null.
  SyncAccountInfo? get account;

  /// Whether a sign-in or round is under way, including one the engine
  /// started itself.
  bool get busy;

  /// Whether the next sync action should be a sign-in rather than a round:
  /// no account yet, no record has confirmed the encryption passphrase
  /// (03 §4.5), or the server refused the stored session.
  bool get needsSignIn;

  /// What the latest round left on this device (03 §4.4), as
  /// [SyncController.accountFull] and the counts beside it say.
  bool get accountFull;
  int get recordsAwaitingSpace;
  int get recordsTooLarge;

  /// When a sign-in or round last succeeded while the app ran; null before
  /// one, and while no account is enrolled.
  DateTime? get lastSyncedAt;

  /// Why the latest sign-in or round failed; null when it succeeded or
  /// none has ended yet.
  SyncFailure? get lastFailure;

  /// The host key sharing assertion the sign-in offers while a release is
  /// named (M5 plan M07); null when the app holds none.
  PinPublicationSettings? get pinPublication;

  /// Signs in to the Séance account (03 §4.3 step 1) and completes with the
  /// engine's answer.
  Future<SyncStatus> signIn({
    required String baseUrl,
    required String username,
    required String password,
    required String encryptionPassphrase,
  });

  /// Runs one round and completes with the engine's answer.
  Future<SyncStatus> syncNow();
}

/// A resolution the engine refused or did not apply.
final class PinConflictNotResolvedException implements Exception {
  const PinConflictNotResolvedException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The sync account concern (03 §4.3, §10.1): the account this device is
/// enrolled in, the sign-in, and the rounds the user asks for. A round
/// pushes what the engine sealed since (03 §4.4, [engineSyncPushPolicy]);
/// a sign-in pushes nothing.
final class SyncController extends ChangeNotifier
    implements PinConflictsSettings, SyncSignInSettings {
  /// [account] is the one the engine started with
  /// ([EngineReady.syncAccount]). [pinPublication] is what the sign-in
  /// offers to assert, when a release is named (M5 plan M07). [now] stamps
  /// [lastSyncedAt].
  SyncController(
    this._engine, {
    this._account,
    this.pinPublication,
    this._now = DateTime.now,
  }) {
    _events = _engine.events.listen(_onEngineEvent, onDone: _onEngineDone);
    _waiting = EngineReads(
      _engine,
      (event) => switch (event) {
        SyncStatus(:final requestId?) => (requestId, event),
        _ => null,
      },
    );
  }

  final EngineClient _engine;
  late final StreamSubscription<EngineEvent> _events;
  final DateTime Function() _now;

  @override
  final PinPublicationSettings? pinPublication;

  SyncAccountInfo? _account;
  bool _passphraseUnverified = false;
  SyncFailure? _lastFailure;
  DateTime? _lastSyncedAt;
  bool _accountFull = false;
  int _recordsAwaitingSpace = 0;
  int _recordsTooLarge = 0;
  bool _engineStopped = false;
  bool _disposed = false;

  /// The answers still to come. The engine ends each operation with one
  /// final [SyncStatus] that echoes its request's id; the rounds it
  /// starts itself after a catalog write carry none, so they answer
  /// nobody here.
  late final EngineReads<SyncStatus> _waiting;
  var _count = 0;

  /// Whether an operation is running, whether or not it was asked for
  /// here.
  bool _running = false;

  /// The pin-conflict reads and resolutions still to come, oldest first.
  /// A null locator is a read, and every one is answered by the engine's
  /// next [PinConflictsChanged] or a refusal, in request order.
  final List<(String?, Completer<void>)> _pinRequests = [];

  /// The locators whose resolution is in flight, so a second tap on the
  /// same card is refused rather than queued.
  final Set<String> _resolving = {};

  List<SyncPinConflict> _conflicts = const [];

  @override
  SyncAccountInfo? get account => _account;

  @override
  DateTime? get lastSyncedAt => _lastSyncedAt;

  @override
  SyncFailure? get lastFailure => _lastFailure;

  @override
  List<SyncPinConflict> get conflicts => List.unmodifiable(_conflicts);

  @override
  bool get resolving => _resolving.isNotEmpty;

  /// The account's size after the latest operation that succeeded in this
  /// engine run (SYN-09); null before one, and while no account is
  /// enrolled.
  ValueListenable<AccountSize?> get accountSize => _accountSize;
  final _accountSize = ValueNotifier<AccountSize?>(null);

  /// Whether the latest round found the sync account full, whether or not
  /// the server said how many records wait ([recordsAwaitingSpace]), and
  /// how many records it left on this device as too large for the server
  /// (03 §4.4). They come from any round, including one the engine started
  /// itself, and stay as they were through a round that failed for
  /// another reason, which cannot tell.
  @override
  bool get accountFull => _accountFull;
  @override
  int get recordsAwaitingSpace => _recordsAwaitingSpace;
  @override
  int get recordsTooLarge => _recordsTooLarge;

  /// Whether records stay on this device that a round could not store:
  /// the sync control shows it until a round stores them. Counts waiting
  /// records on their own, as the held notice does, though today's
  /// engine reports them only with [accountFull].
  bool get holdsRecords =>
      accountFull || _recordsAwaitingSpace > 0 || _recordsTooLarge > 0;

  @override
  bool get busy => _waiting.hasWaiting || _running;

  @override
  bool get needsSignIn =>
      _account == null ||
      _passphraseUnverified ||
      _lastFailure == SyncFailure.sessionRejected;

  @override
  Future<SyncStatus> signIn({
    required String baseUrl,
    required String username,
    required String password,
    required String encryptionPassphrase,
  }) => _send(
    SyncOperation.enroll,
    (requestId) => EnrollSync(
      baseUrl: baseUrl,
      username: username,
      password: password,
      encryptionPassphrase: encryptionPassphrase,
      requestId: requestId,
    ),
  );

  @override
  Future<SyncStatus> syncNow() => _send(
    SyncOperation.round,
    (requestId) => RunSyncRound(requestId: requestId),
  );

  /// Signs this device out of the account (03 §4.3) and completes with the
  /// engine's answer: the account's servers leave the fleet, the imports
  /// stay, and nothing on the sync server changes.
  Future<SyncStatus> signOut() => _send(
    SyncOperation.signOut,
    (requestId) => SignOutSync(requestId: requestId),
  );

  /// Asks the engine for the quarantine diff as it stands and updates
  /// [conflicts] with its answer. A read the engine refuses leaves the
  /// list as it is, since a startup read must not stop the app.
  Future<void> readPinConflicts() {
    if (_engineStopped) return Future.value();
    final answered = Completer<void>();
    _pinRequests.add((null, answered));
    try {
      _engine.send(const ReadPinConflicts());
    } on StateError {
      _pinRequests.removeWhere((pending) => identical(pending.$2, answered));
      return Future.value();
    }
    return answered.future.catchError((Object _) {});
  }

  @override
  Future<void> resolvePinConflict(
    SyncPinConflict conflict, {
    required bool keepLocal,
  }) async {
    if (_engineStopped) {
      throw const PinConflictNotResolvedException('The engine stopped');
    }
    if (_resolving.contains(conflict.locator)) {
      throw const PinConflictNotResolvedException(
        'That conflict is already being resolved',
      );
    }
    final answered = Completer<void>();
    _resolving.add(conflict.locator);
    _pinRequests.add((conflict.locator, answered));
    notifyListeners();
    try {
      _engine.send(
        ResolvePinConflict(
          conflict.locator,
          keepLocal: keepLocal,
          localFingerprintSha256: conflict.localFingerprintSha256,
          pulledFingerprintSha256: conflict.pulledFingerprintSha256,
        ),
      );
    } on StateError {
      _pinRequests.removeWhere((pending) => identical(pending.$2, answered));
      _resolving.remove(conflict.locator);
      notifyListeners();
      throw const PinConflictNotResolvedException('The engine stopped');
    }
    try {
      await answered.future;
    } finally {
      _resolving.remove(conflict.locator);
      if (!_disposed) notifyListeners();
    }
  }

  Future<SyncStatus> _send(
    SyncOperation operation,
    EngineRequest Function(String requestId) request,
  ) {
    if (_engineStopped) {
      return Future.value(_stopped(operation));
    }
    final requestId = 'sync-${_count++}';
    final answer = _waiting.read(
      requestId,
      request(requestId),
      () => _stopped(operation),
    );
    notifyListeners();
    return answer;
  }

  void _onEngineEvent(EngineEvent event) {
    switch (event) {
      case SyncStatus():
        _onSyncStatus(event);
      case PinConflictsChanged(:final conflicts):
        _setConflicts(conflicts);
        if (_pinRequests.isNotEmpty) {
          _pinRequests.removeAt(0).$2.complete();
        }
      case RequestRejected(:final requestName, :final reason)
          when requestName == 'ResolvePinConflict' ||
              requestName == 'ReadPinConflicts':
        if (_pinRequests.isNotEmpty) {
          _pinRequests
              .removeAt(0)
              .$2
              .completeError(PinConflictNotResolvedException(reason));
        }
      case _:
    }
  }

  void _onSyncStatus(SyncStatus event) {
    _account = event.account;
    if (_account == null) {
      _accountSize.value = null;
    } else if (event.prefixBudget case final budget?) {
      _accountSize.value = accountSizeOf(budget);
    }
    if (event.pinConflicts case final conflicts?) {
      _setConflicts(conflicts);
    }
    _running = event.phase == SyncPhase.running;
    if (_running) {
      notifyListeners();
      return;
    }
    _lastFailure = event.failure;
    if (_account == null) {
      _lastSyncedAt = null;
    } else if (event.phase == SyncPhase.succeeded &&
        event.operation != SyncOperation.signOut) {
      _lastSyncedAt = _now();
    }
    if (_account == null) {
      _accountFull = false;
      _recordsAwaitingSpace = _recordsTooLarge = 0;
    } else if (event.operation == SyncOperation.round &&
        (event.phase == SyncPhase.succeeded ||
            event.failure == SyncFailure.accountFull)) {
      _accountFull = event.failure == SyncFailure.accountFull;
      _recordsAwaitingSpace = event.recordsAwaitingSpace;
      _recordsTooLarge = event.recordsTooLarge;
    }
    if (event.phase == SyncPhase.succeeded) {
      _passphraseUnverified = event.passphraseUnverified;
    }
    // An answer naming a request completes it inside the helper.
    notifyListeners();
  }

  void _setConflicts(List<SyncPinConflict> conflicts) {
    if (listEquals(_conflicts, conflicts)) return;
    _conflicts = List.unmodifiable(conflicts);
    notifyListeners();
  }

  void _onEngineDone() {
    _engineStopped = true;
    _running = false;
    _waiting.dispose();
    for (final (_, answer) in _pinRequests) {
      answer.completeError(
        const PinConflictNotResolvedException('The engine stopped'),
      );
    }
    _pinRequests.clear();
    notifyListeners();
  }

  SyncStatus _stopped(SyncOperation operation) => SyncStatus(
    SyncPhase.failed,
    operation: operation,
    account: _account,
    failure: SyncFailure.other,
    detail: 'the engine stopped',
  );

  /// Settles every pending call as the engine stopping would, since no
  /// answer can reach a disposed controller, and refuses later calls.
  @override
  void dispose() {
    _disposed = true;
    _engineStopped = true;
    _running = false;
    _waiting.dispose();
    for (final (_, answer) in _pinRequests) {
      answer.completeError(
        const PinConflictNotResolvedException('The engine stopped'),
      );
    }
    _pinRequests.clear();
    unawaited(_events.cancel());
    _accountSize.dispose();
    super.dispose();
  }
}

/// [budget] for the account size view.
AccountSize accountSizeOf(SyncPrefixBudget budget) => AccountSize(
  prefixBytes: budget.usedBytes,
  budgetBytes: kSyncPrefixBudgetBytes,
  warnBytes: (kSyncPrefixBudgetBytes * kSyncPrefixWarnFraction).ceil(),
  rows: [
    for (final MapEntry(:key, :value) in budget.byPrefix.entries)
      AccountSizeRow(prefix: key, records: value.records, bytes: value.bytes),
  ],
);
