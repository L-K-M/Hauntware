# Changelog

## 1.10.0 (2026-12-28)

1.9.6 was tagged but not published. This release has everything it would have had.

- Each app also ships as an `.rpm` for Fedora and openSUSE. It installs
  the same files as the `.deb` and is not signed.

- The Flatpaks carry their descriptions and versions, so software
  centers and `flatpak list` show them.

- The font pickers of all four apps also offer Hack, IBM Plex Mono,
  JuliaMono and Ubuntu Mono.

### Changed

- The products' `scripts/build.sh apk --install` names the attached Android
  devices when it cannot choose one: several ready devices, or an
  `ANDROID_SERIAL` that is not ready, are listed with their models, and the
  command to rerun with `ANDROID_SERIAL` is printed.

- Settings on Android works alike across the suite. Poltergeist's gear
  opens Settings as a full screen with the desktop window's tabs, so its
  sync account is in Settings, as Séance's is. In Klabautermann,
  Settings > Sync signs in to the sync account in place and shows Sync
  now and how the latest sync went. Planchette's phone bar has the
  Settings gear the others have. Each product's changelog has the
  details.

## 1.9.1 to 1.9.5 (2026-10-17 to 2026-12-02)

- Settings, window state and other app data files are written
  through a shared atomic writer that fsyncs the file and its
  directory and writes through symbolic links, so a power loss is less
  likely to leave a truncated file.
- The Recovery settings section and its dialogs, the app lock switch,
  the vault store and "show in file manager" each have one shared
  implementation (ghost_ui, ghost_keystore, seance_core and
  ghost_desktop) instead of per-app copies. Text and behavior are
  unchanged, except as each product's changelog notes.
- The products' Flatpak and macOS fixture scripts, and every build
  script but Planchette's, share one body each under `scripts/`; their
  paths, arguments and outputs are unchanged.
