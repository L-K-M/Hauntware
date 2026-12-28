# Changelog

## 1.10.0 (2026-12-28)

- Releases include an `.rpm` for Fedora and openSUSE, with the same files
  as the `.deb`.
- The app lock's switch, "Require device authentication", moved from
  Settings > Safety to Settings > General, where Séance and Poltergeist
  have it. The phone's home screen is titled Klabautermann instead of
  Fleet, as the sibling apps title theirs.
- Settings > Sync signs in to the sync account in place, as Séance's
  and Poltergeist's Sync tabs do: the server address, account name,
  password and encryption passphrase, then the same confirmation as the
  sync button's sign-in. Once signed in, the tab shows the account, how
  the latest sync went ("Last synced at 14:32", or why it failed), Sync
  now and Sign out, and offers the sign-in again when the account asks
  for it. This works in the desktop Settings window too. The Settings
  tabs carry icons, as in Séance and Poltergeist.

## 1.9.5 and earlier

- Settings > Sync can sign this device out of the sync account. It asks
  first and says how many connections it closes, then forgets the
  sign-in and removes the servers that came from the account, with
  their saved credentials, cached profiles and history. Servers
  imported from ~/.ssh/config and host key pins stay, and nothing on
  the sync server changes.
- On iOS and macOS, while alert notifications are on, the app icon
  shows how many raised alerts you have not seen yet. Opening the alert
  center clears it. Turning notifications on asks for badge permission
  too.
- A crash during a sync enrollment's re-key no longer leaves saved
  credentials unreadable until the next enrollment: the engine settles
  the leftover re-key at its first vault read.
- When the sync account is full, edits to synced records still sync,
  and new records stay on this device with the status "N records wait
  for space on the sync server" instead of the whole sync failing. Slow
  sync transfers fail only after 30 seconds without progress or 10
  minutes in total. Both need the current sync server.
- Process arguments mask the separate value of known tools' secret
  options (`sshpass -p`, `redis-cli -a`, `docker login -p` and others),
  the password half of `curl -u user:pass` and `smbclient -U user%pass`,
  and the values of secret headers such as `Authorization` and
  `Cookie`, while `ssh -p 22` and `docker run -p 8080:80` stay visible.
  URL credentials with an empty user or an `@` in the password are
  masked whole.
- A multi-line paste from the phone keyboard's clipboard into a
  container shell takes the same paste checks as a menu paste, and a
  multi-line paste asks first whenever the shell has bracketed paste
  off. A hyperlink whose text does not show its address opens only
  after a review that shows its host and full URL, with Cancel as the
  default, and no link opens from the blank cells around it. A shell
  whose input stream fails closes and says so instead of dropping
  keystrokes.
- Charts have a crosshair with a readout of the time and each series'
  value, driven by mouse, touch or the arrow keys. The History and
  coverage charts draw the warning and critical levels, and each series
  has a marker shape besides its colour.
- Journal rows show their time, and container rows follow the time
  display setting. A search match past a row's ellipsis, or on a later
  line of a message, is shown when it is the current match. Repeated
  journal fields read as text instead of NUL characters.
- Editing a file through a symbolic link edits the file it points to
  and keeps the link, and the editor shows "Link to" the real path. A
  root edit is refused when another account can write the file's
  folder or a folder above it.
- Long steps such as a host `docker pull`, a package list refresh, a cron
  or snippet run and a slow `systemctl restart` get their own time
  limits (up to 15 minutes) instead of failing after 30 seconds.
- Admin mode checks the sudo password with `sudo -k -S -v`, so a cached
  sudo record no longer lets a wrong password through. Cron Pause and
  Resume work for lines that hold masked values.
- A detached operation no longer stays running or unknown after one
  failed check, and one that finished during a check keeps its result
  instead of reading as interrupted. A detached launch that answers with
  its process id counts as started even when the SSH exit status is
  lost.
- One failing request no longer stops the engine for every server, a
  damaged audit file no longer empties the Activity page, and Activity
  pages past 100 records no longer hide or repeat records. History keeps
  its readings across a restart and an unclean exit.
- A server whose synced endpoint moved starts clean: its readings,
  charts, history, Docker choices, admin data and host profile from the
  old machine are dropped.
- When the engine stops by itself, open requests and runs end as
  refused instead of waiting for ever, and a failed engine start shows
  "Klabautermann could not start" with the reason and a Quit button.
- Sync now answers the request that asked, so an automatic round no
  longer answers Sync now or makes the sign-in dialog report a failure
  that did not happen. Confirming endpoints skips a server whose address
  changed meanwhile and says so.
- On macOS, the menu bar's commands other than Settings and Quit are
  disabled while the app is locked.
