# AGENTS.md — working guide for Séance

!Important!

**Always pull the latest code from the repo before building.**

Read this first. It captures what isn't obvious from the code: how to get a
toolchain in a fresh environment, how to build/test each piece, the non-obvious
API constraints that shaped the code, and where the bodies are buried.

Séance is a personal cross-platform SSH client. Product design lives in
[PROPOSAL.md](PROPOSAL.md); current status and the next-steps checklist live in
[docs/STATUS.md](docs/STATUS.md). This file is the developer/agent guide.

## Repository layout

```
packages/
  seance_protocol/     pure Dart — models, E2E vault crypto, records, sync DTOs
  seance_core/         pure Dart — SSH, TOFU, sync client, LLM, config import
  seance_sync_server/  pure Dart — shelf API + SQLite storage + Dockerfile
app/
  seance_app/          Flutter — the cross-platform UI over seance_core
PROPOSAL.md            the accepted design document
```

`seance_protocol` is shared verbatim by both the client and the server, so the
wire format and conflict rules can never drift.

## Architecture

```mermaid
flowchart LR
    subgraph app [Séance app · Flutter]
        UI[Adaptive UI]
        TE[TerminalEngine seam\nxterm.dart now, libghostty later]
        LLM[Assistant\nAnthropic / OpenAI-compatible]
    end
    CORE[seance_core\nSSH · TOFU · vault · sync · LLM]
    KS[OS keystore]
    SRV[seance-sync\nDocker · SQLite · E2E blobs]
    HOSTS[SSH servers]

    UI --> TE --> CORE
    UI --> LLM --> CORE
    CORE <--> HOSTS
    CORE --- KS
    CORE <-->|E2E encrypted| SRV
```

The terminal sits behind `seance_core`'s `TerminalEngine` interface. v1 uses
xterm.dart; libghostty drops in behind the same seam once it tags a stable
release (proposal §2, M10).

## Build & test

Requires the Dart SDK (3.12+) for the pure-Dart packages and the Flutter SDK
for the app. `scripts/build.sh` builds every target this host can build (the
native sync-server binary, the Docker image, the Flutter desktop app, and the
Android APK; on Linux it also packages the app into a `.deb`, a Flatpak
bundle, and an AppImage)
and prints one summary; the individual commands:

```bash
# Everything this host can build (missing toolchains are skipped; explicitly
# named targets are mandatory and fail instead)
scripts/build.sh                # or: scripts/build.sh server docker
scripts/build.sh --install     # build + install the app for this host
                               # (macOS: /Applications/Séance.app) and reveal it,
                               # and the APK on a connected Android device

# Pure-Dart packages (crypto, SSH/TOFU, sync, LLM, server)
dart pub get
dart analyze packages/seance_protocol packages/seance_core packages/seance_sync_server
dart test    packages/seance_protocol packages/seance_core packages/seance_sync_server

# Flutter app (platform folders are committed; icons regenerate via
# `dart run flutter_launcher_icons` from media-sources/seance-icon.png)
cd app/seance_app
flutter pub get && flutter analyze && flutter test
flutter run -d linux    # or macos / windows / a device

# Sync server
docker compose -f packages/seance_sync_server/docker-compose.yml up -d --build
```

## Releasing & deploying

