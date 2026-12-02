// Settings → Editing's registry-backed sections (06 §8): Default editor
// and External editors, between the Double-click action row and Preview &
// downloads. `Open With ▸ Configure Editors…` opens Settings on this tab.
import 'package:flutter/material.dart';
import 'package:ghost_editors/ghost_editors.dart'
    show GhostEditorsSettingsSection, GhostEditorsStrings;

import '../../l10n/app_localizations.dart';
import '../../services/application_error_reporter.dart';
import '../../services/settings_models.dart';
import '../../services/external_file_opener.dart';
import '../top_toast.dart';

/// The §8 registry-backed sections, shared with Séance through
/// ghost_editors: the Default-editor dropdown, the External-editors list
/// with its row actions and the per-extension defaults. Every mutation
/// goes through the controller's persist-first discipline (06 §8's
/// immediate-persist model), so a failed settings write restores the
/// pre-mutation registry and the surfaced error.
final class EditorsSettingsSection extends StatelessWidget {
  const EditorsSettingsSection({
    super.key,
    required this.controller,
    this.opener = const ExternalFileOpener(),
    this.picker,
  });

  final EditorRegistryModel controller;
  final ExternalFileOpener opener;

  /// `Add Editor…`'s picker, when it is not [opener]'s: the Settings
  /// window has no plugins or runner channels of its own, so it asks the
  /// app to show the platform's picker.
  final EditorPicker? picker;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GhostEditorsSettingsSection(
      model: controller,
      picker: picker ?? opener.pickEditor,
      strings: GhostEditorsStrings(
        defaultLabel: l10n.editorDefaultLabel,
        builtInOption: l10n.editorBuiltInOption,
        systemDefaultOption: l10n.editorSystemDefaultOption,
        otherPlatformName: l10n.editorNameOtherPlatform,
        listLabel: l10n.editorListLabel,
        emptyState: l10n.editorEmptyState,
        desktopOnly: l10n.editorDesktopOnly,
        addLabel: l10n.editorAddLabel,
        pickDialogTitle: l10n.editorPickDialogTitle,
        addTitle: l10n.editorAddTitle,
        editTitle: l10n.editorEditTitle,
        editLabel: l10n.editorEditLabel,
        removeLabel: l10n.editorRemoveLabel,
        removeTitle: l10n.editorRemoveTitle,
        removeBody: l10n.editorRemoveBody,
        removeDefaultBody: l10n.editorRemoveDefaultBody,
        nameFieldLabel: l10n.editorNameFieldLabel,
        extensionsFieldLabel: l10n.editorExtensionsFieldLabel,
        extensionsFieldHint: l10n.editorExtensionsFieldHint,
        extensionsFieldHelper: l10n.editorExtensionsFieldHelper,
        cancel: l10n.editorDialogCancel,
        save: l10n.editorDialogSave,
        bindingsLabel: l10n.editorBindingsLabel,
        bindingsEmpty: l10n.editorBindingsEmpty,
        bindingAddLabel: l10n.editorBindingAddLabel,
        bindingAddTitle: l10n.editorBindingAddTitle,
        bindingExtensionLabel: l10n.editorBindingExtensionLabel,
        bindingExtensionHint: l10n.editorBindingExtensionHint,
        bindingEditorLabel: l10n.editorBindingEditorLabel,
        bindingExtensionInvalid: l10n.editorBindingExtensionInvalid,
        bindingEditorRejects: l10n.editorBindingEditorRejects,
      ),
      onError: (context, error, stackTrace) {
        ApplicationErrorReporter().report(error, stackTrace);
        showTopToastIn(context, message: error.toString());
      },
    );
  }
}