- Notifications that the system no longer allows show as off for that
  run, and the stored choice is kept.
- A held Enter or Space no longer confirms an action whose preview it
  opened. Confirm buttons wrap at large text sizes.
- Log search accepts the patterns the journal's PCRE2 accepts, such as
  `a\-b`, and Search on server sends the query as typed. On phones the
  search field and its toggles get separate rows.
- Firewall, sshd posture, drive health and restart reads no longer run
  twice when you switch servers and back.
- The Overview's quick Reboot shows only in admin mode, and phone
  palette rows that did nothing are hidden.
- A folded section or group header in the fleet list, the Imported
  section's included, shows a dot when a server it hides is connected
  or connecting, as Séance's does, and a filter keeps such a section's
  header in view.
- A reboot from the Overview's quick actions waits for the server to
  answer again, as one from the System tab does, and the wait lasts
  when you leave the tab or admin mode ends: the quick actions card
  stays with only the reboot's progress until the server is back. After
  15 minutes without an answer the wait says so.
- A container's CPU chart scales past 100 %, the Top view's Select all
  and Remove count only the containers it shows, and a removed
  container's details drop its actions and charts. A crashed container's
  Diagnosis shows its last 20 log lines.
- The Images Updates filter's empty message follows the check's state,
  merged stack logs keep their dropped-lines markers, a failed save of an
  attention acknowledgement says so, and the Apps tab shows names
  instead of container ids and brackets IPv6 addresses.
- At large text sizes, the Overview's gauges stack above their
  sparklines, the Events and Stack logs headers scroll, and the path and
  time-range dialogs scroll.
- Short non-TTY execs and shells that exit with output still buffered
  keep their last output. Requests queued behind a failed relay
  connection report its error instead of a 30-second timeout.
- Stacks deployed through compose profiles can be redeployed, a failed
  stack check is no longer cached, and an update check stops asking a
  registry after it answers 429.
- A host's process command lines are read with a 1,536-byte cap, so
  long command lines no longer cost the whole reading, and command lines
  or process names can no longer forge process rows or claim another
  process's socket.
- Counter rates no longer go negative after a 32-bit counter resets, and
  an alert clears only while its clear condition holds; a gap in samples
  restarts a pending alert.
- A parser that cannot read a host reply costs only that collector's
  reading, cron schedules such as `fri-sun` are read as cron reads them,
  and the startup error names the reason the engine stopped.
- A refused port forward to a closed port no longer reads as forwarding
  disabled on the server, a server without SFTP says so instead of
  "link closed", and the shared SFTP channel no longer closes under a
  running transfer.
- The start-folder error names control characters and `~name` instead
  of asking for an absolute path.
- The file editor keeps lone-CR line endings and shows them.
- The command palette's text is in the app's strings.
- System sections, timed reveals, notices and device settings share
  their state code, and the Recovery section, its dialogs and the app
  lock switch are the suite's shared ones; behavior is unchanged.
- Settings no longer shows an empty Docker tab; Docker's choices sit in
  each server's Docker tab.
- When the engine cannot finish starting, it says why in the error
  screen instead of stopping without an answer.
- Read again on a disk's top folder stops the whole-disk scan still
  running from before, so two scans no longer run on the server at once.
- The Updates table sorts its installed and available versions as
  versions, so 1.10 follows 1.9.
- Activity and the detached operations list name cron job runs, snippet
  runs and stack compose actions instead of reading "Action".
- When the server refuses to plan an action because a step failed, such
  as reading the backup manifest, the refusal names the step, its exit
  code and its error output.
- Settings > Sync offers to publish the host keys you confirm once every
  device on the account runs Séance 1.9.3 or later, the first release
  that checks pulled keys for conflicts.
- A process whose command line the server cut at its read limit ends in
  an ellipsis, and its details say the end is missing.
- Klabautermann checks the suite's GitHub releases once per launch and
  offers a newer version in a banner: every platform links to the release
  page, and on Android the banner downloads and installs the release APK
  once you choose Update. Turn the check off in Settings > General, or
  pick Help > Check for Updates… to ask again.
- Settings > Sync shows a synced host key that conflicts with the one
  this device trusts, with both fingerprints, and resolves it by keeping
  this device's key or trusting the new one, in the settings route and
  the desktop settings window.
- Settings files use the shared atomic writer and write through
  symbolic links.
- On Android 13 and later, the system back gesture runs the app's own back
  steps, as in Séance and Poltergeist: the disk explorer steps up a folder
  and an editor with unsaved changes asks first.
- The Appearance tab's theme presets are named in the app's words, as
  Poltergeist's are: Klabautermann, Graphite, Paper, Newsprint, Solarized,
  Midnight, Terminal, Vapor, Bubblegum and High contrast. The name stored
  in a copied theme stays English.
