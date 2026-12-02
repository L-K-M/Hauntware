import 'package:ghost_apk_update/ghost_apk_update.dart';
import 'package:ghost_update/ghost_update.dart';
import 'package:seance_core/seance_core.dart'
    show UpdateChecker, hauntwareUpdateRepo;

import 'app_settings.dart';

/// The `User-Agent` Planchette's update check sends, so GitHub sees
/// Planchette rather than the shared checker's Séance default.
const planchetteUpdateUserAgent = 'Planchette-update-check';

/// The release asset an Android build updates itself from; the release
/// manifest (scripts/release-manifest.txt) names it.
const planchetteAndroidReleaseAsset = 'planchette-android.apk';

/// The launch update check, as the sibling apps run it: one plain GET of
/// GitHub's latest-release endpoint per launch, compared locally, and
/// opted out of in Settings, whose switch [settings] keeps. On Android the
/// banner can download the release APK once the user chooses Update;
/// everywhere else it links to the release page.
UpdateCheckController openUpdateCheck(
  SettingsController settings, {
  required bool android,
}) => UpdateCheckController(
  checker: UpdateChecker(
    repo: hauntwareUpdateRepo,
    userAgent: planchetteUpdateUserAgent,
  ),
  apkUpdater: android ? ApkUpdater() : null,
  androidReleaseAsset: planchetteAndroidReleaseAsset,
  enabled: settings.value.checkForUpdates,
  onEnabledChanged: settings.saveCheckForUpdates,
);

/// Compares [appVersion] against the latest release. Best-effort: an
/// unknown version, a failure, or no answer shows nothing and never
/// affects startup.
Future<void> checkForUpdateAtLaunch(
  UpdateCheckController updates,
  String? appVersion,
) async {
  if (appVersion == null) return;
  try {
    await updates.checkForUpdate(appVersion);
  } on Object {
    // The update check is best-effort; a failure shows nothing.
  }
}