`scripts/release.sh` (a stub over the shared
[release-tool](https://github.com/L-K-M/release-tool) engine) bumps the
`version:` in all four pubspecs in lockstep, keeps the app lockfile and the
version line at the top of this README in step, commits, and tags `v<version>`
— pushing that tag triggers `../.github/workflows/release.yml`, which tests, then
publishes the sync-server binaries, the `ghcr.io/l-k-m/seance` Docker image,
and the app for every client platform — Android APK, Linux `.deb` + `.rpm` + Flatpak + AppImage
packages for x64 plus plain desktop bundles (via
`scripts/package-linux.sh`), macOS/Windows desktop bundles, and an unsigned
iOS IPA (re-sign to sideload) — as the
GitHub Release. The desktop bundles are unsigned (macOS: ad-hoc), so first
launch needs the usual unidentified-developer step; `scripts/build.sh` stays
the local path for a signed-for-this-Mac build.

```bash
scripts/release.sh 0.2.0          # bump + commit, tag v0.2.0
scripts/release.sh 0.2.0 --push   # …also push branch + tag (CI then publishes)
```

On a server that runs the sync server via Docker Compose, `./update.sh` pulls
the latest code and rebuilds + recreates the stack in one step.

## Verification

Everything security- or correctness-critical is covered by tests that run in CI
(`../.github/workflows/ci.yml`):

- **746 Dart tests** across the three packages — crypto round-trips and
  wrong-key/tamper rejection, verifier independence, recovery-code corruption
  detection, TOFU decisions, the danger linter, paste sanitization, secret
  redaction, LLM request/response handling and the chat tool loop, **two-device
  sync convergence** (engine and end-to-end over real HTTP), the server
  endpoints, and the real SQLite backend.
- **Flutter widget tests** for the TOFU dialog, plus `flutter analyze` clean
  across the whole app.
- The server was also compiled to a native binary and smoke-tested with `curl`
  (register / login / push / pull / 401).

## Security model (summary)

- Vault key and server auth verifier are **independent** (Argon2id → HKDF with
  separate domains); the server stores only a salted hash of the verifier and
  never sees a key.
- Record payloads are sealed client-side; the sync server is a breach-tolerant
  blob store. Login is rate-limited; the protocol is versioned.
- The assistant treats terminal scrollback as untrusted (prompt-injection),
  gets no execution/file tools, and every suggested command passes a
  review-before-run gate and an independent danger linter.
- **macOS is deliberately not sandboxed.** The App Sandbox is inherited by
  child processes, so with it on the local shell opens confined to Séance's
  container with no job control — not a terminal. Séance ships ad-hoc signed
  outside the Mac App Store, so nothing requires the sandbox. The cost is
  real and permanent: a compromise of the app or any dependency reaches
  everything the user can, not one container. Putting
  `com.apple.security.app-sandbox` back changes the store location again.
  The container is a pre-migration snapshot, not a reverse migration:
  reconcile both support trees and the vault/key pairing from backups
  before rolling back. See `docs/STATUS.md`, "macOS: no App Sandbox".

See [PROPOSAL.md §7](PROPOSAL.md) for the full checklist and open questions.

## Name

Séance — you summon remote machines and talk to them.

---

## 1. Environment (nothing is pre-installed)

This repo was built in a container with **no Dart or Flutter SDK**. They are not
committed and do not survive a container reset, so re-install them first:

```bash
# Dart SDK (for the pure-Dart packages: protocol, core, server)
curl -sSL -o /tmp/dartsdk.zip \
  https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-linux-x64-release.zip
unzip -q /tmp/dartsdk.zip -d /opt
export PATH=/opt/dart-sdk/bin:$PATH   # dart 3.12.x

# Flutter SDK (for the app). Its bundled Dart must match the ^3.12 constraint.
git clone --depth 1 -b stable https://github.com/flutter/flutter.git /opt/flutter
export PATH=/opt/flutter/bin:$PATH
flutter --version                      # first run bootstraps Dart + engine

# No system libsqlite3 needed: package:sqlite3's build hook downloads a
# prebuilt library (from GitHub releases) when the server's package runs
# `dart test`, `dart run` or `dart build cli`.
```

Facts about this environment:
- Outbound HTTPS goes through a proxy; pub.dev and the Dart archive are reachable.
- **No root in the dev container** (no sudo, uid 1000): the apt packages above
  can't be installed. A conda-forge env substitutes for the whole Linux
  toolchain — `micromamba create -n build -c conda-forge clang=17 clangxx=17
  compiler-rt lld sysroot_linux-64 cmake ninja pkg-config gtk3 libsecret
  jsoncpp xz imagemagick binutils file glib 'libstdcxx-devel_linux-64=12'
  'libgcc-devel_linux-64=12'`, then export
  `PKG_CONFIG_PATH="$CONDA_PREFIX/lib/pkgconfig:$CONDA_PREFIX/share/pkgconfig"`
  (the env's activate scripts don't set it, and `expat` ships no `expat.pc` —
  write a stub). The gcc-12 downgrade matters: GCC 16's libstdc++ headers drop
  C++14, which the Flutter Linux template's `cxx_std_14` needs.
- Even `unzip`/`bzip2` may be missing — a static busybox in `~/opt/bin`\n  provides them (Flutter's bootstrap needs unzip).
- **Docker CLI is present but the daemon was NOT running** — `docker build`
  could not be exercised here. The Dockerfile is verified only by `dart compile
  exe` + a native-binary curl smoke test (see §4).
- Flutter may run as root and print a "don't run as root" warning — harmless.

---

## 2. Repository shape

```
pubspec.yaml            pub WORKSPACE root — members are the 3 pure-Dart packages
packages/
  seance_protocol/      models, E2E vault crypto, record envelope, LWW, sync DTOs
  seance_core/          SSH+TOFU, ssh_config import, prober, sync engine/coordinator,
                        LLM providers + chat tools, stores, TerminalEngine seam
  seance_sync_server/   shelf API + storage (in-memory + SQLite) + Dockerfile
app/
  seance_app/           Flutter UI over seance_core — NOT a workspace member
docs/STATUS.md          what's done / tested / still open
```

`seance_protocol` is shared verbatim by client and server. `seance_core`
re-exports it, so app code imports only `package:seance_core/seance_core.dart`.

---

## 3. Build & test — exact commands

**Pure-Dart packages** (analyze/test take explicit paths on purpose — see §5):

```bash
export PATH=/opt/dart-sdk/bin:$PATH
dart pub get                                   # resolves the workspace
dart analyze packages/seance_protocol packages/seance_core packages/seance_sync_server
dart test    packages/seance_protocol packages/seance_core packages/seance_sync_server
```

**Flutter app:**

```bash
export PATH=/opt/flutter/bin:$PATH
cd app/seance_app
flutter pub get
flutter analyze          # must be clean
flutter test             # widget tests (TOFU dialog)
flutter run -d linux     # needs GTK/clang/ninja for a Linux desktop build
```

On macOS, `scripts/test-macos-accessibility.sh` runs the native accessibility
lifecycle regression against the cached release engine. Run it after
`flutter build macos`; it also gates macOS CI and release builds. The fixture
does not launch the Dart app or use saved user data. See
[the crash investigation](docs/macos-accessibility-crash.md) for the native
compatibility boundary and the limits of the reproduction.

`scripts/test-macos-keyboard.sh` also gates macOS CI and release builds. It
checks injected Command shortcuts against the real native keyboard pipeline
without launching the app or posting system input. See
[the keyboard compatibility note](docs/macos-keyboard-compatibility.md) for
the fixture, stock-engine reproduction, and limits.

`scripts/test-macos-surface-cache.sh` gates them too. Initializing the
controller guards Flutter's back buffer cache, which can hand the raster
thread a surface of the wrong size and crash it (flutter/flutter#185394);
the fixture drives the engine's own cache and surface manager without a
window or GPU, and `--stock-engine` must fail until the pinned Flutter has
the upstream fix. See
[the back buffer cache crash investigation](docs/macos-surface-cache-crash.md)
for the defect, the guard, when to remove it, and the limits. The three
scripts only name Séance's app and controller; their body is the suite's
`../scripts/macos-native-fixtures.sh`, shared with the sibling products.

The platform folders (android/ios/linux/macos/windows) ARE committed — they
carry real configuration: the display name (`Séance` — AndroidManifest label;
macOS `CFBundleName`/`CFBundleDisplayName`, while `PRODUCT_NAME` stays ASCII
`Seance` because codesign fails on accented file names — scripts/build.sh
renames the signed bundle to `Séance.app` when staging/installing), the macOS
entitlements (network client + user-selected files; deliberately NO
`keychain-access-groups` — that restricted entitlement blocks ad-hoc-signed
builds from launching, so the keystore uses the legacy login keychain via
`MacOsOptions(usesDataProtectionKeychain: false)` instead, which also avoids
the -34018 error of the data-protection keychain), and the launcher icons. Icons regenerate from
`media-sources/seance-icon.png` via `dart run flutter_launcher_icons` (config
in `app/seance_app/flutter_launcher_icons.yaml`); the server favicon is
embedded in `packages/seance_sync_server/lib/src/favicon.dart` (regeneration
recipe in its header). Bundle ids are `ch.lkmc.seance` (Android) /
`ch.lkmc.seanceApp` (Apple).

The macOS floor is **12.0**, not the 10.15 the Flutter template once
generated. It is `MACOSX_DEPLOYMENT_TARGET` in
`macos/Runner.xcodeproj/project.pbxproj`, set in all three configurations and
maintained **by hand** — nothing in the SDK rewrites an existing project's
target, and this app has no committed Podfile to carry a `platform :osx` line
either (plugins come through Swift Package Manager). The one exception is the
vendored `flutter_pty`, which ships only a podspec: Flutter generates a
Podfile for it at build time, so building the macOS app needs CocoaPods
(`brew install cocoapods`; GitHub's macOS runners preinstall it).
The local build script restores the Apple CocoaPods configuration files to
their pre-build contents on exit, including failed or interrupted builds.
It preserves existing local edits and Podfiles, removes newly generated
Podfiles and locks, and retains build caches and staged artifacts. Direct
Flutter commands still leave their generated configuration in the checkout.
`scripts/build.sh` checks for `pod` before starting Flutter. What it has to keep up with is
the SDK's own macOS minimum, which reached 12.0; raising it is what an
`unsupported deployment target` build failure after a Flutter upgrade is
asking for. Anything guarded by `#available(macOS 11.0, *)` or
`#available(macOS 12.0, *)` in the runner is therefore dead weight — the check
is always true and the dead branch is still compiled, which is how a deprecated
API that was deliberately replaced gets its warning back.

**Sync server as a native bundle (works without Docker):** package:sqlite3's
build hook bundles SQLite in `lib/`, which `dart compile exe` refuses.

```bash
(cd packages/seance_sync_server && dart build cli -o /tmp/seance-sync)
SEANCE_OPEN_REGISTRATION=true SEANCE_BIND=127.0.0.1 SEANCE_PORT=8799 \
  /tmp/seance-sync/bundle/bin/seance_sync_server
```

**Docker** (build context MUST be the repo root so the workspace resolves):

```bash
docker build -f packages/seance_sync_server/Dockerfile -t seance-sync .
```

CI runs all of the above (`../.github/workflows/ci.yml`): dart analyze+test,
flutter analyze+test, the Docker build, and a client build matrix that
compiles the app for android/linux/windows on their native runners. The
macos/ios legs run only when started by hand. release.yml packages and
publishes all five; keep the two in step.

**Helper scripts** (family conventions shared with the sibling repos):

- `scripts/build.sh` — builds every target this host can build (`server`,
  `docker`, `app`, `apk`, `flatpak`); skips targets whose toolchain is missing,
  fails only on targets you name explicitly. Argument handling, staging,
  `flatpak`, `--install` and the summary come from the suite's
  `../scripts/product-build-common.sh`, which Poltergeist's and
  Klabautermann's build.sh also source; this file keeps `server`, `docker`
  and Séance's own `app` and `apk` steps (CocoaPods check, Apple
  configuration backup, signing fallback, `flutter create` fallback).
  `scripts/build-flatpak.sh` likewise wraps `../scripts/build-flatpak-common.sh`.
  Artifacts are staged into `dist/`; on Linux
  the `app` target additionally runs `scripts/package-linux.sh` to produce a
  `.deb` and an AppImage there, and `flatpak` repacks the `.deb` via
  `scripts/build-flatpak.sh`. `--install` builds the host's app and installs
  it (macOS: `/Applications/Séance.app`; Linux: `~/.local/opt/seance`), then
  reveals the installed copy. It also builds the APK where an Android SDK is
  found and installs it through adb on the connected device (none: skipped;
  several: set `ANDROID_SERIAL`), using `../scripts/android-common.sh`;
  `apk --install` does only that. `--help` prints the contract.
- `scripts/package-linux.sh` — a thin wrapper over the suite's shared
  `scripts/package-linux-common.sh`; it carries Séance's identities, desktop
  entry and package metadata. It turns a built Flutter Linux bundle into
  installable artifacts: `seance_<version>-1_<arch>.deb` (dpkg-deb; Depends
  derived from the bundle's actual ELF headers via readelf/objdump — a
  soname→package table with t64 alternatives, glibc/libstdc++ symbol-version
  floors — so the metadata can't go stale as plugins change) and
  `seance-linux-<arch>.AppImage` (appimagetool, fetched once and cached).
  Flatpak joins the matrix as the sandboxed install path
  (`scripts/build-flatpak.sh` repacks the .deb under /app), and
  `../scripts/build-rpm.sh` repacks it as the .rpm for Fedora and openSUSE
  (`../rpm/seance.spec`). Runs from
  `scripts/build.sh` (best-effort AppImage) and both CI workflows (required).
- `scripts/release.sh X.Y.Z [--push]` — stub over the shared
  [release-tool](https://github.com/L-K-M/release-tool) engine (`lkm-release`):
  bumps all four pubspecs in lockstep (+ app lockfile + README version line),
  commits, tags `v<version>`; the pushed tag triggers
  `../.github/workflows/release.yml` (tests gate; publishes sync-server binaries,
  the GHCR Docker image, and all app clients, now including the Linux
  .deb + Flatpak + AppImage packages). Runs on macOS (BSD sed),
  like the engine. (The post-bump hook is sed-portable since 0.7.0, so Linux
  hosts can cut releases too.)
- `./update.sh` — on a deployment host: pull the latest code, then
  `docker compose build --pull` (refreshes the FROM base image — `up
  --build` alone never refetches it) and `up -d` the sync server. Honors
  per-deployment
  overrides in `packages/seance_sync_server/.env` (e.g. `SEANCE_PUBLISH_ADDR`
  when a containerized reverse proxy can't reach the default loopback publish)
  and fails with container logs when the recreated server doesn't answer
  `/healthz` within 30 s.

---

## 4. How things were verified (so you can re-verify)

- 746 Dart tests + 700 Flutter tests + 245 in the vendored xterm fork.
  `dart analyze` and the app's `flutter analyze` are clean; the vendored
  fork carries 11 upstream `info` lints and is deliberately not analyze-
  gated in CI (only its tests run).
- The sandbox-container migration is tested against **real temp directories**
  (`test/sandbox_migration_test.dart`) — the thing under test is filesystem
  behaviour, and a fake would prove nothing about the case that matters: an
  interrupted copy that leaves an install looking migrated when it is not.
  `SandboxMigration.copyFile` is injectable for exactly one reason: a mid-copy
  failure cannot be provoked with permissions here, because CI and the dev
  container both run as **root**, where `chmod 000` keeps nothing out.

  What is **not** covered anywhere is the macOS half of the story — no Mac ran
  any of this. Before releasing an unsandboxed build, verify by hand on a Mac
  with an existing sandboxed install: data appears after the first launch
  (servers, snippets, sync still enrolled, **same `deviceId`**); the keychain
  prompt appears once and "Always Allow" sticks; denying it leaves the vault
  locked without replacing its key, and restored access can be retried;
  a missing keystore entry with an existing vault stops startup with
  `MasterKeyUnavailableException`; a Browse…-picked identity file outside
  `~/.ssh` still connects;
  the local shell opens in the real `$HOME` with `^C` interrupting a
  `sleep 30`; and killing the app mid-copy leaves the destination untouched —
  the next launch either retries the migration or stops with the explanation,
  never starts looking empty.
- Local-shell wiring uses fakes. CI and release Linux builds also run the
  real PTY tests after compiling the plugin; normal `flutter test` skips
  them when the native library is unavailable. To verify them locally:

  ```bash
  # From the repository root, compile the vendored unity target:
  clang -shared -fPIC -pthread -DDART_SHARED_LIB -o /tmp/libflutter_pty.so \
    third_party/flutter_pty/src/flutter_pty.c \
    -I third_party/flutter_pty/src -I third_party/flutter_pty/src/include
  # From app/seance_app; a missing native library is a failure:
  LD_LIBRARY_PATH=/tmp SEANCE_NATIVE_PTY_REQUIRED=1 \
    flutter test test/local_shell_native_test.dart
  ```

  What was checked this way (Linux, `/bin/sh`): the shell starts and echoes
  (so the line discipline is real, not a pipe); `stty size` reports `24 80`
  and, after `session.resize(TerminalSize(132, 43))`, `43 132` — the pty API
  takes **rows first** while `TerminalSize` is columns-first, and this is the
  test that catches the transposition; `^C` kills a `sleep 30` and the shell
  survives it; `exit` fires `onClosed` with status 0; `close()` tears down.
- Sync correctness is proven two ways: `packages/seance_core/test/sync_test.dart` (engine,
  two devices converge, concurrent-edit LWW, tombstones) and
  `packages/seance_sync_server/test/integration_test.dart` (the real `HttpSyncClient` +
  `SyncEngine` against a live server over a socket).
- The server was compiled to a native binary and smoke-tested with `curl`:
  register → login (accept correct verifier, reject wrong) → push (assigns seq)
  → pull → unauthenticated 401.
- The Linux installers were built and smoke-tested end-to-end: `flutter build
  linux --release` → `scripts/package-linux.sh` produced a `.deb` and an
  AppImage; `dpkg-deb -I/-c` confirmed the control fields (Depends derived
  from the bundle's ELF headers) and file layout, `dpkg-deb -x` + running the
  extracted binary and `APPIMAGE_EXTRACT_AND_RUN=1 ./seance-linux-*.AppImage`
  both reach GTK's "cannot open display" on a headless host — i.e. every ELF
  and library path resolves; only the GUI needs a display. (Built in a no-root
  Debian 12 container using a conda-forge toolchain — see §1.)
- SQLite backend has its own test (round-trips + durability across reopen).

---

## 5. Gotchas that will bite you (learned the hard way)

- **`dart test` / `dart analyze` with no path** at the repo root tries to pull
  in `app/` (Flutter) and fails with "seance_app requires the Flutter SDK".
  Always pass the three package paths explicitly.
- **`pkill -f seance-sync` kills your own shell** — the pattern matches the
  bash command line running it (which contains "seance-sync"), so it SIGTERMs
  itself (exit 144). Kill by PID instead.
- **Background `&` + `kill` in one Bash call** was flaky in this harness; prefer
  a tracked background run or an explicit PID.
- The Flutter app is deliberately **not** in the root `workspace:` list (that
  would force `dart pub get` to need the Flutter SDK). It path-depends on the
  workspace members; that resolves fine even though they declare
  `resolution: workspace` (verified).
- Pure-Dart **Argon2id is slow** (19 MiB). Tests use `Argon2Params.fast()`;
  never use that in production.
- **Anything that reaches the real event loop hangs a widget test.** A widget
  test runs in a fake-async zone, so work that completes on the *real* loop
  never does: `AppServices.initialize()` (file I/O), `ui.instantiateImageCodec`
  and every `Image.memory`/`Image.file` resolution. Symptom is a hang, not a
  failure — `pumpAndSettle` spins forever and the test times out with no
  message. Do the work inside `tester.runAsync(...)` (including the `tap` that
  starts it — starting it outside and delaying inside does not help), then
  `pump()` fixed frames rather than settling. An `Image` *widget* is in the
  tree from the first frame, so assertions about the widget itself need none
  of this; only its decoded result does. See `server_list_pane_test.dart` and
  `server_mark_picker_test.dart`.

- **`flutter_pty` does not inherit the process environment.** `Pty.start`
  builds a fresh one from `TERM`, `LANG`, and exactly six copied names
  (`LOGNAME`, `USER`, `DISPLAY`, `LC_CTYPE`,
  `HOME`, `PATH`), then merges the caller's map over it. `LocalShellCommand`
  therefore returns the **whole** environment, not a delta; passing a delta
  silently drops `SSH_AUTH_SOCK`, `XDG_*`, and everything else.
- **`flutter_pty` is broken on Windows** (0.4.2). `build_command` in
  `src/flutter_pty_win.c` writes `options->executable` *and* every element of
  `argv` — whose first element the Dart side already set to `executable` — so
  `Pty.start('cmd.exe')` becomes the command line `cmd.exe cmd.exe`. The same
  function byte-casts to `WCHAR`, mangling any non-ASCII path. That is why
  `localShellSupportedOn` refuses Windows; enabling it means vendoring the
  package under `third_party/` (as xterm is) and deleting six lines.
- **`Pty.start` is a synchronous constructor that throws `StateError`** — not
  a future. Call it directly inside `try`/`catch`; awaiting a non-Future is
  legal Dart but adds nothing and triggers `await_only_futures`.

---

## 6. Library API constraints that shaped the code

Do not "simplify" these away — they are load-bearing:

- **`cryptography` 2.9 `Hkdf.deriveKey` has no `info` parameter.** Domain
  separation between the vault key and the auth verifier is done with distinct
  HKDF salts (`seance/v1/vault-encryption-key` vs `seance/v1/auth-verifier`).
  Argon2 `memory` is in KiB (19456 = 19 MiB). Sealed blob layout is
  `nonce(24) ‖ ciphertext ‖ mac(16)` via `SecretBox.concatenation()`.
- **Dart `RegExp` has no inline `(?i)` flag** — use `caseSensitive: false`. The
  password redaction rule uses a `(?<![A-Za-z0-9])` lookbehind so `DB_PASSWORD=`
  matches (underscore is a word char, so `\b` fails there).
- **dartssh2 `onVerifyHostKey(type, fingerprint)` gives the SHA-256 fingerprint
  string as bytes, NOT the raw host key.** That's why `HostKey` is identified by
  `fingerprintSha256`; `publicKeyBase64` is only known from a known_hosts import.
  Since 4.0.0 it is consulted once per connection, and a host key that changes
  during a rekey ends the connection with `SSHHostkeyError`.
- **dartssh2 exports `SSHUserInfoRequest`** from its barrel (3.0.2 already did;
  this note used to say otherwise). The keyboard-interactive handler still
  lets the lambda parameter type be inferred, which is equally valid.
- **The `SSHClient` passes `algorithms: suiteSshAlgorithms`**
  (`ssh/ssh_algorithms.dart`, not barrel-exported; Poltergeist's host-key
  preflight and the bench pass it too). It keeps what 3.0.2 negotiated:
  AES-CTR before dartssh2's slow pure-Dart AES-GCM, `ssh-rsa` in its old
  slot before ECDSA so old servers keep their pinned RSA key, and the SHA-1
  key exchanges and AES-CBC that 4.0.0 dropped as a last resort (owner
  decisions). Omitting the argument silently switches every server to
  AES-GCM and drops the legacy algorithms. `ssh_algorithms_test.dart` pins
  the lists.
- **dartssh2 (3.2.0+) rejects any message but key exchange while a key
  exchange runs**, and the client starts one as soon as it connects. A test
  socket that injects `USERAUTH_SUCCESS` without a handshake never
  authenticates; use the real in-memory server in `test/support/ssh_peer.dart`.
- **dartssh2 has no built-in local ssh-agent path.** `SshAgentClient` speaks
  the OpenSSH agent protocol and exposes each key through
  `SSHIdentity.custom`; Unix uses `$SSH_AUTH_SOCK`, while Windows performs
  blocking named-pipe I/O on a worker isolate. Keep those platform mechanics
  behind that class.
- **xterm 4.0**: `Terminal(maxLines:)`, settable `onOutput`/`onResize`,
  `write(String)`, `buffer.getText()`, `TerminalView(terminal, ...)`. SSH is
  bytes; the engine decodes UTF-8 leniently (`allowMalformed: true`).
- **`dart:ui` is the whole image pipeline.** Badge images are decoded, cropped,
  scaled and re-encoded with `ui.ImageDescriptor.encoded` (deliberately not
  `instantiateImageCodec`: the descriptor reports the dimensions *before*
  a pixel buffer is allocated, which is what lets an oversized source be
  refused) → `instantiateCodec` → `PictureRecorder` +
  `Canvas.drawImageRect` → `Picture.toImage` → `Image.toByteData(format:
  ImageByteFormat.png)`, with no image package. All of it works under
  `flutter_test` (see `badge_image_test.dart`), which is why there is no
  platform channel here. `instantiateCodec`'s `targetWidth`/`targetHeight`
  cannot do the *crop* — they scale, and a badge has to be square — but they
  do bound the decode, and both axes are scaled by one factor so the crop
  that follows is unaffected. Without them an ordinary 4000x3000 photo
  expands to 46 MB of RGBA on the way to a 256 px badge (measured: 1.3 MB
  with them, same result).
- **Font families are resolved by name by the platform, not by Flutter.**
  `TextStyle.fontFamily` is handed to the OS font manager, which is why
  `SeanceTheme.monoFallback` can name Menlo and Consolas without the app
  bundling either, and why the font picker (`ui/font_picker.dart`) can
  offer, below the fonts Séance bundles, any installed family that
  `services/system_fonts.dart` finds on disk. There
  is no Flutter API to *enumerate* installed fonts — the picker reads the
  `name` table out of the sfnt files in each desktop's font directories
  itself, which is also where `post.isFixedPitch` and the PANOSE proportion
  come from for the monospace filter.
- **window_manager hidden-at-launch (macOS)**: `MainFlutterWindow.order(_:relativeTo:)`
  calls `hiddenWindowAtLaunch()`, so the window stays invisible until Dart calls
  `windowManager.show()` — which `WindowStateService.restoreAndTrack()` (run in
  `main()` before `runApp`) always does, even when restoring fails. Don't remove
  either side without the other. The Windows runner shows the window on the
  first frame with `SW_SHOWNORMAL`, which cancels a pre-show maximize — that's
  why maximize/full-screen restore waits for the plugin's `show` event
  (WM_SHOWWINDOW, timer backstop) there. Windows geometry is also stored in
  *physical* pixels: window_manager scales bounds by the current monitor's
  ratio while screen_retriever scales each display by its own, so on mixed-DPI
  setups their "logical" spaces disagree — physical is the one space both map
  into exactly (ghost_desktop's `GhostWindowSnapshot` doc has the details).

- **The wide layout is the same window on every platform.** Its header
  (`HeaderToolbar`) and the server list's band beside it (`SidebarBand`)
  carry the title, Generate command and the sidebar and inspector
  buttons on Linux, Windows, macOS and tablets alike; keyboard chords
  differ per platform (`windowShortcuts`, `tabShortcuts`), nothing else
  does. Platform code below stays platform plumbing (titlebar, file
  panels, keychain), never a second UI: a feature lands in the shared
  Flutter UI or not at all. macOS only moves the header into its
  titlebar band and leaves room for the traffic lights; a tablet's
  header takes the status bar's inset.

- **The macOS integrated titlebar is macos_window_utils', not
  window_manager's.** The main window draws its header under an empty
  unified NSToolbar (a 52 pt band) over full-size content, as Poltergeist
  does. Three things hold it together. The runner hosts the Flutter view in
  `MacOSWindowUtilsViewController` (the package's passthrough code
  force-casts to it), with `SeanceFlutterViewController` inside so the
  accessibility guard stays. `MainFlutterWindowManipulator.start` resets the
  window to a standard titlebar, so `installMacosTitlebar` re-applies it
  from `main()` *before* `restoreAndTrack()` shows the hidden window. Never
  also pass `titleBarStyle` to window_manager: its `setTitleBarStyle`
  rewrites the same window properties. In full screen the runner hides the
  toolbar (AppKit would keep it in an opaque strip over the header) and
  reports it on `seance/window` from will-enter/will-exit *notifications*,
  because window_manager owns the window delegate. Controls inside the band
  take clicks only through `MacosToolbarPassthrough`; every other surface
  keeps below it (`ReserveMacosToolbarBand` above the navigator,
  `ClaimMacosToolbarBand` for the wide layout). The Settings window keeps a
  standard titlebar: the passthrough serves one window.

- **A second window is a second engine.** Flutter stable has no
  multi-window API (the framework's is `@internal`, master-channel only in
  3.47, and macOS admits a second view on one engine only after a private
  `enableMultiView`), so the Settings window is a second
  `FlutterViewController`/`FlView` with its own isolate, and everything it
  does crosses `seance/settings_link`, which the runners relay between the
  engines (`lib/services/settings_window.dart`). Two traps shaped the
  runners: on Linux, disposing an engine `eglTerminate`s the EGL display
  every engine in the process shares, which kills the app's window with a
  GLX `BadAccess` — so the settings window is hidden on close, never
  destroyed while the app runs; and `FlView` hooks its window's
  `delete-event` to ask Dart whether the *application* should quit — so the
  settings window's own handler, connected before the view, runs first.
  On macOS every engine makes itself the app delegate's termination
  handler, the last one started winning, so the window's isolate forwards
  exit requests to the app's (`RemoteSettingsBackend.requestAppExit`).
  On macOS the window's controller is `SeanceFlutterViewController`, for the
  accessibility guard (§3).

---

## 7. The seams (extend here, don't fork)

- `TerminalEngine` (`seance_core`) — bytes in (`feed`), user input stream out,
  `resize`. xterm backend in the app (`XtermTerminalEngine`); libghostty is the
  intended future backend (proposal M10). `HeadlessTerminalEngine` is for tests.
- `MasterKeyManager.loadOrCreateFromKeystore` — takes `hasExistingVault`,
  and that argument is load-bearing. A keystore reporting no key reads
  identically for a first run and for a read the OS refused; minting a fresh
  key in the second case makes every stored password and private key
  permanently undecryptable. The vault on disk is the tiebreaker. On macOS the
  realistic trigger is the login-keychain prompt being dismissed — ad-hoc
  signing binds the ACL to an exact code hash, so **every rebuild you install
  asks again**.
- `SandboxMigration` — copies an install's data out of the macOS App Sandbox
  container that older builds used. The whole tree is copied to a staging
  directory *beside* the destination and put in place with **one directory
  rename**, so what the app can see is all-or-nothing. That is load-bearing:
  a half-filled support directory is indistinguishable from one already in
  use, so the next launch would skip the migration and strand the remainder
  silently and forever. The container is copied, never moved.
  **A failed migration ends startup** (`SandboxMigrationFailure`) rather than
  letting the app continue — everything after that point writes, and the
  `deviceId` mint alone creates `settings.json`, which is enough to make the
  retry impossible. Refusing to launch is what keeps "quit and reopen" true.
- `SessionTransport` (`seance_core`) — what carries a session's bytes:
  `SshSession` (dartssh2) or `LocalShellSession` (a local pty). Four members —
  `resize`, `close`, `isClosed`, `onClosed` — and `close()` **owns disposing
  the engine**; `AppState._disposeSession` relies on that. A `TerminalSession`
  with a null `config` is a local shell; keep display reads going through
  `displayLabel` / `displayTarget` rather than reintroducing `config!`.
- `LocalPty` (`seance_core`) — one pseudo-terminal. `seance_core` is pure Dart
  and a pty needs native code, so the only implementation
  (`FlutterPtyLocalPty`, over `flutter_pty`) lives in the app and the launcher
  is injectable — `flutter test` runs on the host VM where the plugin's native
  library cannot be opened at all.
- `ConfigStore` / `VaultStore` / `HostKeyStore` — in-memory (tests) and JSON-file
  (app) impls; SQLite/drift is the documented future swap.
- `SyncApi` (pull/push) — `HttpSyncClient` in prod, `FakeServer` in tests.
- `InboxApi` (the command inbox's account side) — `HttpSyncClient` in
  prod, `_FakeInbox` in `seance_core/test/inbox_test.dart`. Apps and
  handled statuses sync as sealed records and are never deleted by a
  tombstone; an app's key lives in the vault as `inbox-key:<appId>`. See
  [docs/INBOX.md](docs/INBOX.md).
- `VaultRekeyJournal` (`file_stores.dart`) — crash recovery for a vault re-key,
  which changes the vault file and the OS keystore with no operation spanning
  both. `FileVaultStore` stages both generations to a `vault.json.rekey`
  sidecar before the keystore changes; `AppServices` settles against the key
  the keystore actually holds, at startup and on every unlock. Staging never
  writes `vault.json`, so a damaged or unmatched sidecar is moved aside rather
  than being allowed to wedge the vault. In-memory stores need none of it.
- `SettingsBackend` — everything the Settings screen reads and does.
  `LocalSettingsBackend` holds the logic (the assistant save's guards, the
  sync switches' rollbacks) over `AppState`, for the route and for the
  window's host; `RemoteSettingsBackend` forwards each call over the link
  from the settings window's isolate over `ghost_desktop`'s link engine. A
  new setting is a backend method plus a `SettingsLinkMethod` case, not an
  edit to `settings` from the screen — the window's `settings` is a copy.
- `ThemePalette` (`lib/theme/`) — the device's one editable theme: an
  accent, nullable ("Automatic") colour slots, status colours, an optional
  terminal block, a font family and a corner scale, stored as one JSON
  object in `settings.json` (device-local) and decoded leniently: a bad
  key costs only itself. The model, the builder and the Appearance editor
  now live in Planchette's `ghost_theme` package (design
  docs/design/ghost-theme.md, F4b PRs 1-3); `ui/appearance_settings.dart`
  wraps `GhostAppearanceSection` with Séance's layout, pickers and its own
  terminal text and colour-source settings;
  Séance's `lib/theme/*.dart` are compatibility shims plus
  `seanceThemeStyle`/`seanceThemePresets`/`seanceThemeCodec` (its
  `hasTerminal: true`, violet and comfortable binding) and `lib/theme.dart`
  is the `SeanceTheme`/`SeanceChrome`/`StatusColors` façade over
  `GhostTheme`/`GhostChrome`.
  `ThemePresets.all` are starting points copied in, recognised by value
  (`matchingPreset`); the first (Séance, every colour Automatic) must keep
  drawing the pre-theme look (the package's `theme_build_test.dart`, whose
  frozen `_legacyScheme` is the gate) and is what partial themes and
  extension-less host themes fall back to, while `ThemePresets.initial`
  (Terminal) is what a new device starts in and Reset puts back.
  `SeanceTheme.build` resolves Automatic slots from the sibling tables, or
  from the palette's own surface once it sets one. Hand-drawn corners opt
  in through `SeanceChrome.of(context, seanceThemeStyle).corner`; the
  MaterialApps rebuild from `AppState.appearance` /
  `RemoteSettingsBackend.appearance` only.
- `LlmProvider` — `AnthropicProvider` and `OpenAiCompatibleProvider` (the latter
  covers Ollama/LM Studio/etc. via `base_url`).
- `SystemFonts` — `SfntSystemFonts` reads the host's font directories,
  `NoSystemFonts` reports nothing (mobile, and tests that must not depend on
  what is installed on the machine running them).
- `ServerMark` — what a server's badge shows, resolved from `ServerConfig`'s
  `icon`/`iconEmoji`/`iconImage` (image, then emoji, then built-in glyph). The
  three are separate fields so an older build ignores the keys it does not know
  and still draws the glyph every mark keeps beside it; `ServerMark.stored` is
  the inverse, so an editor holds one mark and writes the three. Glyph names
  map to `IconData` in Planchette's `ghost_marks` package (re-exported by
  `ui/server_appearance.dart`), and only there, for both apps.
- `FamilyHue` (`lib/family_hues.dart`) is the colour vocabulary shared with
  Poltergeist (its D34): twelve hues, each with one meaning, painted on glyphs
  only. The file is byte-identical to Poltergeist's
  `lib/theme/family_hues.dart`, so change both together. A new glyph takes its
  colour from `FamilyPalette.of(context).glyph(hue)`, never an ad-hoc colour;
  file kinds come from ghost_ui's `ghost_file_kinds.dart`, fed by
  `ui/file_kinds.dart` (see
  [POLTERGEIST.md](docs/POLTERGEIST.md#the-colour-vocabulary)).
- Record model: `EncryptedRecord` is what the server sees (`kind` is *inside* the
  ciphertext); `DecryptedRecord` is app-side. Conflicts resolve by
  `Lww.resolve` = `(updatedAt, deviceId, seq)`; the server assigns `seq`.

---

## 8. Conventions

- Commit messages end with a co-author trailer and the session link, per repo
  convention. **Do not put a model identifier** in commits, code, or docs.
- Earlier design work used `claude/ssh-client-design-proposal-esejrg`.
  New work follows the shared implementation and review rules below.
  Push with `git push -u origin <branch>` and retry on network errors.
- Keep new code matching the surrounding style: small focused files, doc
  comments that explain *why*, `analyze` clean before committing.
- The assistant (LLM) is intentionally **always on** (personal tool) — there is
  no enable/disable flag by design. Keep the safety invariants: review-before-run
  on generated commands, no execution/file tools in chat, default-on redaction,
  scrollback treated as untrusted.

---

## 9. Deliberate v1 deviations from the proposal

Both are behind interfaces and swappable without touching callers:
- Client crypto uses the pure-Dart `cryptography` package, not libsodium FFI.
- The app's local store is JSON files, not SQLite/drift (the *server* uses
  SQLite). Chosen to avoid `build_runner` codegen for v1.

See [docs/STATUS.md](docs/STATUS.md) for the full list of known gaps and the
prioritized next-steps checklist.

<!-- shared-rules:start -->

## Working practices

- Follow explicit task instructions over the default workflow below.
- Writing the code is not finishing the task. A task is finished when
  its changes are merged to main through a PR that passed CI and review,
  or when the user explicitly accepts a different end state.
- Start every task on current code. Fetch first, then cut the task
  branch from origin/main — never from a stale local branch or an old
  checkout. To continue existing work, rebase or merge the latest
  origin/main into it before editing. Never overwrite existing work to
  update.
- Resolve ambiguity before making consequential changes. State low-risk
  assumptions; ask when scope, safety, or expected behavior is unclear.
- Decide procedural questions yourself, such as which PR a change goes
  in, whether to fold it in or follow up, and the order of steps. State
  the choice and continue; do not wait for an answer on them.
- Keep changes focused. Do not modify unrelated code, formatting, or comments.
- Prefer surgical edits over whole-file rewrites when the result is equivalent.
- Stage only intended files. Inspect the diff before committing.

## Communication

- Be concise, factual, and direct. Preserve necessary context and uncertainty.
- Avoid praise, motivational filler, emojis, and em dashes in new prose.
- Address the reader directly in user-facing copy.
- Report what was verified and what remains unverified. Never imply that an
  unavailable check passed.

## Code design

- Prefer early returns and shallow nesting. Separate logical blocks with
  blank lines.
- Use descriptive constants or enums for meaningful or repeated values.
  Use existing standard definitions for protocol/specification constants.
  Keep obvious, one-off values inline.
- Use enums for behavioral modes that would otherwise require ambiguous
  boolean arguments.
- Default members to private. Widen visibility only for required consumers,
  and review the change as an API design decision.
- Follow the repository's declared dependency boundaries. UI and controllers
  must use application services rather than directly accessing databases,
  subprocesses, sockets, or other low-level mechanisms.
- Encapsulate low-level mechanics behind domain-oriented interfaces.
- Reuse genuinely shared logic. Avoid speculative abstractions and layers
  that only forward calls.
- Prefer pure functions for business rules and immutable data where practical.
  Isolate side effects; document non-obvious state ownership or synchronization.
- Explain non-obvious intent, constraints, and tradeoffs in comments.
  Do not narrate obvious code. Add examples or diagrams when they clarify it.

## Validation and errors

- Validate untrusted input at entry points. Where practical, represent valid
  states in types and enforce persistent invariants in database schemas.
- Represent absence and failure explicitly.
- Use assertions for internal programming invariants, not external-input
  validation or required runtime error handling.
- Prefer explicit, actionable errors over silent failure or undocumented
  fallback. Document intentional recovery behavior.
- Never report a skipped or failed operation as successful.

## Bug fixes

1. Identify the root cause and define an observable success criterion.
2. Add a regression test and observe the relevant failure before fixing it.
3. Implement the fix and observe the test passing.
4. Check surrounding behavior for regressions and architectural consistency.

If an automated regression test is impractical, document the reproduction
and verification procedure. State any inability to reproduce the failure.

## Verification

- Run relevant tests and lint after changes.
- Choose coverage by affected behavior and risk, not patch size.
- Use integration or end-to-end tests for critical workflows and boundaries;
  test isolated business rules at the lowest effective level.
- Run broader suites for cross-cutting or high-risk changes, and the full
  required release checks before releasing.
- Validate the requested command, options, platform, and configuration.
  Unrelated green CI is not proof that the reported problem is fixed.
- Recheck after the final edit. Distinguish local checks from CI results.

## Commit messages

- Use a capitalized, imperative subject without a final period.
- Target 50 characters; never exceed 72.
- Separate the subject and body with one blank line.
- Wrap body text at 72 characters.
- Explain what changed and why. Leave implementation mechanics to the code.

## Implementation and review

Unless explicitly instructed otherwise:

1. Work on a focused branch cut from the latest origin/main and open a PR
   against main before reporting the task as done.
2. Inspect CI results and completed review feedback for the latest commit.
   A successful reviewer job does not mean the review found no problems.
3. Address important findings or explain why they do not apply. Handle minor
   findings according to the stopping rules below.
4. Evaluate each fix in the surrounding project, add regression coverage,
   and rerun affected checks before pushing.
5. Repeat until a stopping criterion is met.
6. Merge without asking again once the stopping criterion is met, required
   checks pass on the latest commit, and no unresolved blockers or required
   human review requests remain.

### Reviewer context limits

The automated PR reviewer does not see the user's original prompt or
conversation. It may suggest changes that go against or beyond what the
user asked for. Do not implement such suggestions. Note each conflict and
report it to the user at the end of the thread.

### Automated review stopping rules

Judge findings by verified impact, not the reviewer's severity label.
Important findings concern correctness, security, data loss, broken builds,
or materially degraded behavior/performance.

Track completed review rounds and consecutive rounds without important
findings. Reruns of the same revision and integration failures do not count.

- No applicable actionable feedback: finish immediately.
- First minor-only round: optionally fix worthwhile, low-risk findings.
  Do not manufacture another push merely to obtain another review.
- Two consecutive rounds without important findings: stop responding to
  automated nitpicks, even if actionable minor suggestions remain.
  Defer worthwhile leftovers rather than continuing the cycle.
- A confirmed important finding resets the minor-only streak. Address it
  and verify the fix before continuing.

After ten completed rounds, enter stabilization:

- Stop optional cleanup, refactoring, and nitpick fixes.
- One completed review without confirmed important findings is sufficient
  to finish, even if minor suggestions remain.
- Continue only for confirmed important defects. If resolving them stalls,
  report the blockers rather than continuing indefinitely.

These limits end optional automated-feedback work. They do not waive
confirmed blockers, unresolved human review requests, or required checks.

### Reviewer integration failures

Do not let GLM block a PR. Its run time grows with the diff, so a large
PR can exhaust its review budget, and each new push cancels the running
review. When GLM has not finished in time or has failed, pick one:

- Split the change into smaller PRs that GLM can review in time.
- Run an independent subagent review of the latest commit. Verify its
  findings against primary evidence, as for GLM findings.
- Merge when required checks pass and you are reasonably confident in
  the change.

A missing or failed review is never approval. Report which option you
took and the review gap rather than claiming review passed.

## Ending a task

- A task ends with its changes merged to main — not with code written,
  and not with a PR merely opened. An open PR is work in progress:
  monitor CI on the latest commit, address review findings per the
  stopping rules, and merge once the criteria are met.
- Never finish with uncommitted changes or unpushed commits in the
  worktree. Commit, push, and open or update the PR first.
- If a step is impossible (missing push access, CI failure, reviewer
  outage), report the exact blocker instead. Never present unreviewed or
  unmerged work as finished.
- Before finishing, confirm: the requested behavior is implemented
  without unrelated changes; relevant checks pass on the latest code;
  important review findings are addressed or rejected with reasons;
  deferred suggestions, remaining risks, and validation gaps are
  disclosed.
- The final response states where the work stands: branch, PR, CI
  status, review rounds completed, and whether it is merged.

<!-- shared-rules:end -->
