import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ghost_fonts/ghost_fonts.dart';
import 'package:ghost_keystore/app_lock.dart'
    show AppLockSettings, GhostAppLockSection, GhostAppLockSectionStrings;
import 'package:ghost_update/ghost_update.dart' show UpdateCheckSettings;
import 'package:planchette_editor/planchette_editor.dart';

import '../l10n/app_localizations.dart';
import 'app_settings.dart';

/// Settings: what the app looks like and how new documents indent.
///
/// Edits apply live rather than behind an OK button, so a text size can be
/// seen before it is kept. Cancel restores what was there when the dialog
/// opened, which is the one thing a live-preview dialog has to get right, and
/// a click outside the dialog does nothing, so a preview is never kept or
/// dropped by accident.
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.settings,
    this.appVersion,
    this.appLock,
    this.updates,
  });

  final SettingsController settings;

  /// The launch update check's switch; null leaves it out, as in tests
  /// that build the dialog without one.
  final UpdateCheckSettings? updates;

  /// The app lock's switch; null leaves the section out, as in tests that
  /// build the dialog without a lock.
  final AppLockSettings? appLock;

  /// The running build, as `readAppVersion` reported it; null when the
  /// platform could not tell.
  final String? appVersion;

  /// Show the dialog and resolve once the user is done.
  static Future<void> show(
    BuildContext context, {
    required SettingsController settings,
    String? appVersion,
    AppLockSettings? appLock,
    UpdateCheckSettings? updates,
  }) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => SettingsDialog(
      settings: settings,
      appVersion: appVersion,
      appLock: appLock,
      updates: updates,
    ),
  );

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  /// What was in force when the dialog opened, so Cancel has something to put
  /// back. Captured in initState: a lazy initializer would first run inside
  /// Cancel and capture the previewed value instead.
  late final AppSettings _starting;

  @override
  void initState() {
    super.initState();
    _starting = widget.settings.value;
  }

  AppSettings get _value => widget.settings.value;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.settings, ?widget.updates]),
    builder: (context, _) => _dialog(context),
  );

  /// The switch takes effect at once, through the update check, which
  /// saves it first; a save that fails leaves it as it was and says so.
  Future<void> _setCheckForUpdates(
    UpdateCheckSettings updates,
    bool enabled,
  ) async {
    try {
      await updates.setEnabled(enabled);
    } on SettingsNotSavedException {
      // The settings error line under the dialog says why.
    }
  }

  Widget _dialog(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final indentation = _value.indentation;
    final tabs = indentation.style == IndentStyle.tabs;
    return AlertDialog(
      title: Text(l10n.settingsTitle),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _section(theme, l10n.settingsAppearance),
              SegmentedButton<ThemeMode>(
                segments: [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text(l10n.settingsThemeSystem),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text(l10n.settingsThemeLight),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text(l10n.settingsThemeDark),
                  ),
                ],
                selected: {_value.themeMode},
                onSelectionChanged: (selection) =>
                    _apply(_value.copyWith(themeMode: selection.first)),
              ),
              const SizedBox(height: 16),
              _section(theme, l10n.settingsText),
              _slider(
                theme: theme,
                label: l10n.settingsTextSize,
                value: _value.fontSize,
                min: AppSettings.minimumFontSize,
                max: AppSettings.maximumFontSize,
                onChanged: (size) => _apply(_value.copyWith(fontSize: size)),
              ),
              _fontMenu(theme, l10n),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsLigatures),
                subtitle: Text(l10n.settingsLigaturesDetail),
                value: _value.ligatures == EditorLigatures.on,
                onChanged: (on) => _apply(
                  _value.copyWith(
                    ligatures: on ? EditorLigatures.on : EditorLigatures.off,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _section(theme, l10n.settingsIndentation),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: 16,
                overflowSpacing: 8,
                children: [
                  Text(
                    l10n.settingsIndentWith,
                    style: theme.textTheme.bodyMedium,
                  ),
                  SegmentedButton<IndentStyle>(
                    segments: [
                      ButtonSegment(
                        value: IndentStyle.spaces,
                        label: Text(l10n.indentSpaces),
                      ),
                      ButtonSegment(
                        value: IndentStyle.tabs,
                        label: Text(l10n.indentTabs),
                      ),
                    ],
                    selected: {indentation.style},
                    onSelectionChanged: (selection) => _apply(
                      _value.copyWith(
                        indentation: selection.first == IndentStyle.tabs
                            ? Indentation.tabs(width: indentation.width)
                            : Indentation.spaces(indentation.width),
                      ),
                    ),
                  ),
                ],
              ),
              _slider(
                theme: theme,
                label: l10n.settingsIndentWidth,
                value: indentation.width,
                min: 1,
                max: AppSettings.maximumIndentWidth,
                onChanged: (width) => _apply(
                  _value.copyWith(
                    indentation: tabs
                        ? Indentation.tabs(width: width)
                        : Indentation.spaces(width),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l10n.settingsIndentationDetail,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 16),
              _section(theme, l10n.settingsSaving),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsTrimWhitespace),
                value:
                    _value.saveOptions.trailingWhitespace ==
                    TrailingWhitespacePolicy.trim,
                onChanged: (enabled) => _apply(
                  _value.copyWith(
                    saveOptions: TextSaveOptions(
                      trailingWhitespace: enabled
                          ? TrailingWhitespacePolicy.trim
                          : TrailingWhitespacePolicy.preserve,
                      finalNewline: _value.saveOptions.finalNewline,
                    ),
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsFinalNewline),
                value:
                    _value.saveOptions.finalNewline ==
                    FinalNewlinePolicy.ensure,
                onChanged: (enabled) => _apply(
                  _value.copyWith(
                    saveOptions: TextSaveOptions(
                      trailingWhitespace: _value.saveOptions.trailingWhitespace,
                      finalNewline: enabled
                          ? FinalNewlinePolicy.ensure
                          : FinalNewlinePolicy.preserve,
                    ),
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsKeepUnsaved),
                subtitle: Text(l10n.settingsKeepUnsavedDetail),
                value: _value.unsavedOnQuit == UnsavedOnQuit.keep,
                onChanged: (enabled) => _apply(
                  _value.copyWith(
                    unsavedOnQuit: enabled
                        ? UnsavedOnQuit.keep
                        : UnsavedOnQuit.ask,
                  ),
                ),
              ),
              if (widget.appLock case final lock?) ...[
                const SizedBox(height: 16),
                GhostAppLockSection(
                  lock: lock,
                  strings: GhostAppLockSectionStrings(
                    title: l10n.settingsAppLockTitle,
                    toggle: l10n.settingsAppLock,
                    detail: l10n.settingsAppLockDetail,
                    unsupported: l10n.settingsAppLockUnsupported,
                    unavailable: l10n.settingsAppLockUnavailable,
                    notChanged: (change) =>
                        l10n.settingsAppLockNotChanged(change?.name ?? ''),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _section(theme, l10n.settingsAbout),
              // The running build, so a bug report can name it; the licenses
              // page repeats it under the app name.
              Text(switch (widget.appVersion) {
                null => l10n.settingsVersionUnknown,
                final version => l10n.settingsVersion(version),
              }),
              if (widget.updates case final updates?)
                SwitchListTile(
                  key: const ValueKey('settings.checkForUpdates'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.settingsCheckForUpdates),
                  subtitle: Text(l10n.settingsCheckForUpdatesDetail),
                  value: updates.enabled,
                  onChanged: (enabled) =>
                      unawaited(_setCheckForUpdates(updates, enabled)),
                )
              else
                const SizedBox(height: 8),
              // The notices of everything Planchette includes: Flutter's
              // NOTICES, plus the APK's Maven libraries on Android
              // (ghost_licenses).
              ListTile(
                key: const ValueKey('settings.licenses'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsLicenses),
                subtitle: Text(l10n.settingsLicensesDetail),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Planchette',
                  applicationVersion: widget.appVersion,
                  applicationLegalese: l10n.settingsLicensesLegalese,
                ),
              ),
              if (widget.settings.error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: Text(l10n.actionCancel)),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionDone),
        ),
      ],
    );
  }

  Widget _section(ThemeData theme, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      label,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _fontMenu(ThemeData theme, AppLocalizations l10n) {
    final stored = _value.fontFamily;
    final bundled = stored == null
        ? editorDefaultFont
        : BundledMonoFont.named(stored);
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(l10n.settingsFont, style: theme.textTheme.bodyMedium),
        ),
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey('settings.font'),
            icon: const Icon(Icons.font_download_outlined),
            label: Text(
              bundled == editorDefaultFont
                  ? l10n.settingsFontDefault(editorDefaultFont.displayName)
                  : bundled?.displayName ?? stored!,
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: _pickFont,
          ),
        ),
      ],
    );
  }

  Future<void> _pickFont() async {
    final chosen = await showMonoFontPicker(
      context,
      current: _value.fontFamily ?? '',
      defaultFont: editorDefaultFont,
      fontSize: _value.fontSize.toDouble(),
      ligatures: _value.ligatures == EditorLigatures.on
          ? MonoLigatures.on
          : MonoLigatures.off,
    );
    if (chosen == null || !mounted) return;

    _apply(
      _value.copyWith(
        fontFamily: () => chosen.family.isEmpty ? null : chosen.family,
        ligatures: chosen.ligatures == MonoLigatures.on
            ? EditorLigatures.on
            : EditorLigatures.off,
      ),
    );
  }

  /// Whole steps only: sizes and widths are integers, and a step per value
  /// lets the keyboard arrows move one at a time.
  Widget _slider({
    required ThemeData theme,
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) => Row(
    children: [
      SizedBox(
        width: 64,
        child: Text(label, style: theme.textTheme.bodyMedium),
      ),
      Expanded(
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: max - min,
          label: '$value',
          semanticFormatterCallback: (value) => AppLocalizations.of(
            context,
          ).settingsSliderValue(label, value.round()),
          onChanged: (value) => onChanged(value.round()),
        ),
      ),
      SizedBox(
        width: 32,
        child: Text(
          '$value',
          textAlign: TextAlign.end,
          style: theme.textTheme.bodyMedium,
        ),
      ),
    ],
  );

  void _apply(AppSettings next) => unawaited(widget.settings.update(next));

  /// Restore the preview without replacing layout changes from another
  /// window or the View menu, the app lock or the update check: their
  /// switches take effect at once, the lock's after its own
  /// authentication, so Cancel has nothing to undo.
  void _cancel() {
    unawaited(
      widget.settings.update(
        _starting.copyWith(
          sidebarVisible: _value.sidebarVisible,
          sidebarWidth: _value.sidebarWidth,
          appLock: _value.appLock,
          checkForUpdates: _value.checkForUpdates,
        ),
      ),
    );
    Navigator.of(context).pop();
  }
}
