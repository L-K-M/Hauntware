import 'package:flutter/material.dart';

import '../../services/registered_command.dart';
import '../../services/settings_window/settings_window_link.dart';
import 'settings_screen.dart';

/// The registered id of the Settings → Backup entry command (D21).
const kOpenSettingsBackupCommandId = 'open-settings-backup';

/// Opens Settings on Sync, the Backup section's tab, through [open]: the
/// Settings window on desktop, the Settings route on phones and tablets.
/// No chord is bound (02 §8.3 binds ⌘,/Ctrl+, to the general
/// `app.settings` command), so §8.1's menu-or-shortcut invariant needs a
/// menu path: the Server menu, after the bookmark imports.
RegisteredCommand buildOpenSettingsBackupCommand({
  required OpenSettings open,
  required bool Function() enabled,
}) {
  return RegisteredCommand(
    id: kOpenSettingsBackupCommandId,
    scope: CommandScope.app,
    label: (l10n) => l10n.settingsBackupCommand,
    icon: Icons.backup_outlined,
    enabled: enabled,
    disabledReason: (l10n) => l10n.commandDisabledBusy,
    run: (context) => open(context, SettingsWindowTab.sync),
    menuPlacement: const CommandMenuPlacement(
      menu: AppMenuId.server,
      order: 45,
      group: 2,
    ),
  );
}
