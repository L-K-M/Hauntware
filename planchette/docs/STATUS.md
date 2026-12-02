# Status

## Server files on Android (2026-12-02)

- Open Server… and Recover Remote Edits… run on Android, as on the
  desktop: `runAndroidApp` builds the same `WorkspaceRemoteFiles` lazily
  at the first use, over `<files>/workspaces` beside the settings, for its
  one workspace. Séance, Poltergeist and Klabautermann already sign in to
  the sync account on Android; Planchette was the one app that could not.
- `AndroidWorkspaceDocuments` routes a path under the private
  `workspaces/checkouts` folder, a managed copy the app owns, to the
  filesystem store, and every other path, a document-provider identity,
  to `AndroidDocuments`, which refuses managed writes and paths it did not
  register. A picked key file reads through the provider.
- The servers dialog keeps its 560 px width but caps its height at 520
  instead of fixing it, so on a phone with the keyboard up its list
  scrolls in what is left.
- Open Folder stays desktop-only: `FolderWorkspace.openLocal` lists folders
  with dart:io, which cannot read Android's picked folders.
- Still manual: signing in, browsing a server and saving a file over SSH
  on an Android phone; no background keep-alive, so a connection Android
  drops while the app is away fails its next save, which keeps the local
  copy pending.
## Android Back like the sibling apps (2026-12-02)

- `PopScope.canPop` is true while no document has unsaved changes, so
  Back is Android's own and leaves the app with the system animation,
  as in Séance, Poltergeist and Klabautermann. With unsaved documents,
  Back still runs File › Quit's guard.
- Android only moves the app to the background when it leaves. A quit
  used to leave the workspace locked and the journal frozen for good if
  the process survived. `_AndroidAppState` now remembers that it left
  and, on resume, releases the quit (`DocumentWorkspace.releaseQuit`)
  and thaws the journal before the disk check, as a desktop quit that is
  called off does. Covered by `android_app_test.dart` and
  `android_resume_test.dart`. The latter is a file of its own, because
  two hot-exit apps started one after the other in one test isolate do
  not both finish starting.

## Shared device authentication (2026-11-17, branch `suite/shared-device-auth`)

- `LocalDeviceAuthenticator` and `appLockSupportedOn` moved from the
  four apps into ghost_keystore as
  `package:ghost_keystore/device_authenticator.dart`, with their tests
  (`docs/design/catalog-library.md` section 9 revised). Planchette
  keeps only its wiring and its prompt line; behavior is unchanged.
- Decided: while the app lock is on, Android recents thumbnails stay
  as they are (no `FLAG_SECURE`) and window titles keep naming the open
  documents. This is a product choice, not pending work.

Still manual: the lock prompt on Android, macOS and Windows devices.

## Wave 6 (2026-11-16)

Merged to main:

