# Planchette

A focused text editor, and the shared editor foundation for
[Poltergeist](https://github.com/L-K-M/Poltergeist),
[Séance](https://github.com/L-K-M/Seance) and
[Klabautermann](../klabautermann/).

> [!IMPORTANT]
> LLM disclosure: This codebase was written with substantial help from large language models: AI coding agents working from the [`AGENTS.md`](AGENTS.md) brief in this repo.

*The pointer that spells it out.*

**Current version:** v<!-- version -->1.10.0<!-- /version --> · [Releases](https://github.com/L-K-M/Hauntware/releases) (`planchette-*` assets)

Planchette edits UTF-8 text, configuration files, and scripts. Its
standalone app provides document tabs, Open/New/Save/Save As,
find and replace, syntax highlighting, line numbers, and protection against
accidental loss of unsaved changes. The same editing surface is embedded in
the three host apps, which retain their own remote-file workflows.

On desktop, **File > Open Folder** adds a resizable browser beside the editor tabs.
**Open Containing Folder** adds it to an existing file window. Opening a file
directly starts with the editor alone.

**File > Open Server** connects to servers from your encrypted suite catalog.
Sign in with your existing sync account; credential import is optional.
Files load on demand over SSH/SFTP. Save writes a durable local copy, then
uploads with remote-change checks. Failed uploads stay marked as pending;
**Recover Remote Edits** reopens them after restart, including while offline.
**Save a Local Copy** exports the buffer without changing its remote target.

## Development

Use Flutter 3.47.2 or newer; CI is pinned to 3.47.2. The pure core package
needs only Dart 3.12 or newer. See [AGENTS.md](AGENTS.md) for package tests.

```sh
cd app/planchette_app
flutter pub get
flutter run -d macos   # or linux / windows
```

From the repository root, `scripts/build.sh` builds and stages the current
desktop platform under `dist/`. Add `--install` to install on macOS or Linux;
the Windows build is portable. `--install` also builds the Android APK where an
Android SDK is found and installs it on the connected device.

The standalone app targets Android, macOS, Linux, and Windows. Server
workspaces, on the desktop and on Android, use an optional existing sync
account. It has no telemetry. Once per
launch it asks GitHub whether a newer release exists, as the sibling apps do,
and shows a banner when one does; nothing is downloaded until you choose to
update, and Settings › About › Check for updates turns the check off.

### Android

Install `planchette-android.apk` from a suite release. Open and Save As use
Android's system document picker, including its local and cloud providers.
The Commands button opens the same command palette as the desktop app, and
the gear opens Settings. Open Server… lists the servers of your Séance sync
account, as Séance, Poltergeist and Klabautermann do on Android, and edits
their files over SSH; Open Folder stays a desktop command. With nothing
unsaved, Back leaves the app as other Android apps do. With unsaved documents,
Back first keeps them for the next launch, or asks to save them when Keep
unsaved changes when quitting is off; with that setting off, removing the task
or the system ending the app loses unsaved changes.

Provider saves check the original digest and verify the written bytes.
Providers cannot guarantee atomic replacement. If a write fails or the app
stops during it, restart Planchette to open the retained original, then use
Save As. Recovery copies stay in private app storage and are excluded from
Android backup.

Build locally with `scripts/build.sh android`; add `--install` to install
through `adb`. With no device connected the APK stays in `dist/`; with
several, set `ANDROID_SERIAL` to one serial from `adb devices`. The release
APK uses a committed public sideload key, like
Séance and Poltergeist. It permits in-place upgrades but does not authenticate
the publisher. Download APKs from this repository's releases.

## Shared packages

| Package | Purpose |
|---|---|
| `planchette_core` | Syntax, search, UTF-8 document metadata, and guarded file writes, without Flutter |
| `planchette_editor` | The reusable Flutter editing controller and surface |

Changes to these packages reach Poltergeist, Séance and Klabautermann
through reviewed dependency updates. [Architecture](docs/ARCHITECTURE.md)
describes ownership, host adapters, and file-safety contracts.
[Status](docs/STATUS.md) records the checks actually completed and current
limitations.

The editor accepts UTF-8 files up to 4 MiB. Syntax highlighting is disabled
above 200,000 characters to keep editing responsive. It preserves UTF-8 BOM
and dominant line-ending metadata; it does not preserve each mixed line
ending independently. External-change guards are best-effort filesystem
checks, not a lock on other programs.

## License

[Unlicense](LICENSE), matching the rest of the suite. Initial editor
code was extracted from Poltergeist and Séance; provenance is recorded in
the architecture document. The bundled engine, packages and fonts keep
their own licenses; see the suite's [License section](../README.md#license).