- The fleet rail keeps its search text, its folded sections and the
  needs-attention filters when you hide it and show it again, as Séance's
  and Poltergeist's rails do.
- Closing a container shell's dock tab or leaving its page while it runs
  asks first and names the container, as closing a Séance tab does.
- Quitting while a container shell is open asks first and names the
  container, as quitting with unsaved edits or running operations does.
- Activity shows the commands an action ran in the code font, as the
  preview before it runs does.
- Saved log and diagnostic exports, and the staged copy a share hands on,
  now carry a Windows Mark-of-the-Web stream or a macOS quarantine
  attribute, and are owner-only (0600) on macOS and Linux, as Séance's
  downloads are. Marking is best effort and only logged on failure.
- On the desktop, drag the edge of the fleet rail or the inspector, or
  focus it and use the arrow keys, to make the pane wider, as in Séance
  and Poltergeist. Each width is kept on this device across restarts,
  and a pane never gets narrower than it was before it could be resized,
  so a narrow window keeps its layout.
- A container's shell works more like Séance's terminal: http and https
  links it prints open in the browser, its menu adds Select all and
  Clear scrollback, a long-press or double-tap selection on a phone or
  tablet shows Copy, Paste and Select all, and the on-screen keys are
  named in the app's own words.
- The file editor has Find and Text Tools buttons, as Séance's and
  Poltergeist's editors do, so a phone or tablet can reach them too.
- Closing the window or quitting while a file editor holds unsaved
  changes asks first and names the files, as leaving the editor does.
- The disk space explorer can be driven from the keyboard: arrows,
  Home, End, Page Up and Page Down, Return to open a folder and
  Command+Up (Alt+Up or Backspace elsewhere) to go back up, never above
  the mount. The file editor draws one scrollbar on the desktop.
- The desktop header shows the selected server and controls the sidebar
  and inspector. View-menu commands, keyboard shortcuts and remembered
  visibility work across desktop platforms.
- Undo and Redo cover server pins and alert-rule changes. Deleting a rule
  offers Undo, including after leaving its page; failed restores explain
  the error. The rule editor waits for valid input before enabling Save.
- Closing or quitting with running detached operations asks first.
  Detached work continues on its server after the app quits.
- Quitting stays possible while locked, and a refused rule Undo remains
  available after restoring keychain access. History shortcuts reach page
  routes, and opening container details reveals a hidden inspector.
- Code, logs and commands draw in the bundled JetBrains Mono on every
  platform, as in the other apps. Before, they used JetBrains Mono only
  where it was installed and fell back to SF Mono, Menlo, Consolas or
  DejaVu Sans Mono.
- Android's device-authentication host uses AppCompat launch and normal
  themes in light and dark modes, matching Séance's required setup for
  the biometric fallback on supported older Android versions.
- Password, passphrase and private-key fields in the sync sign-in, the
  sudo prompt, the server editor and the connection prompts turn off
  autocorrect, suggestions and keyboard learning, so your keyboard does
  not learn or offer your secrets.
- A key passphrase you type to sign in to a server is no longer kept in
  memory for as long as the connection stays open.
- When a connection fails until you act, such as after rejected
  credentials, a cancelled prompt or a declined key, the server's header
  offers Try again, or Review the new key when its host key changed.
  Before, you had to leave the server for 30 seconds and open it again.
- Undo removes a server you duplicated, as in Séance and Poltergeist.
  While the copy is open, Undo waits and says to close it first.
- On Linux and Windows, Edit ▸ Undo and Redo in the menu bar undo the
  text of a focused field, as the shortcuts and the macOS menu do,
  instead of the app's last change.
- The command palette and the keyboard map open once: choosing either
  again while it is open does nothing.
- Return continues from any field of the sync sign-in, and inserts a
  snippet once every placeholder is filled.
- The unit-file and stack-file views have a Find button, so you can
  search them on a phone or tablet too.
- The desktop header band uses the theme's header colour, as Séance's
  and Poltergeist's headers do.
- Initial scaffold: the `klabautermann_host`, `klabautermann_docker` and
  `klabautermann_core` packages, the five-platform app shell (desktop
  three-pane layout, phone master-detail stack, settings route), light
  and dark themes, and suite registration.
- Desktop import from `~/.ssh/config` (FL-02): the hosts appear in the
  fleet rail and are kept across restarts in this device's
  `ssh_config_imports.json`; each import replaces the previous one. A
  damaged file is kept aside as `ssh_config_imports.json.corrupt-<time>`
  and you are told at startup; an import that cannot be saved still shows
  until you quit, and you are told it will not be kept.
