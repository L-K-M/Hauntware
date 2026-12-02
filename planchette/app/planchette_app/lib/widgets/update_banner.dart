import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ghost_apk_update/ghost_apk_update.dart';
import 'package:ghost_ui/ghost_ui.dart' show ghostFormatBinarySize;
import 'package:ghost_update/ghost_update.dart';

import '../l10n/app_localizations.dart';

/// The newer release the launch check found, as the sibling apps' banners
/// show it, with the one action that resolves it: on Android it downloads
/// and installs the release APK once the user chooses Update, and every
/// other platform links to the release page. Dismissing also stops a
/// running download. Nothing while there is no newer release.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({
    super.key,
    required this.updates,
    required this.openRelease,
  });

  final UpdateCheckController updates;
  final Future<void> Function(Uri url) openRelease;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      final info = updates.update;
      if (info == null) return const SizedBox.shrink();

      final l10n = AppLocalizations.of(context);
      final apk = updates.updateApk;
      String size(int bytes) => ghostFormatBinarySize(bytes);
      final (title, detail, verbs) = switch ((apk, updates.download)) {
        (_?, ApkUpdateDownloading(:final received, :final total)) => (
          l10n.updateDownloading(info.latestVersion),
          l10n.updateProgress(size(received), size(total)),
          [(l10n.updateActionCancel, updates.cancelUpdate)],
        ),
        (_?, ApkUpdateReady()) => (
          l10n.updateReady(info.latestVersion),
          null,
          [(l10n.updateActionInstall, updates.installUpdate)],
        ),
        (_?, ApkUpdateFailed(:final failure)) => (
          l10n.updateFailed(info.latestVersion),
          switch (failure) {
            ApkUpdateFailure.download => l10n.updateFailedDownload,
            ApkUpdateFailure.verification => l10n.updateFailedVerification,
            ApkUpdateFailure.installer => l10n.updateFailedInstaller,
          },
          [(l10n.updateActionRetry, updates.installUpdate)],
        ),
        (final apk?, ApkUpdateIdle()) => (
          l10n.updateAvailable(info.latestVersion),
          l10n.updateDownloadSize(size(apk.size)),
          [(l10n.updateActionUpdate, updates.installUpdate)],
        ),
        (null, _) => (
          l10n.updateAvailable(info.latestVersion),
          null,
          [
            (
              l10n.updateActionViewRelease,
              () => unawaited(openRelease(info.releasesUrl)),
            ),
          ],
        ),
      };
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return Material(
        key: const ValueKey('update-banner'),
        color: colors.secondaryContainer,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Icon(Icons.system_update_alt, color: colors.onSecondaryContainer),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSecondaryContainer,
                        ),
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSecondaryContainer,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final (label, run) in verbs)
                          TextButton(onPressed: run, child: Text(label)),
                      ],
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: updates.dismiss,
                child: Text(l10n.updateActionDismiss),
              ),
            ],
          ),
        ),
      );
    },
  );
}
