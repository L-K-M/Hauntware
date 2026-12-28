# Changelog

## 1.10.0 (2026-12-28)

- **An `.rpm` for Fedora and openSUSE.** Releases include one with the
  same files as the `.deb`.

- **The Flatpak starts.** It quit at launch with "Failed to register",
  because it used an id that its sandbox does not allow. Show in Folder
  selects the file there, instead of only opening its folder.

- **Sign out of sync.** Settings › Sync shows the account this device
  is signed in to, with a Sign out button, as Poltergeist and
  Klabautermann do. Signing out forgets the account and its session on
  this device only. Your servers, snippets and saved passwords stay, and
  so does everything the account holds; sign in again to resume. If
  changes made here may not have reached the server, Séance says so
  before you confirm. The settings gear's tooltip now reads Settings,
  as in the sibling apps.

- **The Assistant follows the active tab.** It shows the conversation of
  the terminal you are in, or of the terminal an editor tab belongs to,
  and no longer has a picker of its own. Each terminal keeps its draft
  and history, and General is there when no terminal is active. A
  command from a reply is no longer inserted once you have moved to
  another terminal.

## 1.9.1 to 1.9.5 (2026-10-17 to 2026-12-02)

- **Return quits from the quit confirmation.** When Séance asks before
  quitting with unsaved files or active sessions, Return now chooses
  Quit, the default button, instead of Cancel. Like clicking Quit, it
  discards unsaved changes; press Escape to cancel, or choose Save All
  to keep them.

- **Link reviews work like Poltergeist's.** When `seance://connect`
  links wait behind a review, the review lists all of them, and you open
  the hidden ones before Discard waiting links is available. Discard
  drops only the links it listed. The buttons wait a moment before they
  respond, and clicking outside the review no longer cancels it. A link
  opened again while its review is showing joins that review instead of
  waiting for a second one, and the review says how many times the link
  was opened.

- **Save as works on iOS.** Download / Save as… in the Files pane
  saves a remote file through the iOS document picker instead of
  failing. The picker needs the whole file in memory, so files over
  100 MB are refused there; use Share… and choose Save to Files for
  those.

- **A damaged vault key stops Séance.** If the system credential store
  holds a vault master key that is not a valid 32-byte key while you
  have an encrypted vault, Séance stops at startup and leaves the entry
  as it is, instead of using it or offering a Retry that cannot help.
  Restore the matching key from a backup of your system credential
  store.

- **Per-extension default editors.** Settings › Files can open an
  extension in its own editor, such as `.md` files in an external
  Markdown app, ahead of the default editor. Your current default editor
  stays the default for every other extension, and existing editor
  settings carry over unchanged. The registry and its Settings section
  are now shared with Poltergeist (`ghost_editors`).

- Settings and sync data files use the shared atomic writer and write
  through symbolic links, and local store operations share one queue so
  a failed save does not poison the next one.

- Sync server release archives hold `bin/seance_sync_server`, `lib/`
  with the bundled SQLite 3.54.1, `LICENSE` and the notices, instead of
  one `seance-sync` executable. Keep `bin/` and `lib/` together when you
  install from an archive: the executable loads SQLite from `../lib`, so
  the host needs no `libsqlite3`. The Docker image no longer installs
  `libsqlite3-0` and keeps its `seance-sync` entrypoint. The server now
  uses package:sqlite3 3.x and is built with `dart build cli`.
- Sync server: a current client's push to an account at its storage
  quota is answered per record. Edits and deletions of records the
  account holds are stored, and only records that would grow the
  account past its quota are refused. Older clients still get the
  whole-push refusal. `PUT /v1/records` accepts `"refusalScope":
  "record"`, and the response then lists `refused` records; the server
  README describes the format.
- When the sync account is full, edits to synced records still sync,
  and new records stay on this device with the status "N records wait
  for space on the sync server" until the account has room, for example
  after you delete something. Against an older sync server nothing
  changes.
- Sync server: deleted records no longer count toward the per-account
  record quota (they still count toward the byte quota), so deleting
  frees room and an account filled by deletions accepts new records
  again.
- Inbox statuses older than the 30-day retention are removed from the
  sync server, so handled proposals no longer fill the account's record
  quota over time.
- Sync server: `SEANCE_TRUSTED_PROXIES` accepts CIDR networks such as
  `172.16.0.0/12`, an invalid entry or `/0` stops the server at startup,
  and the README has a reverse-proxy section, so clients behind a proxy
  no longer share one login rate-limit allowance once it is set. The
  README also says what a leaked database exposes (offline password
  guessing) and recommends an encryption passphrase that differs from
  the account password.
- Sync server: the container image has a `/readyz` HEALTHCHECK, so a
  plain `docker run` reports a wedged server as unhealthy, and it builds
  from digest-pinned Dart and Debian base images.
- Large sync pages and pushes on slow connections no longer time out
  after 30 seconds while data is still moving. A transfer fails after 30
  seconds without progress, or after 10 minutes in total.