- I7 phase 3 (#788, #789): the shell's menus, tab strip, banners and
  dialogs and the workspace, folder and settings services' messages
  come from the ARB catalog. Menus carry `_ShellMenuId` and every
  command a stable id, so the palette and the Edit-chord rule no longer
  match on English labels. The services read an injected
  `AppLocalizations` builder each time they word a message, and fall
  back to `templateStrings()` (English) without one. A failed reread
  and a settings load issue are typed instead of spliced sentences.
  English is unchanged: `shell_strings_test.dart` compares the macOS
  menu outline with one captured before the move, and the existing
  workspace tests pass unchanged.
- Hot exit (#793): a failed journal write is retried after 250 ms,
  500 ms, 1 s, 2 s and 4 s, at most five tries per failing run; a
  success resets the count and `stop()` cancels a pending try.
- Text tool copy (#793), in Planchette, Poltergeist and Klabautermann:
  the Extract Matches notice reads the run's `target:unit` detail in
  the right order and no longer says "matchs", the fallback says
  "changed N of M units", and Trim Trailing Whitespace previews "will
  trim N lines".
- `normalizeEditorExtensions` and `validateEditorDisplayName` moved
  from planchette_editor into ghost_editors, which no longer depends on
  planchette_editor (#793).
- A remote file error with no window open is reported through
  `FlutterError.reportError` instead of going nowhere (#794).
- `ghost_marks_picker` now also holds Séance's and Poltergeist's picker
  and save-as glue and their picker fakes (#791). The Android Kotlin
  note for file_picker is gone from the product AGENTS.md files.
- Dependabot holds `screen_retriever` below 0.3 next to the existing
  `window_manager` 0.7 hold; both wait for the Flutter upgrade, and
  0.3's `nativeapi` core needs its own license and platform review
  (#786).
- The optional app lock (#796) is described in the next section.

This closes Wave 5's deferred shell and service strings and the
journal retry, and its pre-existing text tool copy items.

Deferred:

- English still held in `session_journal.dart`,
  `workspace_catalog.dart`, `workspace_remote_files.dart`,
  `document_store.dart`, `save_siblings.dart`,
  `android_documents.dart` and `app_version.dart`, mostly exception
  texts from the storage, sync and SSH layers that need typed errors.
  The settings controller uses the template strings until a second
  locale ships.
- Hot exit scroll position: scrolling does not notify the editor, only
  the active tab has an offset, and a pixel offset breaks after a zoom
  or wrap change. Restore keeps the caret line in view.

Proof: analysis and the full app suite passed locally and CI passed on
each merged head. Still manual: the moved menus and messages on macOS,
Windows, Linux and Android (the native menu was checked only through
the test delegate, and the Android entry point was only analyzed), the
journal retry against a real Windows scanner (tested on Linux with an
injected failure), and the app lock checks listed below.

## App lock (2026-11-16, branch `planchette/app-lock`)

- Settings > App lock, off by default as in Séance and Poltergeist:
  with it on, every window opens behind ghost_ui's lock screen and
  locks again after five minutes in the background (ghost_keystore's
  `AppLockController`). Turning it on or off asks for device
  authentication first and is stored as `appLock` in `settings.json`
  only once that write succeeds; a file without the key reads as off.
  Linux has no system prompt, so the switch stays off and disabled.
- Hot-exit documents are restored before the first frame but behind the
  gate: no pointer, focus or semantics reaches them until unlock, and
  while locked the macOS menu bar offers only Quit. Window titles still
  name the open documents and Android recents show the last frame, with
  no `FLAG_SECURE`: a decided product choice (2026-11-17), not a gap.
- The remote catalog's keystore reads go through the lock.
- Android's activity is now a `FlutterFragmentActivity` with AppCompat
  themes and `USE_BIOMETRIC`, as local_auth 3.0.2 needs; the document
  channel and pickers are unchanged.
- `AppLockGateModel` and the test `FakeDeviceAuthenticator` moved into
  ghost_keystore from Poltergeist and Klabautermann. The authentication
  plugin followed on 2026-11-17 (section above).

Still manual: the lock prompt on Android, macOS and Windows devices,
Android activity behavior (open intents, pickers, recoveries) after the
activity change, and resume after five minutes in the background.

## Wave 5 (2026-11-15/16)

Merged to main:

- Hot exit (A2, #782). Quitting no longer asks: every window's
  documents, untitled buffers and unsaved edits go to an owner-only
  journal (`session/`, 0700, one 0600 file per window, never synced) and
  come back at the next launch, on the desktop and Android, also after a
  crash or a background kill. Saving or Don't Save removes the text;
  closing one window of several still asks. Settings > Keep unsaved
  changes when quitting is on by default; turning it off brings the
  prompt back and deletes the journal. A second instance or a failed
  journal write falls back to the prompt. A restore never writes; a
  missing file's text goes to an untitled tab and the file is offered
  its save siblings (B10).
- Unicode 17.0.0 full case folding for plain-text find (B37), with the
  Unicode License v3 notice on every app's licenses page; regex find
  keeps simple folding. Hard-linked files save in place behind an
  owner-only backup copy (I3). Save As opens in the file's folder, or
  for an untitled document the last folder for that extension, then the
  last Save As folder (A3). All three in #777.
- I7 phase 3 (#784): the shared editor's copy (find and replace, Go to
  Line, text tools, status row, problem messages), about 340 literals,
  comes from the ARB catalog through `PlanchetteEditorStrings`. A parity
  test keeps the English text unchanged.
- `ghost_editors` (#778, #779), the external editor registry shared by
  Séance and Poltergeist, lives in this tree; Planchette does not use it.

Deferred:

- The shell's menus and banners and the services' messages (I7, about
  200 literals): menu labels double as identities, and the workspace
  needs a strings seam because its messages are built without a
  `BuildContext`.
- Hot exit: scroll position, forced-termination tests at each save
  phase, and a preview before restoring. The workspace journal does not
  retry a failed write until the next edit, so on Windows a scanner
  holding a `window-*.json` file can leave it one pause stale; quit
  still flushes. A delayed retry, or a sharing-violation retry in
  `AtomicFileWriter`'s rename, is the follow-up.
- macOS native recents (A3); owner, group, macOS ACLs and Windows
  streams on replaced files (I3).
- Pre-existing text tool copy in `planchette_editor`'s
  `editor_strings.dart`, carried unchanged into the catalog by #784: the
  "changed N units" fallback is not pluralized, Trim Trailing Whitespace
  has no "will trim N lines" preview, and the Extract Matches unchanged
  notice takes its count from the scope rather than the matches, which
  needs checking.

Proof: core, editor and app suites passed locally, and CI passed on
each merged head, including the app tests on macOS and Windows (the
journal and `mklink /H` hard-link paths) and the Android build with its
JVM unit tests. Automated compilation is not a device smoke test: still
manual are a process kill and restore on Android, quit and restore on
macOS, Windows and Linux desktops, hard-link saves on macOS and Windows
volumes, and the native Save As dialogs opening in the chosen folder.

## Deferred review items (2026-11-14)

- Done: Open Recent on the desktop, the Save As offer when a folder
  refuses a save, leftover save files offered on open, extended
  attributes kept on save (Linux and macOS), search folding for ß, İ and
  Latin ligatures, Ctrl+Y redo on Windows, the IME save notice, the
  recovery-copy keep or delete question on Android, load and save of
  files from 256 KiB up off the UI isolate, and a 32 MiB HTML export
  bound. Widgets and dialogs are in the ARB catalog.
- Open, recorded in `planchette/ANALYSIS.md`: hot exit (A2), macOS
  native recents and per-type Save As folders (A3), the shell's menus
  and the remaining services' strings (I7, about 500 literals), Unicode's
  other full case folds (B37), hard links and owner metadata (I3), and
  profile-build frame measurements (P1, section 13).

Local proof: core, editor and app suites pass and the Kotlin
`DocumentIoTest` ran on the JVM. The Android `MainActivity` change and
devices are unverified.

## Line endings, Save As through links and encodings (2026-11-12)

- A classic Mac OS file whose lines end in a lone CR now saves back with CR
  instead of silently becoming LF. The status bar shows CR and the
  line-ending menu offers it. Mixed files keep the majority rule.
- Save As onto a symbolic link writes the file the link names, with the
  usual conflict check and replace question, and leaves the link in place.
  A dangling link, a link to a folder or a link loop is refused with that
  reason.
- UTF-16 files with a byte order mark open and save back in the same byte
  order with their mark. Other files that are not UTF-8 are still refused,
  now with the first invalid byte, and the banner offers Reopen with
  Encoding for Latin-1 or Windows-1252. A character the encoding cannot
  hold blocks the save with its line and column. The status bar shows the
  encoding and converts it on the next save. Séance's and Poltergeist's
  editors open and save UTF-16 too and show CR and the encoding.

Local proof: core, shared editor and app analysis are clean and their full
suites pass; round-trip tests cover LF, CRLF, CR, mixed, UTF-8 with a mark,
UTF-16 LE/BE, Latin-1 and Windows-1252, and link tests use real links on
Linux. Windows and macOS link behavior and the desktop banner by hand still
need checks.

## Optional folder and server workspaces (2026-10-17)

- Open Folder and Open Containing Folder add a resizable file browser beside
  the existing editor tabs. Direct-file launches stay editor-only. Native
  folder pickers belong to their requesting window.
- Open Server reads the shared encrypted catalog and asks for a remote root.
  Enrollment is optional, pull-only and isolated to Planchette's storage and
  keystore entries. Credential import requires consent; conflicting host-key
  pins retain local trust.
- Remote editing uses Poltergeist's managed checkouts and content-checked
  uploads. Buffer edits, saved-local/upload-pending changes and successful
  remote saves have distinct states. Save All retries pending uploads.
  Save a Local Copy exports without retargeting the remote tab. Saves, file
  opens and Open Server fail promptly while a dropped server reconnects
  instead of keeping a tab busy or the window locked and blocking quit; the
  local copy stays pending.
- Recover Remote Edits reopens pending copies offline after restart. Quit
  retains durable copies; explicit tab discard removes them. Managed loads
  reject symlinks, and managed saves use the shared checkout-recovery prefix.
  Startup restores interrupted save pairs before cleaning generated files.
- Connection dialogs lock the window displaying them and cancel when its
  workspace is disposed. The initiating window retains its own operation lock.

Local proof: app analysis is clean; 579 app tests pass with two existing
case-insensitive-volume skips. Core analysis and 97 checkout/sorting tests
pass. Linux release and Android APK compilation pass. A live OpenSSH run
(2026-10-18, service layer, no UI) confirmed first-use host-key pinning,
SFTP saves, same-metadata conflict blocking, changed-key refusal and save
after reconnecting. Native modal picker behavior, OS keystore prompts,
account sync and the desktop UI over live SSH still need smoke checks.
Android's provider store accepts the shared document interface and its command
palette offers provider-supported actions; desktop workspaces stay host-owned
(server workspaces reached Android on 2026-12-02, above).

## Font catalog and preview picker (2026-10-17)

`ghost_fonts` bundles 23 families, all under the SIL Open Font License
except 3270, which ships under BSD-3-Clause. The shared picker searches
offline, previews real glyphs and emphasis, and confirms family and
ligatures together. Planchette, Séance and Poltergeist use the picker;
Klabautermann bundles the fonts but has no font setting yet. Defaults and
stored family names are preserved; a saved ligatures-off choice stays off.

Rendering tests check every family's fixed-width metrics and each supported
font's ligature switch. The additional release files and licenses are pinned
by SHA-256; the fonts are unmodified. Desktop and narrow layouts were inspected
as rendered captures. Native macOS, Windows and mobile device checks remain
manual.

## Problem checks (2026-10-06)

The shared editor checks the formats it can read quickly and marks what
it finds: a wavy underline, red for errors and amber for warnings, a
mark and coloured number in the gutter, and a status segment that counts
the problems or, on a problem's line, describes it. F8 and Shift+F8, the
Find menu's Next and Previous Problem and the browser's Editing rows
step through them. `validateText` in `planchette_core` checks:

- JSON: the first syntax error, repeated keys, and comments or trailing
  commas outside JSON-with-comments files (`.jsonc`, `tsconfig*.json`,
  VS Code's own files and similar).
- `.env`: keys set twice and quoted values that never close.
- YAML: keys repeated in one block mapping and tab indentation; a
  template with `{{` or `{%` lines is skipped.
- TOML: keys and tables declared twice.
- XML (`.xml`, `.svg`, `.plist`, `.xhtml`; not HTML): tag nesting and
  repeated or malformed attributes.
- Any file: unresolved merge-conflict markers, reported alone.

INI dialects such as systemd units, SSH and Git configuration repeat
keys by design and are not checked. A document is checked on open and
rename, and again once typing pauses for half a second; until then marks
move with their text and an edit clears the ones it touches. Documents
over the 200,000-character highlighting limit are not checked. Séance
and Poltergeist show the same marks; Poltergeist's copy comes from its
ARB catalog.

## Shared editor text size (2026-10-06)

`EditorTextSize` in the shared editor holds the text-size range (9 to
48, standard 14), View › Zoom's steps and the zoom chords: Command on
Apple platforms, Control elsewhere, with the layout and keypad aliases.
Planchette's View menu and settings read it unchanged; Poltergeist and
Séance store their own device setting against it.

## Editing commands in the browser (2026-10-06)

The text-tools browser lists the Edit and Find menu commands after the
tool groups, under Editing: line duplicate, move, delete and join,
Toggle Comment, the selection commands, Insert Line Above/Below,
Copy/Cut Line, Increment/Decrement Number, Paste and Match Indentation,
the matching-bracket jumps and Find in Selection. Hosts have no such
menus, so their single header entry now reaches them, also on a phone
without a hardware keyboard. `EditorCommand` names each command, its
enablement rule and its controller method; rows follow the menus' rules,
so a locked document still selects and copies. No new chord is bound.

## Recovered editor and file-drop work (2026-10-03)

Supported leftovers from closed branches now use the current shared
editor and document-window layers: input-source exclusivity, guarded caret
fallback, tab/Unicode status columns, keyword lookup, bracket/quote pairing,
token styles, editor scrollbars, monospace find fields and find-aware Go to
Line. Multi-file opens aggregate failures through the existing window owner.
Native desktop drops use `desktop_drop` and the same batch-open route;
locked workspaces refuse drops. Platform-channel regressions failed before
replacing the ineffective framework-only drag target.

Local analysis is clean. Core: 608 tests pass; shared editor: 433; app: 503
with two existing skips. Native desktop builds remain CI-gated. Wrap-off
layout requires separate viewport work; current wrap/highlight defaults
stay intact. The rejected age-based temporary-file sweep is not revived.

The keyword cache also retains caller-owned mutable-set behavior: a
failing regression proved stale entries after removal and equal-size
replacement; per-scan snapshot validation fixes both without freezing the
public input or adding per-identifier allocation.

Review regressions also preserve programmatic buffer writes, apostrophes,
literal leading closers, display-column navigation and visible drop hover.
The typing policy skips controller-arranged edits and keyboard paste/undo;
a single-character context-menu paste retains the documented input-provenance
limitation. Opens racing a workspace lock use the existing deferred route.

Keyboard paste suppression now follows its asynchronous write's zone,
rather than a one-shot latch: an empty clipboard or concurrent typing
cannot steal suppression or rewrite the later paste. Failing regressions
cover both interleavings and verbatim one-character paste.

The initial desktop app and shared editor extraction are implemented. The
ownership boundaries and compatibility policies are documented in
[ARCHITECTURE.md](ARCHITECTURE.md).

## Implemented

- One tabbed document window with New, Open, Save, Save As, Save All, Revert
  to Saved, Reopen Closed Tab, native desktop menus and guarded
  document/application close. One quit prompt covers several unsaved
  documents, and saving over a read-only file asks first. Outside changes
  are checked when the window regains focus: unedited documents reload in
  place, and edited, deleted or moved ones show a notice.
- A single tab strip in the sibling apps' shape: dirty dots, middle-click
  close, Close Others and Close All, Copy Full Path, labels that tell
  same-named files apart by folder, and the active tab kept in view.
- Settings for theme (Parchment and Séance), text size and indentation, a
  command palette, and Export as HTML.
- Shared with Poltergeist and Séance: syntax highlighting including `.env`
  and diff, find/replace with whole-word search and paging past the highlight
  cap, Go to Line, Go to Matching Bracket, line commands, Toggle Comment, Tab
  indent and auto-indent, line numbers from the editor's own layout, real
  monospace fonts with zoom, undo/redo that stops at a reload and keeps at
  most 16 MiB of edits per document, and document status. Known gaps from the integration, such as undo pressed in the same
  frame as a reload, are listed in ANALYSIS.md section 13.
- Bounded UTF-8 loading, BOM/EOL metadata, digest conflict checks, protected
  replacement/rollback and exclusive new-file publication.
- macOS Finder file-open events and Linux/Windows command-line file intake.
  Linux desktop entries pass selected files; Windows builds are portable.
- Desktop CI builds and a release pipeline for macOS, Linux and Windows.
- Text menu groups, palette keywords/paths, an inline options bar, Repeat and
  Recent, and a result notice with Undo. The catalog contains all 48 original
  menu-table tools, Format/Minify JSON and Extract Matches: 51 entries. The
  find bar supports Keep/Delete Lines Matching,
  Extract and a stored Find in Selection scope. A shared catalog browser
  (Repeat and Recent first, the seven groups with descriptions, keyword
  filter) opens from `controller.openTextTools()` and from the app's Text
  menu; a host header entry exposes the same browser on phones and desktop.
- Clickable app status segments for indentation, LF/CRLF and UTF-8 BOM, with
  metadata-aware dirty state. Opt-in trim/final-newline save settings and
  Normalize Line Endings. Delivery status and limitations are recorded in
  [TEXT_TOOLS.md](TEXT_TOOLS.md#implementation-status-2026-10-02).

## Verification

### Shared ghost_ui package, 2026-10-02

The leaf UI primitives Poltergeist and Séance forked are extracted into
`packages/ghost_ui`: family hues, WCAG contrast math, middle-ellipsis text,
top toasts, the sidebar kit, and the ghost menus that used to live in
`planchette_editor` (re-exported there, so editor consumers are unchanged).
The sidebar reads chrome through the new `SidebarThemeTokens`
`ThemeExtension`; hosts install one on their `ThemeData` and the
extension-less fallback keeps the old slate/Finder neutrals.

Desktop and touch file rows, column headers/metrics, kind glyphs and file
formatting share neutral `GhostFileItem` models. Host adapters retain their
controllers, operation pipelines, localized strings and drag/drop payloads.

Local Linux checks: `ghost_ui` analysis clean, 152 package tests passed:
the Poltergeist sidebar widget suite ported wholesale (controls, semantics,
keyboard traversal, control-click, touch sheets, densities) plus focused
contrast, family-hue, toast, ellipsis, token and ghost-menu tests. Editor
analysis clean and 402 tests passed through the compatibility export; app
analysis clean, with 478 tests passed and two existing filesystem skips
after integrating the reviewed multi-window changes.

Review regressions failed first and now pass: host actions retain their
semantics nodes without shifting metadata columns, ellipsis measures the
inherited text style, keyboard-opened sidebar menus focus their first verb,
column-header hover ink stays visible, and modified vertical arrows reach
host shortcuts. Pointer-opened menus keep their existing focus behavior.

### Shared window lifecycle, 2026-10-02

`packages/ghost_desktop` holds the desktop window lifecycle the four apps
share: frame snapshot and restore-before-show, missing-monitor policy,
maximized/full-screen restore, debounced normal-frame capture, and the
veto/retry close path behind host-owned window/display/persistence
adapters. Planchette's primary window persists its state through
`WindowStateStore` (`window_state.json` beside `settings.json`); document
windows PR128 added keep their own placement and bypass the primary's
intercepted close.

Local Linux checks: `ghost_desktop` analysis clean and 69 tests passed;
app analysis clean with 491 tests passed and two existing
case-sensitive-volume skips. Native launch, mixed-DPI and real-hardware
restore smoke tests were not performed — the lifecycle is verified at the
adapter boundary, not against a running window server.

### Shared command/shortcut/menu infrastructure (ghost-commands)

`ghost_ui` grew `ghost_chords` and `ghost_command_menu`: one
`formatShortcutActivator`, the resolved-snapshot `GhostCommandSpec`/
`GhostMenu`/`GhostMenuRow` model, `ghostPlatformMenuGroups`/
`ghostPlatformMenus` native serialization with modified-only key
equivalents, `ghostMenuSignature` for resync memoization,
`ghostMenuBarChildren` in-window rendering (mnemonics, checked rows,
disabled-dimmed `GhostShortcutHint`), `CheckedPlatformMenuItem`/
`CheckedPlatformMenuDelegate` for AppKit checkmarks over `flutter/menu`,
`ghostEditingTextIntent` for Edit-chord retargeting into a focused
`EditableText`, and `dispatchGhostChord`/`GhostChordScope` for the
hosts' app-level chord layers.

All four apps consume it: Planchette renders its shell menus and palette
through it, Poltergeist's registry-derived menus, compact sheet, hints and
checked bridge do, Séance's tab-shortcut dispatch and shortcut hints do,
and so do Klabautermann's command-registry menus, checked bridge and chord
scopes. Hosts keep their action sets, localized labels, scopes, enablement,
native focus retargeting and Séance's storyboard menu — `installMacMenu`
and the `seance/menu` channel are untouched.

### Ghost context menus, 2026-10-02

The shared editor exports Poltergeist's desktop menu skin: 26 px rows,
13 px interface text, rounded panels with an 8 px minimum radius, glyphs
and shortcut hints.
Planchette's tab and text-selection menus use it. Clipboard actions retain
Flutter's selection and read-only guards; touch keeps adaptive toolbars.

Local Linux checks: editor analysis and 404 tests passed; app analysis and
440 tests passed, with two existing case-sensitive-volume skips. Regression
tests failed first on oversized tab rows and missing selection-menu glyphs.
Desktop variants cover macOS, Windows and Linux; these are widget checks,
not native macOS runtime verification.

### Completed Planchette slices, 2026-10-02

[PRs #119 to #124](TEXT_TOOLS.md#implementation-status-2026-10-02) deliver the
remaining Unicode/ASCII/JSON, browser, Edit/File, search, text-column and
comparison/menu slices. The common code revision is
`53153c8e0829f6c131de2d8beb219d16f70c0914`.

- Latest reviewed integrated tree: core 588 tests, editor 395 tests and app
  437 tests passed, with two existing app filesystem skips. All analysis and
  format checks passed; CI passed core suites and desktop builds on all three
  OSes, including native macOS fixtures.
- Replacement backslashes remain literal by owner decision. JSON formatting
  preserves literal values. Text-cell widths are independent of font pixels;
  legacy lone-CR wrapping requires Normalize Line Endings first.
- Alt/AltGr checks use simulated framework key events, not native keyboard
  layouts. Alt-alone focus and bare-letter access within open menus remain
  unsupported by the chosen Flutter accelerator facility.

### Host adoption, 2026-10-02

Both hosts pin core/editor to the reviewed revision `53153c8` and
expose the shared browser through a header icon on phones and desktop:

- [Séance #166](https://github.com/L-K-M/Seance/pull/166), merged as `27a87b2`:
  analysis clean, 1,215 Flutter tests passed; raw-buffer/conditional-save
  preflight, CRLF, lock and 320 px doubled-scale entry tests pass.
- [Poltergeist #246](https://github.com/L-K-M/Poltergeist/pull/246), merged as
  `45e97df6`: analysis clean, 1,920 core tests passed (27 environment skips),
  3,153 Flutter tests passed; English ARB routing/coverage, browser entry,
  locks, notices and phone layouts pass.
- CI passed Android, iOS, Linux, macOS and Windows builds in both hosts.
  Both completed two review rounds with no important findings left.
  Mobile/native runtime drives were not performed locally; captures were
  test-generated rather than visually inspected.

Optional review leftovers are recorded in the PRs: small documentation/test
coverage suggestions, a redundant unused ARB description key and browser
filter/lifecycle polish. They do not block this delivery.

### Text-column tool integration, 2026-10-02

On the integrated tree with the browser, Unicode/JSON, Edit/File and search
slices: core 567 tests, editor 395 tests, app 406 tests pass locally. App has
the two existing case-sensitive-volume skips. All analysis and format checks
are clean. Hard Wrap and full tab expansion cover text-cell widths, CRLF,
backward selections, comment/quote prefixes, protected lists and early output
limits. A conditional saved-EOL policy matches raw-buffer host preflight
without changing the host's save bytes. CI/review results are on the PR.

### Text tools slice 8 (Unicode/ASCII/JSON), 2026-10-01

Local Linux checks with Flutter 3.47.2 / Dart 3.13.2:

- Core: analysis clean, 490 tests passed (44 new). Compose Accents
  (NFC), Decompose Accents (NFD) and Strip Diacritics run through
  `unorm_dart`, new in core; Convert to ASCII uses a small Latin
  table and keeps unmapped non-ASCII literal with a count.
  Format/Minify JSON reformat whitespace only, keep number and
  string literals verbatim, and refuse invalid input with line and
  column. Output size stays capped by the existing runner preflight.
- Shared editor: analysis clean, 324 tests passed (3 new: JSON
  size cap, JSON line/column refusal, Unicode run scope).
- App: analysis clean, 402 tests passed; two case-insensitive-volume
  tests skipped on this case-sensitive host.
- `dart format` and `git diff --check` clean.
- Replacement backslash escapes are untouched. Hard Wrap and
  Convert Tabs to Spaces stay deferred on B8.

### Text tools through slice 6, 2026-10-01

Local Linux checks with Flutter 3.47.2 / Dart 3.13.2:

- Core: analysis clean, 446 tests passed.
- Shared editor: analysis clean, 321 tests passed.
- App: analysis clean, 402 tests passed; two case-insensitive-volume tests
  skipped on this case-sensitive host.
- `dart format` and `git diff --check` clean.
- New checks cover exact EOL/BOM bytes, untitled Save As, reload, conflict
  rejection, undo/redo cleanup, concurrent typing, composition refusal and
  narrow status controls at doubled text scale. Independent save-path review
  found no important defects. Cross-platform CI is recorded on the PR.

### Text tools browser (slice 7), 2026-10-02

Local Linux checks with Flutter 3.47.2 / Dart 3.13.2:

- Core: analysis clean, 446 tests passed (unchanged).
- Shared editor: analysis clean, 345 tests passed (24 new: browser state,
  dispatch, filter, 320 px width, doubled text scale, keyboard, headings,
  focus and lock).
- App: analysis clean, 403 tests passed (1 new menu-entry test); two
  case-insensitive-volume tests skipped on this case-sensitive host.
- `dart format` and `git diff --check` clean. Cross-platform CI is recorded
  on the PR.

### Integration baseline, 2026-09-28

After the 2026-09-28 integration (ANALYSIS.md section 13), on Linux with
Flutter 3.47.2 / Dart 3.13.2, the versions CI uses:

- Core: analysis clean, 233 tests passed and 1 skipped.
- Shared editor: analysis clean, 194 tests passed.
- Standalone app: analysis clean, 327 tests passed and 2 skipped.
- `dart format` clean. CI runs the core suite on macOS, Linux and Windows,
  the shared editor and app suites on Linux, the app suite again on macOS and
  Windows, release builds on all three, and the macOS native keyboard and
  accessibility fixtures. All of it passed on #101, whose tree is the
  merged revision.

Earlier local checks on macOS (Flutter 3.47.3) also covered real macOS file
publication and Save As casing on case-insensitive temporary volumes.

Historical host results below predate the integration and current adoption.

- Poltergeist adapter: analysis clean, 58 core document/checkout and 90
  Flutter editor/window/localization/syntax/checkout tests passed. Real-font
  light/dark before-and-after captures are recorded in its adoption PR.
- Séance adapter: analysis clean, full Flutter suite passed 1,133 tests with
  two existing skips against the Git packages, using real capture fonts.

Cross-platform CI and final review results are recorded on the implementation
and adoption PRs. The local checks above do not claim Windows/Linux runtime
verification or a published release. The Windows window backdrop has not had
a native smoke test. No release tag has been created.

## Current limits

The standalone app targets Android and the three desktops, and does not
restore documents after application exit. It accepts UTF-8 and UTF-16
files up to 4 MiB, and Latin-1 or Windows-1252 through Reopen with
Encoding; highlighting stops above 200,000 characters. File conflict guards
are best-effort checks, not cross-process locks. Mixed line endings follow
the selected host normalization policy. Android hard-link publication limits
are documented in the core package. Android provider writes retain original
recovery copies but cannot guarantee atomic replacement. Real-device document
provider and keyboard flows require a manual smoke test.