- The `~/.ssh/config` import reads each host as ssh does, for the
  connections to come: settings from `Host *`, wildcard and repeated
  blocks and lines before the first `Host` apply, the first value wins,
  `Match` blocks count where Klabautermann can evaluate them, and `%h`
  in `HostName` is the host's name. It keeps each host's `IdentityFile`
  and `ProxyJump`, and the settings of jump hosts the file names only in
  a `ProxyJump`. Of several `IdentityFile` lines it keeps only the first
  ssh would offer, so a key that `Host *` sets at the top of the file
  comes before a host's own, and a server that accepts only the host's
  own key will refuse Klabautermann. A host Klabautermann cannot connect
  to as ssh would is skipped and counted in the import message: one
  whose name ssh refuses as a host name (a leading `-`, whitespace, a
  control character or a character the shell reads) or reads as
  something else (a name holding `@`, which ssh reads as a user and a
  host, or starting with `ssh://`), one that uses a
  `ProxyCommand`, one an `Include` or a `Match` block it cannot
  evaluate could change, one whose port, user, key or jump host would
  change when ssh reads the file a second time for the name it dials (as
  Fedora's and RHEL's `/etc/ssh/ssh_config` make it do), unless that
  reading would route it through itself, one whose `HostName` or
  `IdentityFile` needs something it cannot fill in, one whose
  `HostName`, `User` or `IdentityFile` holds bytes that are not UTF-8,
  or one whose `ProxyJump` ssh would refuse or it cannot follow (a route
  of more than 16 hops included). A file ssh refuses as a whole imports
  no host: one that starts with a byte-order mark, or holds a
  `ProxyJump` or `CanonicalizeHostname` line ssh rejects anywhere.
- Desktop settings window: on macOS, Linux and Windows, Settings opens in
  a window of its own, and a theme change there applies to the app.
  Phones keep the settings page.
- The theme you pick in Settings is kept across restarts, in this
  device's `settings.json`, which also records the device's sync id.
  A damaged settings file is kept aside as `settings.json.corrupt-<time>`
  and you are told at startup; a file Klabautermann cannot read, or one
  from a newer version, is left as it is.
- On macOS the window's titlebar is part of the app: the traffic lights
  sit in a band above the fleet rail, and full screen gives the band back
  to the content.
- The desktop window opens at the size you closed it at and, where the
  window system lets apps place windows (not Wayland), in the same place;
  maximized or full screen if it was. A window whose display is gone
  opens fully on one that is still connected.
- Desktop menus: Settings… (⌘, on macOS, Ctrl+, on Linux and Windows),
  Import from ~/.ssh/config, and on Linux and Windows a File menu with
  Quit. On macOS the menu bar also has About, Enter Full Screen and the
  window commands, but no longer an Edit or Help menu until commands for
  them land; ⌘C, ⌘V, ⌘X, ⌘A and ⌘Z still work in text fields.
- One copy at a time on macOS, Linux and Windows: opening Klabautermann
  again while it runs only shows that it is already running, with a Quit
  button, so two copies never overwrite each other's settings and
  imported servers.
- On macOS, Linux and Windows, opening a server you imported from
  `~/.ssh/config` connects to it over SSH, through its jump hosts, and
  its tabs show what the server reports. The first time, you confirm
  each machine's host key, and you answer any keyboard-interactive
  questions in the app. Trusted keys are kept across restarts in this
  device's `host_keys.json`. When a server's key changes, the server is
  blocked; to review the new key, leave the server, open it again after
  30 seconds and trust the key only if you expected the change. When
  Klabautermann has no login name for a server, or the server comes from
  an import an older version saved, the server's view tells you why it
  cannot connect. Klabautermann signs in with a host's first
  `IdentityFile` only, or through ssh-agent when the host names none; a
  key protected by a passphrase cannot be used yet, and the Flatpak
  build cannot read key files, so there only hosts that name no
  `IdentityFile` connect. A `df` that hangs on a BusyBox system, such as
  Alpine or many NAS devices, now counts as a timeout, so the System tab
  keeps the last complete disk reading instead of showing an error.
- Sign in to your Séance sync account from the sync chip at the foot of
  the fleet rail, or the sync button on phones, with the server address,
  account name, password and encryption passphrase you use in Séance.
  Before anything is sent you confirm that every device on the account
  runs Séance 0.9.0 or later. The account's servers then lead the fleet,
  ahead of your imports, and stay after a restart; select the control
  again to fetch changes. Klabautermann only reads the account and
  publishes nothing. The sign-in token and the account key are kept in
  the system keychain. Sync is off when Klabautermann cannot check
  whether another copy of it is running.