- A multi-line paste from the phone keyboard's clipboard takes the same
  paste checks as a menu paste: control characters are removed, and a
  risky multi-line paste asks first. A multi-line paste also asks first
  whenever the shell has bracketed paste off, since each line would
  otherwise run as it arrives.
- A terminal hyperlink whose text does not show its address opens only
  after a review that shows its host and full URL, with Cancel as the
  default, so Enter declines it. A link whose text is its own address
  opens directly, and a link no longer opens from the blank cells around
  it.
- The on-screen Ctrl key is no longer used up or misapplied by a paste, a
  mouse report or a hardware arrow key. The Files and Git panes ignore
  directory reports from a nested SSH session on another host, keep `?`
  or `#` in a reported path, and Open terminal here works with iTerm2's
  shell integration. A session ends when the far end refuses input
  instead of hanging.
- On Windows, deep-link registration works for an install path up to
  Windows' 32,767-character limit, and Show in Explorer selects the item
  instead of opening its folder. When showing an item falls back to
  opening a folder, that folder is the item's parent.
- The built-in editor saves a UTF-16 file back as UTF-16 and a file
  whose lines end in a lone CR with CR, and its status line shows the
  encoding. Undo history keeps changes instead of whole copies of the
  document, at most 16 MiB per document.
- A damaged vault is moved aside as `vault.json.corrupt-<time>`, so an
  earlier damaged copy is no longer overwritten. Séance's vault store is
  now the shared one in seance_core.

- The Linux package build uses the suite's shared packager and fails early
  with a clear message when `objdump` is missing, instead of partway through.
  The built `.deb` and AppImage are unchanged.
- Deleting a saved server retracts its credential from your sync account
  as well as from this device, unless another server still uses it, so a
  new device no longer picks up the password or key of a server that is
  gone, as with Poltergeist's and Klabautermann's deletes. Other servers'
  credentials are unchanged. If the keychain is locked, the retraction
  waits and runs later.
- A snippet, deletion, Command inbox app or status, or setting that
  could not be saved no longer rides along with a later, unrelated save:
  Séance keeps what is on disk, as it already did for servers. The
  update-check and command-suggestion switches go back when their save
  fails.
- Pasting into the terminal strips control characters first, so a
  clipboard holding `ESC[201~` can no longer end bracketed paste early
  and run the rest as typed. Pasting several lines that look dangerous
  asks first, as Klabautermann's container shell does: Paste all, First
  line only or Cancel. A single line still pastes at once, and runs only
  when you press Enter.
- The built-in editor and the font picker draw one scrollbar on macOS,
  Windows and Linux; they drew two side by side.
- The Files pane takes Home, End, Page Up and Page Down; Command+Up
  (Alt+Up or Backspace elsewhere) opens the parent folder and
  Command+Down opens the item. An empty folder keeps the keyboard, the
  phone and tablet listing takes a hardware keyboard too, and the
  Keyboard shortcuts list names the file keys.
- Import SSH config reads repeated settings as ssh does: the first
  `HostName`, `User`, `Port` or `IdentityFile` in a block wins, where
  the last one did. `IdentityFile none` signs in through the agent
  instead of naming a key file called "none", and `HostName %h.example`
  becomes the host's own name with that domain.
- An encrypted SSH key with a missing or wrong passphrase offers Enter
  passphrase on the connection error, including when the key belongs to
  a jump host. A wrong answer asks again. Use the answer for one attempt
  without writing it to the vault, or choose Save in vault to keep it in
  the key's own passphrase slot. Referenced key files stay referenced.
- The window has the same layout on Linux, Windows, macOS and tablets: a
  header with the server's name, Generate command and buttons that hide
  the server list (the sidebar) and the side panel (the inspector), as a
  Mac app's do. ⌃⌘S and ⌥⌘I, or Ctrl+Alt+S and Ctrl+Alt+I, toggle them,
  and ⌥⌘1 to ⌥⌘5, or Ctrl+Alt+1 to Ctrl+Alt+5, open Files, Context,
  Git, Snippets and the Assistant. The window remembers all three.
- Linux, Windows and phones get a ☰ menu in the header and the phone
  home's app bar, with the app's commands as File, Edit, View, Terminal
  and Help submenus, each row showing its chord. macOS keeps its native
  menu and hides the ☰.
- Check for Updates… is in the application menu on macOS and in Help
  everywhere else, and in the command palette. It runs even when the
  launch check is off; when no newer version is found it says so without
  claiming you are up to date.
- On macOS, the Edit menu works while a built-in editor tab is focused:
  File ▸ Save (⌘S) saves the file, as Ctrl+S does, and Edit ▸ Find… (⌘F)
  opens the editor's find bar.
- Undo and Redo name the change they would take ("Undo Pin to top") and
  are dimmed when there is nothing to take back, in the ☰ Edit menu and,
  on macOS, in Edit.
- Help ▸ Keyboard Shortcuts (⌘/ or Ctrl+/) opens the shortcut list, which
  names the new chords.
- The command palette (⇧⌘P or Ctrl+Shift+P, View ▸ Command Palette…)
  lists the app's commands with their menu paths and chords, and runs the
  one you pick.
- About Séance is in Help on Linux, Windows and phones, with the version
  and licenses; macOS keeps its application menu's About.
