import 'package:flutter/material.dart';
import 'package:ghost_ui/ghost_ui.dart' show showTopToast;
import 'package:klabautermann_core/klabautermann_core.dart';

import '../controllers/sync_controller.dart';
import '../l10n/app_localizations.dart';

const double _dialogMaxWidth = 480;

/// The sync control's action (the rail's chip, the phone's button, and
/// Settings > Sync's Sync now): the sign-in when
/// [SyncSignInSettings.needsSignIn], otherwise one round, whose failure is
/// told in a top toast. A round that succeeds shows itself in the fleet.
Future<void> runSyncAction(
  BuildContext context,
  SyncSignInSettings sync,
) async {
  if (sync.busy) return;
  if (sync.needsSignIn) return showSyncSignIn(context, sync);

  final overlay = Overlay.of(context, rootOverlay: true);
  final l10n = AppLocalizations.of(context);
  final status = await sync.syncNow();
  if (!overlay.mounted) return;
  if (syncHeldMessage(
        l10n,
        accountFull: status.failure == SyncFailure.accountFull,
        awaitingSpace: status.recordsAwaitingSpace,
        tooLarge: status.recordsTooLarge,
      )
      case final held?) {
    showTopToast(overlay, message: held);
  } else if (status.failure case final failure?) {
    showTopToast(overlay, message: syncFailureMessage(l10n, failure));
  } else if (status.passphraseUnverified) {
    showTopToast(overlay, message: l10n.syncPassphraseUnverified);
  }
}

/// What a round left on this device, as the user reads it: the records
/// waiting for space on a full account, then those too large for the
/// server; null when it left nothing.
String? syncHeldMessage(
  AppLocalizations l10n, {
  required bool accountFull,
  required int awaitingSpace,
  required int tooLarge,
}) {
  final waiting = awaitingSpace > 0
      ? l10n.syncRecordsAwaitingSpace(awaitingSpace)
      : accountFull
      ? l10n.syncFailedAccountFull
      : null;
  final large = tooLarge > 0 ? l10n.syncRecordsTooLarge(tooLarge) : null;
  return switch ((waiting, large)) {
    (final waiting?, final large?) => l10n.syncHeldNotice(waiting, large),
    (final waiting?, null) => waiting,
    (null, final large?) => large,
    (null, null) => null,
  };
}

/// The sync control's tooltip, with what the latest round left on this
/// device under it.
String syncActionTooltip(AppLocalizations l10n, SyncSignInSettings sync) {
  final action = switch (sync.account) {
    final account? when !sync.needsSignIn => l10n.syncNowTooltip(
      account.username,
      Uri.tryParse(account.baseUrl)?.host ?? account.baseUrl,
    ),
    _ => l10n.syncSignInTooltip,
  };
  final held = syncHeldMessage(
    l10n,
    accountFull: sync.accountFull,
    awaitingSpace: sync.recordsAwaitingSpace,
    tooLarge: sync.recordsTooLarge,
  );
  return held == null ? action : l10n.syncActionTooltipHeld(action, held);
}

/// Opens the sign-in of 03 §4.3 steps 1 and 2 over [context].
Future<void> showSyncSignIn(BuildContext context, SyncSignInSettings sync) =>
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _dialogMaxWidth),
          child: SyncSignInForm(sync: sync),
        ),
      ),
    );

/// The user-facing sentence for a sync [failure].
String syncFailureMessage(AppLocalizations l10n, SyncFailure failure) =>
    switch (failure) {
      SyncFailure.directoryShared => l10n.syncFailedDirectoryShared,
      SyncFailure.noDeviceId => l10n.syncFailedNoDeviceId,
      SyncFailure.notEnrolled => l10n.syncSignInTooltip,
      SyncFailure.otherAccount => l10n.syncFailedOtherAccount,
      SyncFailure.invalidRequest => l10n.syncValidationServerAddress,
      SyncFailure.kdfDowngrade => l10n.syncFailedKdfDowngrade,
      SyncFailure.credentialsRejected => l10n.syncFailedCredentials,
      SyncFailure.sessionRejected => l10n.syncFailedSession,
      SyncFailure.unreachable => l10n.syncFailedUnreachable,
      SyncFailure.serverError => l10n.syncFailedServer,
      SyncFailure.accountFull => l10n.syncFailedAccountFull,
      SyncFailure.keystoreUnavailable => l10n.syncFailedKeystore,
      SyncFailure.storeUnavailable => l10n.syncFailedStore,
      SyncFailure.other => l10n.syncFailed,
    };

