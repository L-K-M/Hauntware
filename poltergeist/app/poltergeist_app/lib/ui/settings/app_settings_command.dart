import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../services/registered_command.dart';
import '../../services/settings_window/settings_window_link.dart';
import 'settings_screen.dart';

/// The registered id of the app Settings command (02 §8.1's
/// `app.settings` row).
const kAppSettingsCommandId = 'app.settings';

/// 02 §9's Settings row: ⌘, on macOS, Ctrl+, elsewhere. The File menu's
/// trailing group carries it beside Back up and sync… — on Windows and
/// Linux that group is where §9 puts Settings…, and macOS's app-menu
/// placement is platform chrome the registry does not render, so File
/// is the reachable path everywhere the menu bar exists.
///
/// It opens Settings on General through [open]: the Settings window on
/// desktop, the Settings route on phones and tablets.
RegisteredCommand buildAppSettingsCommand({
  required OpenSettings open,
  required bool Function() enabled,
}) {
  return RegisteredCommand(
    id: kAppSettingsCommandId,
    scope: CommandScope.app,
    label: (l10n) => l10n.settingsCommand,
    activators: (platform) => platform == TargetPlatform.macOS
        ? const [SingleActivator(LogicalKeyboardKey.comma, meta: true)]
        : const [SingleActivator(LogicalKeyboardKey.comma, control: true)],
    enabled: enabled,
    disabledReason: (l10n) => l10n.commandDisabledBusy,
    run: (context) => open(context, SettingsWindowTab.general),
    // 10 §8: the macOS app menu on Mac (AppKit convention), File's
    // last section elsewhere, after the tab section (group 5).
    menuPlacement: const CommandMenuPlacement(
      menu: AppMenuId.file,
      order: 170,
      group: 6,
      appMenuOnMac: true,
    ),
  );
}