- Klabautermann connects to a synced server only once you confirm its
  address on this device, so an address changed on another device cannot
  receive your sign-in unnoticed. A notice over the server list counts
  the servers waiting; Review lists each with its host, port, user and
  jump hosts, with a search, a toggle per server and Confirm all shown.
  Confirmed servers open and connect like imported ones. When a sync
  changes a confirmed server's address, user or jump hosts, or a jump
  host's, Klabautermann disconnects it, forgets what it cached about it
  and asks you again. Servers you imported from `~/.ssh/config` need no
  confirmation on the device that imported them.
- The fleet list shows whether each server answers on its SSH port:
  Online, Offline or Reachability unknown, checked about every 45
  seconds. Only servers you imported or confirmed on this device are
  checked; a server reached through a jump host shows Reachability
  unknown, and phones stop checking while Klabautermann is in the
  background.
- The fleet list on desktops and phones is sectioned as in Séance: your
  synced servers sit under Servers, grouped by their Séance groups in
  sections you can fold, and your imports follow under Imported. Pin a
  synced server to the top from its menu (right-click, Shift+F10, the Menu
  key or a long-press); pins are kept on this device only.
- Until v1 the app calls itself Klabautermann (preview). About
  Klabautermann, in the application menu on macOS and the Help menu on
  Linux and Windows, shows the version and the licence, and Settings >
  General shows the version and opens the same dialog on every device.
- Choose which servers Klabautermann reads continuously while it is
  open: Monitor or Stop monitoring from a server's menu, or the switches
  under Settings > Servers. Monitored servers show CPU, memory and disk
  in their rows without being opened, up to 10 per device. A server can
  be monitored once its address is confirmed on this device and it
  signs in with an SSH agent or a key file; Settings says why one
  cannot. Until you choose, desktops monitor up to 10 eligible servers
  and phones none. Your choice is kept on this device only.
- A server's Docker tab shows its containers, images and compose stacks
  over the same SSH connection, with nothing installed on the server.
  Klabautermann reaches the engine by forwarding its socket over SSH, or
  through the server's docker or podman command, or its socat, when sshd
  forbids forwarding; the server header says which, and says so when the
  server allows too few SSH sessions to keep everything live. Containers
  are listed with state, health, CPU and memory, grouped by compose
  project, with a running-only filter and a search; a container's row
  opens its details and its logs, which you can search. Passwords and
  tokens in environment variables, labels, commands and compose files
  are masked, and you can reveal them for 30 seconds. Images show their
  size, age and whether a container uses them. A stack shows whether its
  files on the server still match what runs, which tool manages it, and
  its compose and `.env` files, read-only. The Overview counts running,
  paused, stopped and unhealthy containers and images, and measures the
  space you could reclaim when you ask. When Klabautermann picks the
  wrong engine socket, choose another one, or type its path, in the
  Docker tab; the choice is kept on this device. The Access tab says
  whether socket forwarding works and which Compose is installed.
- Klabautermann can now act on a server as well as read it, once you
  allow actions on it from the server header's Safety menu. Every server
  starts observe-only, a server or the whole app can be set read-only
  (Settings > Safety), and nothing you have not allowed shows an action.
  Before anything runs you see its exact commands, which of them run as
  root, the risks Klabautermann recognises in them, what the action
  affects and which tool manages the target. You confirm with a tap,
  and type the target's name where an action could cut you off or
  affects a lot: stopping the service your connection depends on,
  removing a container with its volumes, or acting on a stack another
  tool manages. You can
  mark your own protected targets in Settings > Safety; they are kept on
  this device.
- Processes, services and timers: terminate, kill or send any signal to
  a process, start, stop, restart or reload a service, and run a timer's
  service now and follow its journal as it runs. Another user's process
  is signalled only in admin mode, and a process that was replaced
  meanwhile is left alone.
- Admin mode: turn it on from the server header with your sudo password,
  which is kept in memory only while admin mode lasts. It ends after the
  time you choose in Settings > Safety, when the connection drops, when
  the app goes to the background, or when you turn it off. In admin mode
  you can read other users' crontabs (masked) and log or stack files
  only root may read, and reach a Docker socket your account cannot use
  through sudo, which the server header marks as root-equivalent.
- Docker: start, stop, restart, pause, unpause and kill containers,
  remove a stopped one, remove images (an image a container uses
  needs force and typing its name), and start, stop and restart compose
  stacks. Pull and redeploy a stack you deployed with compose: it runs on
  the server as an operation that carries on if you disconnect or close
  the app, and the chip in the server header shows it, follows its output
  and shows its result when you are back. A server that allows only a
  few SSH sessions lends one to your action and takes it back afterwards.
- Every action you run is recorded on this device, without its secrets:
  Activity, in the server header's Safety menu, lists the records and
  copies them.