- Undo works outside text fields: ⌘Z, or Ctrl+Z outside the terminal,
  takes back snippet changes and server pins and duplicates, and a
  notice says what it undid. Deleting a snippet no longer asks first;
  its notice offers Undo.
- Closing an editor tab with unsaved text asks Save, Don't save or
  Cancel, and Save saves as Ctrl+S does. Closing a terminal tab while a
  command runs in it asks first.
- The editor's close dialog comes from the shared Ghost UI package, as in
  Planchette and Poltergeist.
- Quitting with unsaved editors offers Save All beside Cancel and Quit. It
  writes every dirty editor, and a failed save or upload keeps the window
  open.
- Deleting a server asks its dirty editors to save or discard first, as
  closing their tabs does; a declined editor cancels the delete.
- The snippet editor's Save waits for a title and a command, Return in
  the title saves, ⌘Return or Ctrl+Return saves from the command, and
  saving an unchanged snippet writes nothing.
- The background keep-alive (the "Session keep-alive" notification that
  keeps SSH sessions alive while Séance is in the background) now comes
  from the shared ghost_keepalive plugin it shares with Poltergeist.
  Its notification, channel and behavior are unchanged.
- On the desktop, Import SSH config picks the file, starting in
  `~/.ssh`, instead of asking for its text. The terminal's menu has
  Clear scrollback.
- On macOS, file panels (uploads, downloads, the SSH config import) open
  again: file_picker refused them in the unsandboxed app.
- A new **Context** tab in the side panel, between Files and Git,
  collects the links and file paths a session prints, newest first,
  like kitty's hints and macOS data detectors. Tap a link to open it in
  the browser. Tap a path from a server to show it in Files, or a path
  from a local shell to show it in Finder or the file manager; its menu
  also opens it, unless it is a program. Any item can be copied or
  inserted at the prompt as one quoted word, never with Enter. Relative
  paths resolve against the shell's directory when they are printed.
  Only finished lines on the main screen are read, so a full-screen
  program, a half-typed path or a prompt's own directory adds nothing.
  The stack keeps the last 50 items and is not saved.
- Resizing the window no longer scrambles or loses the terminal's rows
  once its scrollback is full or after `clear` empties it, and a round
  trip through a one-column window keeps the text whole. Erasing to the
  start of a line (`ESC[1K`) at its first column no longer drops the
  rest of the output.
- The Context tab reads framework route folders such as
  `app/blog/[slug]/page.tsx` and `app/(marketing)/about/page.tsx` as one
  path, and leaves out a mount's container side in Compose and
  Kubernetes YAML (`target:`, `mountPath:`) and in `docker inspect`
  (`"Destination":`).
- In the Context tab, Open in Browser on a link a server printed about
  itself (`http://localhost:3000/`, `http://0.0.0.0:8000/`) opens it
  through a tunnel to that server, as `ssh -L` would, on the same port
  here when it is free (a port below 1024 always gets another, which the
  tab names). The tunnel listens only on this device and closes with the
  session.
- The Git pane and the terminal's tab now follow a TrueNAS shell, or
  any Linux shell that reports no directory, as Files already did: all
  three share one read of the shell's directory, and trust it over a
  title, so a nested shell such as `sudo -i` needs OSC 7 for them too.
  The bash and zsh setup in SHELL_INTEGRATION.md now reports the
  directory itself (OSC 7), which also works on servers without
  `/proc`. The zsh setup no longer fails at every prompt with
  "read-only variable: status".
- **Follow terminal directory** in the Files pane now works on TrueNAS
  and other Linux servers whose shell reports no directory. TrueNAS's
  zsh sends neither OSC 7 nor a title, so the pane stayed at home. Files
  now reads the shell's directory from `/proc` over a separate channel
  after each Enter, without typing into the shell, and trusts it over a
  title, which a `docker exec` or ssh session can leave behind. A nested
  shell such as `sudo -i` or tmux still needs OSC 7.
- The side panel's tabs now read Files, Git, Snippets and Assistant,
  and Files opens first. The line under them continues the one under
  the terminal's tabs, and the server list's filter field is as tall as
  the tabs and level with them.
- Séance can open a terminal from a `seance://connect` link sent by
  Poltergeist or Klabautermann. A link names one of your saved servers
  and, optionally, a folder to start in; Séance never creates a server
  from a link, and a link with any other parameter, a command included,
  is refused whole. Every link is reviewed first: the review shows the
  server as you saved it, the starting folder with hidden characters
  removed, and Connect or Cancel. With a folder, Séance opens a new tab
  and types the `cd` at the first prompt without pressing Enter, which
  needs shell integration; otherwise it says so and offers to copy the
  path. Up to 16 links wait behind the one under review, and the review
  says how many more were ignored.
- On Linux and Windows, Séance now runs once: opening it again, or
  opening a `seance://` link, raises the window that is already open
  instead of starting a second Séance over the same settings and
  vault. Every platform opens `seance://` links.
- A double-click in the Files pane opens its row even while the machine
  is busy. The pane timed the two presses against the wall clock as it
  handled them, so a stalled moment in between lost the double-click and
  left you with two single clicks; it now times the presses themselves.