- `scripts/build.sh --install` also builds each product's APK where an
  Android SDK is found, and installs it through adb on the connected
  Android device. With no device connected the APKs stay in `dist/`;
  with several, `ANDROID_SERIAL` picks one. A product's
  `scripts/build.sh apk --install` (Planchette's `android --install`)
  installs only the APK.

### Changed

- Séance and Poltergeist ask for an encrypted SSH key's passphrase when
  the saved one is missing or wrong. Use it for one connection, or choose
  to save it in the vault without replacing the key.
- Séance's window has one layout on every platform: a header with
  sidebar and inspector buttons and their shortcuts, undo for snippet
  and server-list changes, and Save, Don't save or Cancel when a tab
  with unsaved text closes. Séance's changelog has the details.
- Planchette, Poltergeist and Klabautermann follow the same window
  conventions. Hide the sidebar with Control+Command+S or Ctrl+Alt+S, and,
  where the app has one, the inspector with Option+Command+I or
  Ctrl+Alt+I; each window remembers which panes show. In Poltergeist
  and Klabautermann, Undo and Redo cover app data such as favorites,
  pins and alert rules, and deleting one offers Undo. Closing edited
  text asks Save, Don't save or Cancel, and Save buttons wait for valid
  input. Each product's changelog has the details.

- Séance and Poltergeist use dartssh2 4.1.0 instead of 3.0.2. Servers
  that offer only chacha20-poly1305 connect, strict key exchange is
  negotiated where a server offers it, a host key that changes during a
  rekey ends the connection, and Android handshake timeouts and stalled
  channels are fixed. Other servers keep the cipher and host key they
  negotiated before, so transfer speed and pinned host keys are
  unchanged, and servers that offer only SHA-1 key exchange, `ssh-rsa`
  host keys or AES-CBC ciphers still connect. Servers that offer only
  `diffie-hellman-group1-sha1`, `hmac-md5` or truncated `hmac-sha2-*-96`
  MACs no longer connect. Each product's changelog has the details.
- Séance's terminal text size, font, ligatures and colour choice moved
  from Settings ▸ General to Settings ▸ Appearance. Its preview there now
  draws in the terminal's font instead of the code font.
- Password, passphrase, private-key and API key fields in every app turn
  off autocorrect, suggestions and keyboard learning, so your keyboard
  does not learn or offer your secrets. The SSH client no longer keeps a
  key passphrase in memory once sign-in is done.
- Sync in every app keeps working when the account is full: edits to
  synced records still sync, and new records wait on the device until
  the account has room. Deleted records no longer count toward the
  record quota, and slow transfers fail only after 30 seconds without
  progress or 10 minutes in total. This needs the current sync server.
  Séance's changelog has the details.
- Sync server release archives hold `bin/` and `lib/` (with a bundled
  SQLite) instead of one executable; keep them together. The Docker
  image runs as before. Séance's changelog has the details.
- The built-in editor in every app keeps its own undo history of
  changes, at most 16 MiB per document, instead of whole copies of the
  document, and keeps lone-CR line endings and UTF-16 files as they
  were when saving.
- AppImages embed a vendored AppImage runtime whose SHA-256 the
  packager checks, and appimagetool is checked against a pinned SHA-256
  before it runs. Packaging no longer downloads a runtime.

### Added

- Poltergeist has an optional device-authentication lock, off by default.
  It guards future saved-credential reads, including their asynchronous
  I/O, without closing existing connections.
- Poltergeist can back up its saved passwords and keys with a recovery
  code. Settings → Backup → Recovery shows the code once, keeps its setup
  in the device's vault, and writes an encrypted export you can restore on
  another device; the export opens only with the code. The export keeps
  Séance's `seance-secrets` wire format, so an export made by either app
  opens in the other. Saving a first credential offers the code once.
- Klabautermann can back up its saved passwords and keys with a recovery
  code. Settings → Sync → Recovery shows the code once, keeps its setup in
  the device's vault, and writes an encrypted export you can restore on
  another device; the export opens only with the code. The export keeps
  Séance's `seance-secrets` wire format, so an export made by either app
  opens in the other.
- The font catalog now has 23 families, including Cascadia Code, Victor
  Mono, Lilex, 0xProto, all five Monaspace faces, Ioskeley Mono, Nordwand
  Mono and 3270. A searchable picker previews code, ambiguous characters
  and emphasis before applying a font. Ligatures are on by default and
  can be disabled, including the font-specific sets used by Monaspace,
  Geist Mono and Intel One Mono. All fonts work offline and ship with
  their licence notices.
- Séance and Poltergeist on Android update themselves when you ask.
  When a newer release is out, Séance's update banner and Poltergeist's
  Alerts tab offer Update with the download size. The app downloads
  that release's APK, discards it unless its size and SHA-256 match what
  the release lists, and opens Android's installer, which asks you to
  allow installs from the app the first time and then to confirm. The
  launch check is unchanged, nothing downloads until you choose Update,
  and desktop and iOS builds still link to the release page.
- Planchette, Séance and Poltergeist let you choose the built-in
  editor's font and turn its ligatures off. Each app keeps the choice on
  the device, like the editor's text size.
- Every app ships open-source monospace fonts, including Iosevka Term,
  JetBrains Mono, Fira Code and Maple Mono, all with ligatures such as
  `->` and `!=`. Code and editors in Planchette, Séance, Poltergeist and
  Klabautermann draw in JetBrains Mono on every platform, where they
  used to fall back to Menlo, Cascadia Mono or DejaVu Sans Mono unless
  JetBrains Mono was installed. Planchette's settings-file `fontFamily`
  and Séance's terminal font accept the bundled families by name. The
  fonts are under the SIL Open Font License; each app's licence notices
  include it.
- Klabautermann, the fourth product: an agentless manager for servers
  and Docker over SSH, still in development. CI builds its Android, iOS,
  Linux, macOS and Windows clients on every pull request and launches
  the desktop ones, and `scripts/build.sh` builds it with the other
  products. Suite releases ship its five clients as previews: until v1
  their asset names start with `klabautermann-preview-`, except the
  .deb, which keeps Debian's versioned name. Its
  [changelog](klabautermann/CHANGELOG.md) tracks the work so far.
- Android's backup and phone-to-phone transfer no longer copy
  Planchette's, Séance's, Poltergeist's or Klabautermann's data. The key
  that seals your saved credentials never leaves the phone, so a
  restored copy could not open them, and it would have given two phones
  one device id for sync. To move to a new phone, install the app there
  and sign in to sync, or add your servers again.

### Fixed

- On macOS, the apps no longer crash when a window's size changes and
  changes back while the previous frame is still on screen, as display
  changes, full-screen toggles and resizes can do. Flutter's back buffer
  cache could hand the renderer a buffer of the old size; each app's
  window controller now refuses it (flutter/flutter#185394, Séance's
  docs/macos-surface-cache-crash.md).
- File lists in every app take the same keys: arrows, Home and End, Page
  Up and Page Down, Command+Down or Command+O to open and Command+Up for
  the parent folder on macOS, Enter, keypad Enter and Alt+Up or
  Backspace elsewhere. In Poltergeist, choosing a sidebar location or a
  saved workspace moves the keyboard to its file list.
- The built-in editor and the font picker draw one scrollbar on macOS,
  Windows and Linux in every app; they drew two.
- On Android, a failed Keystore read no longer lets the secure storage
  plugin delete the vault master key; the read reports the keystore as
  unavailable and can be retried.
- While a screen reader is on, a toast with an action stays until you
  close it, and overflowed and repeated toasts are announced. The
  command palette announces the highlighted command and its rows grow
  with large text. The host-key review shows no type for a pinned key
  of unknown type and brackets IPv6 hosts before the port. A failing
  Android licence source no longer blanks the licences page.

## 1.9.0 (2026-10-04)

First Hauntware suite release. Product changes since the last standalone
releases are listed in each product's changelog.

### Changed

- Planchette, Séance and Poltergeist share one repository, one version and
  one release. The standalone repositories are archived; their final
  releases point here.
- Séance and Poltergeist use `ch.lkmc.*` application IDs. Séance 0.9.2,
  Poltergeist 1.0.1 and earlier used `com.lkm.*`: suite builds install as
  new apps beside them and start without their data.
- The sync-server image stays `ghcr.io/l-k-m/seance`. Deployments built
  from a standalone Séance clone move to a Hauntware clone; see the
  [sync server README](seance/packages/seance_sync_server/README.md).

### Added

- Full Planchette, Séance and Poltergeist histories, with historical
  branch/ref and byte-exact tag metadata.
- Local shared dependencies and synchronized package/app versions.
- Coordinated tests, 13 client builds and a single gated suite release.

### Included source work

- Planchette #133: recovered editor, navigation and native-drop fixes.
- Séance #172/#44/#45: atomic host-key writes, opt-in local shells and
  container/vault preservation when a sandboxed macOS build with the same
  bundle ID leaves the sandbox.
- Poltergeist #252: guarded trash purge and interrupted-restore recovery.