- Settings > Appearance edits the theme as Séance does: presets, light
  or dark, colours, font and corners, with copy, paste and reset.
- Servers in your sync account can be added, edited, duplicated and
  deleted from the fleet, and the change reaches Séance and Poltergeist
  on your other devices. Test connection tries the form before you save,
  without trusting a host key for good; Browse picks a key file on a
  desktop, and Import from file stores a key in the app's vault, which
  is how a phone gets one. Passwords and keys sync only when you turn
  on "Sync passwords" and the server opts in.
- Each server's read-only switch and protected targets sync with your
  account. A host key you confirm can be shared with your
  other devices once you assert they all run a Séance release that
  checks shared keys; until such a release is out, nothing is shared.
- Containers: open a shell in a running container, or run one command
  and see its output, where actions are allowed.
- Edit files on the server: your own files, stack compose and `.env`
  files and crontabs, and in admin mode files only root may write. You
  review a diff before saving; the file is checked first (a compose
  file, a unit file, a crontab), backed up, and replaced keeping its
  owner, mode and label, and a file changed meanwhile is never
  overwritten. Footprint, in the server header's Safety menu, lists the
  backups and the files the app keeps on the server, checks them when
  you connect, and removes what you no longer want.
- Every action writes one line to the server's system log, naming the
  device you set in Settings > General.
- Jobs: anacron jobs, timers' last runs and cron's run log; run a cron
  line now, pause and resume it, and see lines another tool manages.
- Services: enable, disable, mask, unmask and reset failed units, your
  own user units and timers, a unit's file and resources, and the
  listening sockets.
- Logs: search with a regular expression or on the server, pick a boot,
  browse `/var/log` with rotated archives, highlighted addresses, URLs
  and HTTP codes, and copy, save or share an export, redacted unless you
  say otherwise.
- Stacks: act on one service, choose profiles, find stacks in folders
  you name that never ran, edit their files, and take a stack down
  keeping its volumes.
- Open a server, a stack's folder or a log folder in Séance or
  Poltergeist where they take links; a link opens the server and folder
  only and never runs a command.
- Paste a theme copied in Séance or Poltergeist into Settings >
  Appearance.
- Docker: Volumes and Networks sub-tabs that create and remove them,
  prune with a preview of what goes, image pulls with progress, an
  image's history, update checks against the registries, container
  flags, bulk actions and columns, per-container CPU, memory, network
  and block I/O charts with a note when memory nears its limit, a
  container's processes and label links, a review of risky container
  settings, the daemon's events, and a diagnosis for a container that
  failed: out of memory, its exit code, a restart loop or a failing
  health check. Container logs can be coloured by level, merged by time
  for a stack, and exported redacted.
- Apps: the Docker tab lists the web ports and links of running
  containers and opens them in your browser through a port forward that
  listens only on this device; "Forward a port…" reaches any host and
  port the server reaches.
- Docker access: offer to enable the Podman socket, name a server's
  `docker` program where it is not on the `PATH`, and a warning when a
  Dropbear server's forwarding exposes the engine as root.
- System tab: disk activity, mounts and swap devices, a disk space
  explorer that drills into a mount's folders, interfaces and
  connections, listening ports, the firewall, pending updates, CPU
  breakdown and pressure, out-of-memory kills, temperatures, GPUs, and
  in admin mode drive health, the SSH server's settings, reboot and
  shutdown with a wait for the server to return. Also time and clock
  sync, boots, the processor, users and logins, and the expiry of TLS
  certificates on endpoints you list.
- Jobs: a timer's details show its triggers and each calendar trigger's
  next runs.
- Alerts: rules evaluated on this device while Klabautermann is open,
  with separate raise and clear thresholds and durations, an alert
  center with badges, system notifications you turn on, and an
  on-device history of each server's usage in the Overview.
- Overview: arrange its cards, see the top processes and containers,
  quick actions, usage bands you can set in Settings, and share a status
  card.
- Fleet: a summary of what needs attention, a board with card and grid
  layouts, and a connection tree.
- Desktop: a command palette (⌘K or Ctrl+K) for commands, servers, tabs,
  containers, units and stacks; keyboard navigation of every list, with
  `/` to filter, single-key actions and a keyboard map on `?`; a bottom
  dock for shells; and a split of the fleet and the server on tablets.
- Settings: an app lock that asks for the device's own unlock, a polling
  budget and per-server caps, log text size and wrapping, server times
  in the server's zone, and your sync account's size.
- Copy the commands an action runs, run Séance's synced snippets on a
  server, and export a redacted diagnostic bundle.
