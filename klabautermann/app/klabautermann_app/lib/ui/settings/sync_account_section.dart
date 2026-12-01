import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ghost_ui/ghost_ui.dart' show showTopToast;
import 'package:klabautermann_core/klabautermann_core.dart' show SyncFailure;

import '../../controllers/sync_controller.dart' show SyncSignInSettings;
import '../../controllers/sync_sign_out.dart';
import '../../l10n/app_localizations.dart';
import '../sync_sign_in.dart';

/// The Sync tab's account section (03 §4.3), as Séance's and Poltergeist's
/// Sync tabs have one: while no account is enrolled, the sign-in in place;
/// once one is, the account, how the latest sync went, Sync now and the
/// sign-out, with the sign-in again while the account asks for it. Without
/// [sync] it shows only an enrolled account and its sign-out.
class SyncAccountSection extends StatelessWidget {
  const SyncAccountSection({super.key, this.sync, this.signOut})
    : assert(sync != null || signOut != null, 'Nothing to show');

  /// The sign-in, Sync now and the latest sync's outcome; null leaves them
  /// out.
  final SyncSignInSettings? sync;

  /// The sign-out; null leaves it out.
  final SyncSignOutSettings? signOut;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([?sync, ?signOut]),
    builder: (context, _) {
      final sync = this.sync;
      final signOut = this.signOut;
      final account = sync?.account ?? signOut?.account;
      if (sync == null && account == null) return const SizedBox.shrink();

      // The sign-in's own title heads the section until an account is
      // enrolled.
      if (account == null) {
        return SyncSignInForm(
          sync: sync!,
          presentation: SyncSignInPresentation.inline,
        );
      }

      final l10n = AppLocalizations.of(context);
      final needsSignIn = sync?.needsSignIn ?? false;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.settingsSyncAccountTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: 4),
          Text(l10n.settingsSyncAccount(account.username, account.baseUrl)),
          if (sync != null) ...[
            const SizedBox(height: 4),
            _SyncStatusLine(sync: sync),
          ],
          if (sync != null && needsSignIn) ...[
            const SizedBox(height: 16),
            SyncSignInForm(
              sync: sync,
              presentation: SyncSignInPresentation.inline,
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (sync != null && !needsSignIn)
                FilledButton.tonal(
                  onPressed: sync.busy
                      ? null
                      : () => unawaited(runSyncAction(context, sync)),
                  child: Text(l10n.settingsSyncNow),
                ),
              if (signOut != null)
                OutlinedButton(
                  onPressed: signOut.busy
                      ? null
                      : () => unawaited(_signOut(context, signOut)),
                  child: Text(l10n.settingsSyncSignOut),
                ),
            ],
          ),
        ],
      );
    },
  );

  /// Asks first, saying which connections close, then signs out; a
  /// failure shows a toast and leaves the account as it was.
  Future<void> _signOut(BuildContext context, SyncSignOutSettings model) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final l10n = AppLocalizations.of(context);
    final int open;
    try {
      open = await model.openConnectionsRemoved();
    } on Exception catch (error) {
      // Without the count the confirmation could not warn, so nothing runs.
      debugPrint('$error');
      if (overlay.mounted) {
        showTopToast(overlay, message: l10n.settingsSyncSignOutFailed);
      }
      return;
    }
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settingsSyncSignOutTitle),
        // A phone at large text with the keyboard up can outgrow the
        // confirmation; scroll rather than clip (UIA-04).
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.settingsSyncSignOutBody),
            if (open > 0) ...[
              const SizedBox(height: 12),
              Text(
                l10n.settingsSyncSignOutOpenConnections(open),
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.settingsSyncSignOutCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settingsSyncSignOut),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await model.signOut();
    } on SyncSignOutFailedException catch (error) {
      debugPrint('$error');
      if (overlay.mounted) {
        showTopToast(overlay, message: l10n.settingsSyncSignOutFailed);
      }
    }
  }
}

/// How the latest sync went, as Séance's Sync tab says it: under way, why
/// it failed, the unconfirmed passphrase that asks for a sign-in again,
/// what stays on this device, or when it last succeeded. Nothing before the
/// first sync of this run.
class _SyncStatusLine extends StatelessWidget {
  const _SyncStatusLine({required this.sync});

  final SyncSignInSettings sync;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    if (sync.busy) {
      return Row(
        children: [
          const SizedBox.square(
            dimension: 12,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(l10n.settingsSyncSyncing, style: style)),
        ],
      );
    }
    final problem = switch (sync) {
      // A refused session is the failure that asks for a sign-in again. A
      // full account is said with what waits, as the held notice says it.
      SyncSignInSettings(lastFailure: final failure?)
          when failure != SyncFailure.accountFull =>
        syncFailureMessage(l10n, failure),
      SyncSignInSettings(needsSignIn: true) => l10n.syncPassphraseUnverified,
      _ => syncHeldMessage(
        l10n,
        accountFull: sync.accountFull,
        awaitingSpace: sync.recordsAwaitingSpace,
        tooLarge: sync.recordsTooLarge,
      ),
    };
    if (problem != null) {
      return Semantics(
        liveRegion: true,
        child: Text(
          problem,
          style: style?.copyWith(color: theme.colorScheme.error),
        ),
      );
    }
    final at = sync.lastSyncedAt;
    if (at == null) return const SizedBox.shrink();
    final material = MaterialLocalizations.of(context);
    final time = material.formatTimeOfDay(TimeOfDay.fromDateTime(at));
    final now = DateTime.now();
    final today =
        at.year == now.year && at.month == now.month && at.day == now.day;
    return Text(
      today
          ? l10n.settingsSyncLastSyncedToday(time)
          : l10n.settingsSyncLastSyncedOn(
              material.formatShortMonthDay(at),
              time,
            ),
      style: style,
    );
  }
}