/// The sentence for a field the suite's enrollment rule refuses.
String _issueMessage(AppLocalizations l10n, SyncEnrollmentIssue issue) =>
    switch (issue) {
      SyncEnrollmentIssue.invalidServerUrl => l10n.syncValidationServerAddress,
      SyncEnrollmentIssue.credentialsInUrl => l10n.syncValidationUrlCredentials,
      SyncEnrollmentIssue.missingUsername => l10n.syncValidationAccountName,
      SyncEnrollmentIssue.missingPassword => l10n.syncValidationPassword,
      // A sign-in has no confirmation field; the rule asks for one only
      // when registering, which Klabautermann never does.
      SyncEnrollmentIssue.missingEncryptionPassphrase ||
      SyncEnrollmentIssue.missingConfirmation ||
      SyncEnrollmentIssue.confirmationMismatch => l10n.syncValidationPassphrase,
    };

enum _Step { account, confirm }

/// Where the sign-in shows.
enum SyncSignInPresentation {
  /// Its own dialog, behind the sync control: it closes with Cancel and
  /// once the sign-in succeeds.
  dialog,

  /// In place in Settings > Sync, under the section's own heading: nothing
  /// to cancel, and nothing takes the focus as the tab opens.
  inline,
}

/// The sign-in (03 §4.3): step 1 explains where the list comes from and
/// takes the Séance account, step 2 asks the fleet assertion and makes the
/// disclosures before anything is sent. Nothing reaches the engine until
/// the user confirms, so no record is pulled before the assertion.
class SyncSignInForm extends StatefulWidget {
  const SyncSignInForm({
    super.key,
    required this.sync,
    this.presentation = SyncSignInPresentation.dialog,
  });

  final SyncSignInSettings sync;
  final SyncSignInPresentation presentation;

  @override
  State<SyncSignInForm> createState() => _SyncSignInFormState();
}

class _SyncSignInFormState extends State<SyncSignInForm> {
  late final _baseUrl = TextEditingController(
    text: widget.sync.account?.baseUrl,
  );
  late final _username = TextEditingController(
    text: widget.sync.account?.username,
  );
  final _password = TextEditingController();
  final _passphrase = TextEditingController();

  _Step _step = _Step.account;
  bool _fleetAsserted = false;