- Text printed after Claude Code exits is no longer underlined. The
  terminal read keyboard-mode requests and other sequences it does not
  support as text styles, scrolling or cursor moves; it now ignores them.
- On macOS and iPadOS, Cmd-clicking a link in the terminal opens it
  even while tmux or a full-screen program reports mouse clicks. Before,
  such a program received every click, so links there showed no hand
  cursor and Cmd-click did nothing.
- Séance recognises the settings Klabautermann will sync to the same
  account and leaves them alone: it never applies, rewrites or deletes
  them, and names one as a "Klabautermann setting" if the server ever
  refuses it as too large.
- A host key pulled through sync no longer replaces a different key
  this device already trusts for the same address. Sync keeps your key,
  and Settings ▸ Sync shows both fingerprints with **Keep this device's
  key** and **Trust the new key**. Keeping yours stops that key being
  raised again; a different one is still raised. Before, the pulled key
  replaced yours silently, so a forged sync record could change which
  key every device trusted (#56).
- Terminal and editor font pickers now offer 23 bundled families with
  search and larger previews. The terminal sample uses the session's
  colours and text size. Ligatures default to on, including Monaspace,
  Geist Mono and Intel One Mono's coding features, and can be disabled.
- The terminal's text size, font, ligatures and Colors choice moved from
  Settings ▸ General to Settings ▸ Appearance, beside the terminal
  colours. The preview there now draws in the terminal's own font, size
  and ligatures, and shows whichever colours the terminal uses. Before,
  it used the code font and appeared only with the theme's terminal
  colours on.
- On Android, the update banner offers Update instead of View release,
  with the download size. Séance downloads the release APK, shows its
  progress with Cancel, discards it unless its size and SHA-256 match
  the release, and opens Android's installer. If you back out of the
  installer, Install reopens it without downloading again. Nothing
  downloads until you tap Update.
- On Android and iOS, selecting terminal text with a long-press or a
  double-tap shows Copy, Paste and Select all above the selection.
  Before, touch selections could not be copied.
- When a server requires an SSH algorithm Séance does not support,
  offers only ones Séance refuses as insecure, or drops the connection
  during a finite-field Diffie-Hellman key exchange, the connection error
  now says which, instead of showing the raw handshake error. For the
  last, it suggests enabling curve25519-sha256 or an ecdh-sha2 key
  exchange on the server.
- When a server rejects your key or your ssh-agent keys, the connection
  error no longer names Séance: it says "The offered key" or "The offered
  ssh-agent keys" where it said "The key Séance offered" or "The
  ssh-agent keys Séance offered". The advice after it is unchanged.
- Settings › General › Built-in editor has a font field with the same
  picker as the terminal's, and a Ligatures switch. Editor tabs draw in
  JetBrains Mono with ligatures unless you choose otherwise.
- Fixed-width text, such as host key fingerprints, private keys, paths,
  commands and the keyboard bar's keys, draws in JetBrains Mono on
  macOS, iOS and Windows. It used to fall back to the proportional
  system font there. The connection log uses JetBrains Mono too, instead
  of Menlo or Consolas, and the grep cheat sheet in the editor's find
  bar uses the document's font.
- The terminal draws ligatures: `->`, `=>`, `!=` and the like appear
  as single symbols in fonts that have them, such as the included
  Iosevka Term, JetBrains Mono, Fira Code and Maple Mono. Settings ›
  General › Terminal › Ligatures turns them off. Characters stay on
  the grid; a font whose letters differ in width is drawn one cell at
  a time as before.
- The terminal draws in Iosevka Term, which ships with Séance, unless
  you chose a font. It is narrower than the fonts used before, so a
  window fits more columns at the same size. The font button beside the
  terminal font field lists the fonts Séance includes, also on
  iPhone, iPad and Android, above the installed ones on desktop. An
  installed font with the same name as an included one is not listed:
  the name always selects the included copy.
- Import SSH config adds a server for every name on a `Host` line:
  `Host web db` imports `web` and `db` with the block's settings, where
  only `web` was imported before. Wildcard and `!` patterns are still not
  imported, and `Include` is still not followed.
- Import SSH config skips a host whose `Port` is not a number from 1 to
  65535 or `ssh`, `http` or `https`, such as `22a`, `0x16`, `0` or
  `65536`, and the message after the import counts it as an unsupported
  Port. Such a host used to be imported with port 22 or an impossible
  port. `Port ssh`, `http` and `https` read as 22, 80 and 443.
- Import SSH config reads lines as ssh does. `HostName = example.com`
  imports `example.com`, not `= example.com`. Single and double quotes
  and backslash escapes are removed, and a `#` inside quotes or inside a
  value no longer cuts the value short. A directive with no value, such
  as `HostName=`, counts as absent instead of importing an empty host.
- Assistant: the danger check looks at one command at a time, in
  suggested commands and in Command inbox scripts. A flag or path in the
  next command no longer raises a warning, so
  `systemctl stop nginx; ssh host` is not flagged. A command continued
  over lines with a trailing backslash is checked as one, so `userdel \`
  followed by `-r deploy` on the next line is marked critical.
- Assistant: the danger check also catches Docker commands with global
  options such as `--context prod`, `docker volume remove`,
  `systemctl` with options before the verb, `service ssh stop`,
  `nft flush table` and `nft flush chain`, and `kill -9 -1`, which
  signals every process. `deluser --remove-home` and
  `--remove-all-files` are marked critical like `userdel -r`, and
  `deluser NAME` asks you to review it like `userdel`. `sshfs` and
  `ssh-agent` units, `kill --signal 1 42`, `kill --list 1` and
  `kill -0 1` are no longer flagged.
- Assistant: the danger check on suggested commands and Command inbox
  scripts covers Docker, systemd, cron, firewall and user commands.
  `docker system prune` with `--all` or `--volumes`,
  `docker volume prune`, `docker compose down -v` and `userdel -r` are
  marked critical. `docker volume rm`, stopping, disabling or masking
  the SSH server, `crontab -r`, `ufw reset`, `ufw disable`,
  `nft flush ruleset`, `userdel` and a `kill` aimed at PID 1 ask you to
  review them before running.
- SSH: Séance now uses dartssh2 4.1.0 (was 3.0.2). Servers that offer
  only chacha20-poly1305 connect; servers that require post-quantum
  ML-KEM key exchange still cannot. Strict key exchange, the Terrapin
  countermeasure, is negotiated with servers that offer it. If a server's
  host key changes during a rekey, the connection ends instead of
  carrying on.
- SSH: on Android, the key exchange no longer takes long enough for the
  server to time it out and drop the connection before login. An SSH
  channel no longer stalls for good when data arrives before Séance
  starts reading it, and a request on a connection that drops fails
  instead of waiting forever.
- SSH: other servers negotiate the same cipher and host key as before, so
  transfer speed and pinned host keys are unchanged. Servers that offer
  only SHA-1 key exchange, `ssh-rsa` host keys or AES-CBC ciphers keep
  connecting; Séance uses those only when a server offers nothing newer.
  Servers that offer only `diffie-hellman-group1-sha1`, `hmac-md5` or
  truncated `hmac-sha2-*-96` MACs no longer connect.
- Secrets: Settings > General offers device authentication on Android,
  iOS, macOS and Windows, off by default. Biometrics or your device
  passcode protect saved-secret reads on launch and after 5 minutes in
  the background. Enabling and disabling both require authentication.
  Cancellation leaves saved data untouched and can be retried; existing
  SSH sessions stay connected and keep credentials already in memory.
- Secrets: a tab that needs a credential saved on another device asks for
  the password or private key right there (or switches the server to the
  SSH agent) and connects. Saving the first password or key on a device
  without a recovery code offers to set one up; "Not now" is remembered,
  and Settings > Sync > Recovery still offers it.
- Secrets: Settings > Sync > Recovery sets up a recovery code, exports
  this device's saved passwords and keys to an encrypted file, and
  restores such a file on any device with the code. Séance shows the
  code once and cannot show it again. A restore keeps the credentials a
  device already has unless you choose the export's, and changes nothing
  if the code is wrong or the file was altered. The export covers the
  vault only: files opened over SFTP keep their local copies, which it
  does not include or encrypt.
- Servers: a server saved on another device without its password or key
  no longer tries to connect with an empty one and fail with a
  misleading login error. Its tab says the credential is required on
  this device and offers to edit the server, where you can enter it or
  switch to the SSH agent. Test Connection says the same.
- Servers: editing a server keeps the start folder Poltergeist set for
  it, so a save in Séance no longer clears it on every device.
- Built-in editor: mistakes in common config files are underlined as
  you type: JSON that doesn't parse, a key set twice in a `.env`, JSON,
  YAML or TOML file, broken XML tags, and leftover merge-conflict
  markers. The status bar counts them and describes the one on the
  caret's line; tap it or press F8 to go to the next one, Shift+F8 for
  the previous.
- Files: remote app packages and installers (`.msix`, `.appx`, their
  bundles, `.appinstaller`, `.appref-ms`, `.vsto`, `.ppkg`) on Windows,
  preference panes, screen savers and Automator actions on a Mac, and
  `.deb` and `.rpm` packages on Linux join the files Séance won't hand
  to the system's default app, which would install and run them.
- Files: files Séance downloads, the local copies it opens and the ones
  you Download or Save as, are marked as downloaded from the internet
  (Mark-of-the-Web on Windows, quarantine on macOS), so the system warns
  before running one. Local copies on a Mac are now readable only by
  you, as on Linux, and stay that way after Séance refreshes them.
- Files: a double-click with nothing selected opens the item under the
  pointer. The selection count, Download and Clear moved from above the
  list to the footer, so the first click no longer moves the rows. The
  filter field's text lines up with its icons.
- Local shell: the last lines a shell prints as it exits, such as the
  error from a command that failed to start, are no longer sometimes
  lost.
- Files: double-clicking a file over 100 MiB asks before downloading it,
  so a stray click no longer starts a multi-gigabyte download. Reopening
  a local copy asks too when the server's version that would download is
  that large. Open with still downloads without asking.
- Files: a remote file that the system would run as a program, such as
  `.exe` or `.js` on Windows, `.command` on macOS or `.desktop` on Linux,
  is no longer handed to the system's default app; Séance says so
  instead. Open with and an editor of your choice still opens it.
- A server's colour runs along the top of the terminal's tab strip,
  above the tabs, where Poltergeist marks its active pane. Under the
  tabs, the terminal's first line could be drawn over it.
- The open tab joins the terminal or file below it: the line along the
  bottom of the tab strip no longer runs under it.
- Terminal text stays inside the terminal. With scrollback, the partly
  hidden top line was drawn over the tab strip above it.
- On a phone in landscape, terminal text stays clear of the notch and of
  a side navigation bar, and taps, selections and links land on the text
  you touch. They used to land several columns to its left.
- On a phone or tablet, the terminal no longer holds rows back above its
  status bar for the home indicator or navigation bar while the keyboard
  is down. On a tablet in the wide layout, the tabs sit below the system
  status bar instead of under it, and the terminal starts right below
  them.
- Files: double-clicking a file opens it in the built-in editor, in a new
  tab beside your terminals. The built-in editor is now the default editor
  on desktop too, where files used to open in the system's default app.
  On desktop, files it can't open, such as images or text over 4 MB,
  still open in the system's default app. To open every file there,
  choose System default under Settings > Files > Default editor. A
  desktop editor you added and made the default stays the default;
  files it does not accept are handled as above.
- Settings > About shows the running build's version, and the
  open-source licenses page names it under the app name.
- The built-in editor zooms: ⌘ or Ctrl with +, − and 0 in an editor tab,
  or the editor text size slider in Settings. Every editor tab resizes
  at once, and the size stays on this device.
- Password, passphrase, private-key and API key fields, in the server
  editor, the assistant settings, sync sign-in, recovery codes and the
  connection prompts, turn off autocorrect, suggestions and keyboard
  learning, so your keyboard does not learn or offer your secrets.
- A key passphrase you type to sign in to a server is no longer kept in
  memory for as long as the connection stays open.
- On Windows, the app's file properties name the Unlicense, and a font
  installed or removed while a window closes no longer crashes Séance.
- Undo on a deleted snippet's notice says "Delete snippet undone", as
  Ctrl+Z does, and a snippet saved from a suggestion can be undone like
  one saved from the editor.
- The command generator opens once: choosing it again from the menu or
  its shortcut while it is open does nothing.
- Return confirms the recovery code check, the restore code, a Command
  inbox app's name and a file's permissions, as their buttons do, and
  moves through a snippet's placeholders, inserting from the last.
- Return in the last field of the sync sign-in or registration form
  logs in or registers, as its button does.
- Importing an SSH config now reads it as ssh does (`Host *` and
  top-level defaults, later matching blocks, known `Match` criteria, ssh
  quoting) for every host ssh's result is certain for; hosts that depend
  on something the importer cannot evaluate (`Include`, `Match exec`,
  tokens) are imported as before.

## 1.9.0 (2026-10-04)

- Built-in editor: the shared Planchette editor brings its text tools. A
  header button opens the tool browser (Repeat and Recent, seven groups,
  a keyword filter); tools run from an options bar or at their defaults,
  each behind a one-line result notice and its own undo step. The find
  bar gains Keep and Delete Lines Matching, Extract Matches, Find in
  Selection, regular-expression hints, a replacement preview and a
  session search history. The buffer keeps line endings exactly as the
  file has them, and files save with the same bytes as before.
- Terminal and editor tabs look like Poltergeist's pane tabs and
  Planchette's document tabs. The tabs are flat on the header's colour,
  with a hairline after each, and the open tab takes the pane's colour
  and a bold label, without the coloured underline. Other
  tabs' labels are dimmed, and a tab under the pointer is filled. A
  tab's close button shows on hover, on keyboard focus and on the open
  tab, and an unsaved file's dot stays in its place. Screen readers can
  still close any tab.
- On a Mac, ⌘W and ⇧⌘W close the Settings window when it is in front.
  ⌘W used to close a terminal tab in the window behind it and leave
  Settings open.
- The side panel's tabs look like Poltergeist's inspector tabs: a
  centred row of icons in their colours, each named by its tooltip,
  with the open tab's icon filled on a tint of its colour. They replace
  the icons over labels and the coloured underline.
- Command inbox: a bot or script can propose commands for your servers,
  and you decide whether to run them. Connect it under Settings > Inbox;
  it gets a pairing string to use with your sync server, which lets it
  add proposals and nothing else. A banner above the server list says
  when proposals are waiting. Each one shows the server it is for, why,
  the whole script (invisible and control characters shown as
  `<U+…>`) and the danger checker's warnings per line. Stage uploads the
  script to `~/.seance/inbox/` on that server and puts the one line that
  runs it in the prompt; nothing runs until you press Enter. Proposals
  are encrypted with a key only the app and your vault hold, so the sync
  server can neither read nor forge them. Handled proposals stop showing
  on your other devices, and two devices cannot both stage one. The
  sync server documents the format at `/llms.txt` and serves a reference
  client, `/v1/inbox/seance-propose.py`. The sync server needs updating
  for this.
- Built-in editor: the shared Planchette editor brings Tab and Shift+Tab
  to indent and outdent (Enter keeps the indentation, learned from each
  file), line commands (duplicate, move, delete and join lines), Toggle
  Comment, Go to Matching Bracket, Go to Line (click the caret position
  in the status bar, or Cmd+L on macOS and Ctrl+G elsewhere), whole-word
  and regular-expression search, and highlighting for Go, diffs and
  more. The status bar also shows the selection's size, the indentation
  and the language, and says when a file is too large to highlight.
- The lines between the server list, the terminal and the side panel
  now meet the lines across them. The header's bottom edge, the tab
  bar and the panes' bottom borders used to stop a few pixels short of
  the vertical dividers. The dividers are still as easy to grab, and
  the terminal is 18 pixels wider.
- On macOS the window no longer has a separate title bar. The traffic
  lights sit over the server list, and a header across the terminal and
  side panel shows the server you are on (name and `user@host`) with
  Generate command beside it, the way Poltergeist's window looks. Drag
  the header's empty space to move the window; double-click it to zoom.
  In full screen the header stays and the title bar slides in with the
  menu bar. Linux and Windows keep their title bars.
- Themes: Settings has an Appearance tab. Pick one of ten themes
  (Séance, Graphite, Paper, Newsprint, Solarized, Midnight, Terminal,
  Vapor, Bubblegum, High contrast) as a starting point, then change any
  colour, the status colours, the terminal's colours, the interface font
  and how round the corners are; the app repaints as you go. Colours left
  on Automatic follow light or dark as you choose. Copy theme and Paste
  theme carry a theme between devices; themes do not sync. The app starts
  in Terminal, green on black; pick Séance for the violet look it had
  before themes.
- On phones and tablets, the server filter field is full height again
  instead of a thin strip above an empty gap, and compact server rows
  are 40 dp instead of 48.
- Sync: a snippet or server too large for the sync server no longer cuts
  this device off from your other devices. Their edits and deletions
  still arrive, and the sync status names the record that stays behind,
  so you know what to make smaller.
- Tabs switch in place. Settings, the side panel and the server mark
  picker showed the new tab by scrolling the content sideways to it, and
  a sideways swipe or trackpad scroll flipped between tabs. The new tab
  now simply appears, a swipe no longer changes tabs, and each tab keeps
  what you left in it: a half-typed message, a search, the scroll
  position.
- Settings opens in a window of its own on macOS, Linux and Windows,
  instead of covering the app. Choosing Settings again (⌘, or Ctrl+,, the
  gear, "Sync off") brings it forward on that tab; closing it keeps the
  app as it was. Phones and tablets keep the full-screen Settings. A
  change on General or Files that cannot be saved now says so.
- Colour that means something, shared with Poltergeist: each colour
  names one kind of thing in both apps, so you find things by colour
  before you read them. The side panel's tabs are the Assistant purple,
  Snippets teal, Files blue and Git orange, each icon above its label,
  with the underline in the open tab's colour. Files shows folders
  blue, code orange, images pink, audio and video purple, archives
  brown and PDFs red, and a finished transfer is green, a failed one
  red. Git's Stage is green and Discard red. The assistant's sparkle and
  the command wand are purple, and Settings' tabs are coloured too.
- Server list: rebuilt on the sidebar Séance now shares with Poltergeist.
  On desktop the list is a rail with no app bar: PINNED, then SERVERS with
  groups as nested disclosure rows (folds persist), rows with the server's
  mark and one status dot (green connected, amber connecting, red failed,
  a hollow ring for what the probe saw), a filter at five servers or on
  ⌥⌘F (Ctrl+Alt+F elsewhere), and a bottom bar with a "+" menu (New
  server, Import SSH config), the sync status (a click on "Sync failed"
  retries), the density switch and Settings. Right-click, Shift+F10 or
  the Menu key open a row's verbs; ⌘- or Ctrl-click opens another tab. On
  a phone the list is the home screen with a "⋮" and long-press for the
  same verbs, and a "+" button; back to the list keeps the filter and
  scroll position. The sidebar kit is ported from Poltergeist.
- Server list: the two views are back, on the desktop rail, on tablets
  and on the phone home. Comfortable, the default (and what an existing
  install's stored choice already says), draws two lines under the 32 px
  badge: the address, led by the state when a session is connecting,
  failed or blocked or the host is unreachable ("Connection failed ·
  deploy@host"). The server's colour runs down the row's edge again, a
  connected server's badge wears its green ring, the "⋮" is in view, and
  group counts, chevrons and SERVERS' "+" show at rest. Compact keeps the
  one-line rail. Switch with the control in the rail's bottom bar or the
  phone home's app bar, or on macOS with View ▸ Use Compact Sidebar Rows
  (Use Comfortable Sidebar Rows). Also: a folded group, or a filter, that
  hides a connected server shows its dot on the header, and a screen
  reader hears it with the header ("Connected server hidden"); a filter
  that hides a whole section keeps its header for that, as Poltergeist's
  does; a changed host key you declined marks the row blocked rather
  than failed (a key-exchange signature that fails on an unchanged key
  is an ordinary failure, not a block); the filter's count says "↵ opens
  the first" again; the long-press sheet shows the row's second line
  under its name; and the filter chord no longer latches the field open
  on an empty list.
- Sync server: registration, prelogin and login read at most 16 KiB of
  request body, so a client that has not signed in can no longer make the
  server buffer megabytes per request, and every body is buffered more
  compactly. New usernames must be 1 to 256 bytes with no control
  characters (accounts created before still sign in), a username that is
  not a string is a 400 instead of a server error, and registration checks
  the verifier and salt lengths every client sends.
- Android: the system back button on the narrow terminal screen returns to
  the server list instead of closing the app, which had ended every live
  SSH session. In Files, back climbs one folder at a time before leaving
  the screen. The app opts into predictive back.
- Assistant: turning off "Include terminal output" now stays off. It used
  to switch itself back on whenever the assistant was rebuilt: each time
  the phone drawer reopened, or when the window crossed the wide/narrow
  breakpoint. The next message then sent the terminal output you had
  chosen to withhold. The choice is now saved on this device. The command
  generator's "Use recent terminal output as context" is the same
  setting, so turning it off in either place turns it off in both. It
  still starts on.
- Built-in editor: saving keeps the local copy's permissions (an owner-only
  0600 checkout stays owner-only, a script keeps its execute bits), and the
  replacement file is owner-only while it is written. Symlinked copies are
  refused on open as well as on save. Errors read as plain sentences,
  without "Bad state:" prefixes. A save that finishes after its tab closed
  still reconciles or uploads the copy. Ported from Poltergeist's hardened
  copy of this editor.
- Files: local copies of server files are no longer deleted when the
  record of them is lost or unreadable. They used to be kept for one
  launch and then removed, unsaved edits included; they now stay in the
  app's `sftp-checkouts` folder until you remove them. A local copy that
  cannot be read or deleted, for example because another program has it
  open, no longer stops Séance from starting.
- Built-in editor: syntax highlighting for CSS/SCSS/LESS, Ruby, Perl and
  Lua, `.htaccess`/`.htpasswd` as ini, and Ruby/Perl/Lua shebangs, ported
  from Poltergeist. Language detection also finds the file name after a
  backslash.
- A new tab for a server you edited while one of its tabs was open (⌘T,
  Ctrl+Shift+T, the tab strip's "+" or the macOS New Tab item) now
  connects with the saved settings. It used to dial the host, port and user
  the open tab had connected with.
- Linux: the window is titled "Séance" and first opens at 1280x800.
- Security: the Git tab and the staged `cd` now quote paths and arguments
  so fish reads them literally too. Before, when your login shell was fish,
  a directory name with a backslash and a quote could run commands on the
  server, and ordinary terminal output could report such a name to the Git
  tab, which probes it automatically. Reported directories that contain
  control characters are now ignored.
- Files: an upload no longer replaces a symbolic link on the server. Choosing
  Replace over a link used to swap the link for a regular file anyone could
  write (mode 0777) and leave its target unchanged; the upload now stops and
  says the item is a link. FIFOs, sockets and devices are refused the same
  way, and so is a folder, before any bytes are sent. A file whose mode
  keeps others from reading or writing it, such as a 0600 key or an
  ordinary 0644 file, is staged owner-only while it uploads, so other users
  on the server can neither read the new bytes nor write into them.
- Keyboard shortcuts for tabs: close the current tab with ⌘W (Ctrl+Shift+W
  on Linux and Windows), step through a server's tabs with Ctrl+Tab and
  Ctrl+Shift+Tab (also ⇧⌘] and ⇧⌘[ on a Mac, Ctrl+Page Down and Ctrl+Page
  Up elsewhere), and jump to a tab with ⌘1 to ⌘9 (Alt+1 to Alt+9 on Linux
  and Windows; 9 is always the last tab). They work in the terminal and
  anywhere else in the window, and closing asks about unsaved edits and
  local copies just as the close button does. Plain Ctrl+W, Ctrl+C and
  Ctrl+A still go to the shell; Alt+digit now switches tabs instead of
  reaching readline. The terminal's right-click menu lists every shortcut.
- Terminal: find in the scrollback with ⌘F on a Mac or iPad and
  Ctrl+Shift+F elsewhere, or Find… in the terminal's right-click menu;
  plain Ctrl+F still goes to the shell. A small bar at the top right
  searches the whole scrollback, matching text that wraps across rows,
  highlights every hit and marks the current one, and counts them ("3 of
  17"). Enter and Shift+Enter, ⌘G and ⇧⌘G, or F3 and Shift+F3 move between
  hits, the terminal scrolls to the current one, Aa makes the search match
  case, and Escape closes the bar and returns you to the shell. New output
  updates the hits while the bar is open, and the terminal does not resize
  when it opens.

Earlier history lives in the commit log and any GitHub releases.