- Settings → Sync → Recovery: a recovery code for this device's saved
  passwords and keys, shown once with its setup kept in the vault; an
  encrypted export you can restore on this or another device, with a keep-or-replace
  choice for credentials already here. The export keeps Séance's
  `seance-secrets` wire format, so exports restore across the apps.
- The remote file editor has a status row, as Séance's and Poltergeist's
  editors do: the caret's line and column (tap it to go to a line), the
  selection's size, an unsaved mark, the line ending, the encoding, the
  indentation, the language and a large-file note. The read-only stack
  and unit file views show their position and file facts too.
- The remote file editor's words follow the app's language: Find, Text
  Tools, the status row, the go-to-line prompt and the other editor
  controls are translated with the app.
- Settings > Appearance has a File editor section: choose a font, turn
  ligatures on or off, and set the text size. Every file editor and the
  compare view draw in the choice, kept on this device only.
- The CPU gauge no longer drops a reading when the kernel's iowait
  counter steps back.
- A second kernel flavour beside the running one (a debug or realtime
  build, another Ubuntu flavour, the Raspberry Pi's kernel for another
  board) no longer shows as a newer kernel waiting for a reboot.
- Run now for a cron job of another user works on hosts without
  `runuser` (Alpine and other BusyBox systems): `su` runs it there.
- Keep last and Remove backups read a backup index past 256 KiB as the
  login user, and refuse an index or manifest that is too large to read
  whole instead of failing for a reason that names something else.
- A synced alert rule whose clear value lies on the breach side of its
  raise value is refused, instead of raising and clearing on every
  reading.
- A stack's logs no longer jump to the oldest line while you read them.
  Lines of several containers that arrive together are put in time
  order before they show, and a paused view keeps a late older line back
  until it follows again, so open fields and the current search match
  stay where they are.
- A stack's logs keep reading after a redeploy: the recreated
  containers are read in the old ones' places, under the same chips,
  while the Stacks view lists them.
- A file editor no longer claims unsaved changes after a save whose
  follow-up read fails. The written text is kept as the base, so the
  editor, the close prompt and quitting agree that nothing is unsaved.
- An answer from a host or a registry that a Docker query cannot read
  no longer stops the engine for every server: the query fails and says
  so. After a rate limit, a registry is left alone for the time it
  names, one day at most.
- The image update check reads an image again once a pull or redeploy
  changed what its tag names, instead of showing the old "update
  available" for up to six hours.
- A new container shell on Docker 20.10 (API 1.41) starts at the size
  of its window instead of the daemon's default size.
- A container log follow whose stream cannot be read ends with the
  reason after three tries instead of reading again without a word.
- An unexpected error in the background engine no longer ends it with
  every connection, shell and port forward. The engine catches it,
  keeps running and the app says that something went wrong; if the
  engine stops all the same, the app says so with the cause.
- A confirmed action always ends with a result, whatever fails while
  it runs. Before, a one-off container command started while the
  server's Docker channels were all in use could end the engine.
- An admin password pasted with a line break at its end is refused as
  wrong and asked for again, instead of stopping the engine.
- A command that prints "Access denied" is no longer reported as
  needing admin mode, unless it is a systemd action that polkit
  refused.
- A reboot or shutdown that hangs until its time limit is reported as
  timed out, not as done, and one whose connection closes without an
  exit status is reported as done, not as failed.
- Panels no longer wait forever when the engine refuses a read, such
  as a log listing for a server that a sync round just removed. One
  refused container shell or connection test no longer fails the
  others still opening.
- Recovery settings no longer hold up prompts, shells and quitting
  while a sync round waits on a slow server.
- Quitting stops the engine cleanly first, so the last minutes of
  history are written and open container shells get their closing
  audit records.
- When the background engine stops by itself, the app starts a new one,
  reloads its views and tells you what stopped it and what may not have
  finished. After three restarts within ten minutes, an engine that stops
  again is left stopped, and the app says to quit and open it again.
- Synced read-only switches and protected marks apply from the moment
  the app starts, not only after the first sync round.
- An import or sync that moves a kept server to another endpoint
  closes the old machine's link and log streams and clears what was
  read there, including its Docker lists, details and disk use, then
  connects and reads the new endpoint again.
- Saving a file no longer changes its group without saying so. Where
  your login is not in the file's group, the save is refused before the
  file is touched; it needs admin mode to keep the group.
- An operation directory whose path holds non-ASCII characters
  (`/home/jörg/...`) is cleaned up, pruned and read at its real path, so
  an acknowledged result no longer comes back.
- One mount `df` cannot read (a dead sshfs or FUSE mount, a stale NFS
  handle) no longer blanks the filesystem list: the other mounts are
  shown.
- Filesystems whose source holds a space (`gdrive:My Drive`,
  `//nas/Shared Docs`) show their real type, sizes and mount point.
