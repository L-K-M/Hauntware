// Settings → General's rows (02 §10). The first is D19's update-check
// opt-out — a switch writing through the shell's persist-first sink,
// reverting on a failed write — followed by the version and the licenses.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/application_error_reporter.dart';
import '../top_toast.dart';

/// The live value and write sink the General section needs — assembled
/// by the shell so Settings reads fresh state and never captures a stale
/// controller. [onCheckForUpdatesChanged] must throw
/// on persist failure so the switch can revert (the immediate-persist
/// idiom 06 §8 cross-references).
final class GeneralSettings {
  const GeneralSettings({
    required this.checkForUpdates,
    required this.onCheckForUpdatesChanged,
    this.appVersion,
  });

  /// Live D19 update-check opt-out state (ON = the check may run).
  final bool checkForUpdates;

  /// Applies + persists a new toggle value. Throws on persist failure.
  final Future<void> Function(bool enabled) onCheckForUpdatesChanged;

  /// The running build's version as PackageInfo reports it, or null when
  /// the platform cannot tell — shown in the section and passed to the
  /// licenses page.
  final String? appVersion;
}

/// The 02 §10 General tab's rows. Each field commits through its sink
/// immediately; a failed write reverts the field and reports the error
/// rather than leaving the UI ahead of the store.
class GeneralSection extends StatefulWidget {
  const GeneralSection({super.key, required this.settings});

  final GeneralSettings settings;

  @override
  State<GeneralSection> createState() => _GeneralSectionState();
}

class _GeneralSectionState extends State<GeneralSection> {
  late bool _checkForUpdates = widget.settings.checkForUpdates;

  Future<void> _commitCheckForUpdates(bool value) async {
    setState(() => _checkForUpdates = value);
    try {
      await widget.settings.onCheckForUpdatesChanged(value);
    } on Object catch (error, stackTrace) {
      ApplicationErrorReporter().report(error, stackTrace);
      if (!mounted) return;
      setState(() => _checkForUpdates = !value);
      showTopToastIn(context, message: error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.settingsGeneralSection,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        SwitchListTile(
          key: const ValueKey('updates.checkEnabled'),
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.updateCheckEnabledLabel),
          subtitle: Text(l10n.updateCheckEnabledSubtitle),
          value: _checkForUpdates,
          onChanged: (value) => unawaited(_commitCheckForUpdates(value)),
        ),
        // The running build, so a bug report can name it; the licenses
        // page repeats it under the app name.
        Text(
          widget.settings.appVersion == null
              ? l10n.aboutVersionUnknown
              : l10n.aboutVersion(widget.settings.appVersion!),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        // The notices of everything Poltergeist includes: Flutter's
        // NOTICES (PDFium's among them), plus the APK's Maven libraries on
        // Android (ghost_licenses).
        ListTile(
          key: const ValueKey('settings.licenses'),
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.openSourceLicensesLabel),
          subtitle: Text(l10n.openSourceLicensesSubtitle),
          onTap: () => showLicensePage(
            context: context,
            applicationName: l10n.appTitle,
            applicationVersion: widget.settings.appVersion,
            applicationLegalese: l10n.openSourceLicensesLegalese,
          ),
        ),
      ],
    );
  }
}