  /// The optional host key assertion (M5 plan M07), offered only while the
  /// engine names a release.
  bool _pinsAsserted = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _baseUrl.dispose();
    _username.dispose();
    _password.dispose();
    _passphrase.dispose();
    super.dispose();
  }

  void _continue() {
    final issue = validateSyncEnrollment(
      mode: SyncEnrollmentMode.login,
      baseUrl: _baseUrl.text,
      username: _username.text,
      password: _password.text,
      encryptionPassphrase: _passphrase.text,
    );
    setState(() {
      _error = issue == null
          ? null
          : _issueMessage(AppLocalizations.of(context), issue);
      if (issue == null) _step = _Step.confirm;
    });
  }

  Future<void> _signIn() async {
    final l10n = AppLocalizations.of(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    setState(() {
      _busy = true;
      _error = null;
    });
    final status = await widget.sync.signIn(
      baseUrl: _baseUrl.text,
      username: _username.text,
      password: _password.text,
      encryptionPassphrase: _passphrase.text,
    );
    if (!mounted) return;

    if (status.failure case final failure?) {
      setState(() {
        _busy = false;
        _error = syncFailureMessage(l10n, failure);
      });
      return;
    }
    final pins = widget.sync.pinPublication;
    var pinsFailed = false;
    if (_pinsAsserted && pins != null) {
      // After the sign-in, which the assertion does not hold up: a failed
      // one is said once, and Settings > Sync offers it again.
      try {
        await pins.setAsserted(true);
      } on Exception catch (error) {
        debugPrint('$error');
        pinsFailed = true;
      }
      if (!mounted) return;
    }
    switch (widget.presentation) {
      case SyncSignInPresentation.dialog:
        Navigator.of(context).pop();
      case SyncSignInPresentation.inline:
        // The section shows the account from now on. While it still asks
        // for a sign-in (no record confirmed the passphrase), the form
        // starts over with the address and account name kept.
        setState(() {
          _busy = false;
          _step = _Step.account;
          _fleetAsserted = false;
          _pinsAsserted = false;
          _password.clear();
          _passphrase.clear();
        });
    }
    showTopToast(
      overlay,
      message: status.passphraseUnverified
          ? l10n.syncPassphraseUnverified
          : l10n.syncSignedIn,
    );
    if (pinsFailed) {
      showTopToast(overlay, message: l10n.settingsPinPublicationNotChanged);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final material = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final error = _error;
    final account = _step == _Step.account;
    final dialog = widget.presentation == SyncSignInPresentation.dialog;

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            account ? l10n.syncSignInTitle : l10n.syncConfirmTitle,
            style: dialog
                ? theme.textTheme.titleLarge
                : theme.textTheme.titleSmall,
          ),
        ),
        const SizedBox(height: 12),
        if (account) ..._accountStep(l10n) else ..._confirmStep(l10n),
        if (error != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            if (account && dialog)
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(material.cancelButtonLabel),
              )
            else if (!account)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _step = _Step.account;
                        _error = null;
                      }),
                child: Text(material.backButtonTooltip),
              ),
            if (account)
              FilledButton(
                onPressed: _continue,
                child: Text(material.continueButtonLabel),
              )
            else
              FilledButton(
                onPressed: _fleetAsserted && !_busy ? _signIn : null,
                child: Text(l10n.syncSignInAction),
              ),
          ],
        ),
      ],
    );
    if (!dialog) return form;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: form,
    );
  }

  List<Widget> _accountStep(AppLocalizations l10n) => [
    Text(l10n.syncSignInBody),
    const SizedBox(height: 16),
    TextField(
      controller: _baseUrl,
      // Not inline: opening Settings > Sync should not raise a keyboard.
      autofocus: widget.presentation == SyncSignInPresentation.dialog,
      keyboardType: TextInputType.url,
      autocorrect: false,
      decoration: InputDecoration(labelText: l10n.syncServerAddress),
      onSubmitted: (_) => _continue(),
    ),
    TextField(
      controller: _username,
      autocorrect: false,
      decoration: InputDecoration(labelText: l10n.syncAccountName),
      onSubmitted: (_) => _continue(),
    ),
    TextField(
      controller: _password,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      obscureText: true,
      decoration: InputDecoration(labelText: l10n.syncPassword),
      onSubmitted: (_) => _continue(),
    ),
    TextField(
      controller: _passphrase,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      obscureText: true,
      decoration: InputDecoration(
        labelText: l10n.syncPassphrase,
        helperText: l10n.syncPassphraseHelper,
      ),
      onSubmitted: (_) => _continue(),
    ),
  ];

  List<Widget> _confirmStep(AppLocalizations l10n) => [
    CheckboxListTile(
      value: _fleetAsserted,
      onChanged: _busy
          ? null
          : (value) => setState(() => _fleetAsserted = value ?? false),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(l10n.syncFleetAssertion),
      subtitle: Text(l10n.syncFleetAssertionDetail),
    ),
    if (widget.sync.pinPublication?.value.release case final release?)
      CheckboxListTile(
        value: _pinsAsserted,
        onChanged: _busy
            ? null
            : (value) => setState(() => _pinsAsserted = value ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(l10n.syncPinPublicationAssertion(release)),
        subtitle: Text(l10n.syncPinPublicationAssertionDetail),
      ),
    const SizedBox(height: 8),
    Text(l10n.syncDisclosureAccountKey),
    const SizedBox(height: 8),
    Text(l10n.syncDisclosure),
    if (_busy) ...[const SizedBox(height: 16), const LinearProgressIndicator()],
  ];
}