- A process can no longer blank the command lines of the processes
  listed after it by forging a `==> pid/cmdline <==` line in its own
  arguments.
- Units with an escaped name (`systemd-fsck@dev-disk-by\x2duuid-...`)
  open: status, logs and actions accept the `\` systemd writes.
- An unreadable `/etc/crontab` no longer hides the cron jobs that were
  read from your own crontab and `/etc/cron.d`.
- On BusyBox, a login without a crontab reads as having none rather
  than as unknown.
- History keeps recording for every server when one stored bucket or
  gap is damaged; the damaged slot reads as empty.
- A 10-minute history bucket no longer counts a minute's readings twice
  after the app restarts within that minute.
- A container's log no longer freezes the app on one long line. A line
  of digits or base64 without spaces took seconds to read for its level,
  and a URL followed by a long run of dots took seconds to colour, each
  time the row was drawn; both now take well under a millisecond.
- A regular-expression search of the loaded log lines no longer freezes
  the app. It runs in the background, the field says "Searching…" until
  every line is read, and a new search stops the one before it. A
  pattern that does not finish is stopped after five seconds with a note
  under the field.
- A server's confirmation no longer covers its jump hosts on its own:
  selecting a server also selects its unconfirmed hop rows, so one press
  confirms the whole route, while deselecting a hop leaves it unconfirmed.
  An address another device rewrote while the list was open stays
  unconfirmed.
- Importing ~/.ssh/config finishes quickly even when a Host pattern
  makes a backtracking matcher try every placement of its wildcards.
- Removing an alert rule finds it by the id it was written with, and a
  removal whose synced record is refused says so instead of reporting
  success.
- While a long step borrows the slow sampler, panels show its missed
  readings as gaps instead of stale values, and a probe the borrowing
  interrupts costs no extra retry wait.
- Signing out deletes the account's saved credentials before its server
  list, so a sign-out that fails partway and is retried cannot leave them
  behind in the vault.
- Signing out also drops the removed servers' safety entries from this
  device, instead of keeping their read-only switches and marks under
  raw server ids and pushing them again at the next sign-in.
- A finished reboot or shutdown wait now leaves on its own: the
  "answered again" line stays only briefly, and a shutdown offers Stop
  waiting so the power buttons come back instead of staying hidden.
- Raised-alert notifications are withdrawn when their engine run ends
  and at the start of the next one, so none is left in the system's
  notification list with no alert behind it.
- A reboot wait whose server leaves the fleet ends with it instead of
  reporting the server as not answered after it has come back.
- A recovery code, export or restore that takes longer than the bounded
  status read still reports what the engine did, rather than failing
  while the vault keeps the change.
- Docker socket choices survive a launch that cannot read the whole
  catalog, such as another instance holding the support directory or an
  unreadable store; they go once a later fleet shows the server really
  left or moved.
- The admin-mode password, threshold and sync sign-out dialogs scroll on
  a small phone with the keyboard up, instead of clipping their fields.
- The alert rule editor refuses a hold time above 7 days instead of
  saving one that overflows into a negative duration.
- In the Processes tree, the headers name the column that orders the
  siblings and flip its direction when tapped.
- The Jobs tab no longer calls its list stale under the cellular saver,
  which reads cron and timers only once per subscription.
- A detached operation's output and a timer's run output say when
  their read is opening, refused or failed, with a Retry, instead of
  showing an empty box.
- A stack's compose profiles are read again when you switch to another
  server, so a stack of the same name shows that server's profiles.
- An action tapped while another action's preview is being prepared
  says so instead of doing nothing.
- The Jobs tab shows anacron's periodic jobs with their period, delay,
  command and last-run day, and a cron directory they drive names the
  matching job's timing instead of reading as unknown.
- The Services tab has a Sockets view beside the units, listing what each
  socket listens on, its unit and the units it activates. Tapping one
  opens its unit's page.
- On macOS, Windows and Linux, a quit question no longer opens behind
  the Settings window: Settings steps aside while the main window asks,
  and comes back if you cancel.
- The diagnostic bundle masks secrets in process command lines and cron
  lines (`-p<secret>`, `curl -u user:pass`, `--password <value>`, URL
  credentials) as the Processes and Jobs tabs do, also when you include
  secrets.
- A one-off container command shows in the preview, in Activity and in
  its export with its secrets masked.
- Process arguments, cron lines and Docker command lines now also mask
  secrets in JSON bodies and `name:value` pairs (`{"password":"…"}`), a
  token that is the whole user part of an http URL
  (`https://<token>@host`), and `Authorization` and `Cookie` headers of
  any tool.
- A container's log driver options cross to the app with secret values
  masked.
