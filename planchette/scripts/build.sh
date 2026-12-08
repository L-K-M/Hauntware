#!/usr/bin/env bash
# Build the desktop app for this host, or an Android APK, under dist/.
# Usage: scripts/build.sh [--debug] [--install] [--flatpak] [app|android]
# --install additionally installs the app for the current user/host, and the
# APK on the connected Android device through adb (skipped when none is
# connected; ANDROID_SERIAL picks one of several). Without a named target,
# --install builds both, the APK where an Android SDK is found.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=SCRIPTDIR/../../scripts/android-common.sh
source "$root/../scripts/android-common.sh"
mode=release
install=false
flatpak=false
target=""
named=false
for argument in "$@"; do
  case "$argument" in
    --debug) mode=debug ;;
    --install) install=true ;;
    --flatpak) flatpak=true ;;
    app) named=true ;;
    android) named=true; target=android ;;
    --help|-h)
      echo 'Usage: scripts/build.sh [--debug] [--install] [--flatpak] [app|android]'
      exit 0 ;;
    *) echo "Unknown argument: $argument" >&2; exit 1 ;;
  esac
done
if [[ -z "$target" ]]; then
  case "$(uname -s)" in
  Darwin) target=macos ;;
  Linux) target=linux ;;
  MINGW*|MSYS*|CYGWIN*) target=windows ;;
  *) echo 'This host is not a supported desktop platform.' >&2; exit 1 ;;
  esac
fi
if [[ "$target" == android ]] && $flatpak; then
  echo '--flatpak requires a Linux desktop build.' >&2; exit 1
fi
command -v flutter >/dev/null || { echo 'Flutter is required.' >&2; exit 1; }
app="$root/app/planchette_app"

# Build and stage dist/planchette-android.apk; under --install, install it.
build_android() {
  [[ -d "$app/android" ]] || { echo 'Missing committed android scaffold.' >&2; exit 1; }
  (cd "$app" && flutter pub get && flutter build apk "--$mode")
  local destination="$root/dist/planchette-android.apk"
  mkdir -p "$root/dist"
  cp "$app/build/app/outputs/flutter-apk/app-$mode.apk" "$destination"
  echo "Built $destination"
  if $install; then
    install_apk_on_device "$destination" 'scripts/build.sh android --install'
  fi
}

if [[ "$target" == android ]]; then
  build_android
  exit 0
fi
[[ -d "$app/$target" ]] || { echo "Missing committed $target scaffold." >&2; exit 1; }
configuration=Release
[[ "$mode" == debug ]] && configuration=Debug
# Xcode re-signs an existing .app only when one of its own inputs changed,
# but Flutter's embed phase rewrites App.framework afterwards, so an
# incremental build can keep a stale seal and the old bundle date. Start
# from a fresh bundle; compiled code stays cached.
if [[ "$target" == macos ]]; then
  rm -rf "$app/build/macos/Build/Products/$configuration/Planchette.app"
fi
(
  cd "$app"
  flutter pub get
  flutter build "$target" "--$mode"
)
mkdir -p "$root/dist"
case "$target" in
  macos)
    source="$app/build/macos/Build/Products/$configuration/Planchette.app"
    destination="$root/dist/Planchette.app"
    rm -rf "$destination"
    ditto "$source" "$destination"
    if $install; then
      # Replace, never merge: ditto over an existing bundle keeps stale
      # files, and LaunchServices keeps the old registration for the path
      # (the app then fails to open with -10810). Same as Séance and
      # Poltergeist.
      rm -rf /Applications/Planchette.app
      ditto "$destination" /Applications/Planchette.app
      lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
      if [[ -x "$lsregister" ]]; then
        "$lsregister" -f /Applications/Planchette.app >/dev/null 2>&1 || true
      fi
      echo 'Installed /Applications/Planchette.app'
    fi ;;
  linux)
    source="$app/build/linux/x64/$mode/bundle"
    destination="$root/dist/planchette-linux-x64"
    rm -rf "$destination"
    cp -R "$source" "$destination"
    cp "$root/media-sources/icon.png" "$destination/planchette.png"
    if [[ "$mode" == release ]]; then
      "$root/scripts/package-linux.sh" --bundle "$source" --appimage=best-effort
    elif $flatpak; then
      "$root/scripts/package-linux.sh" --bundle "$source" --skip-appimage
    fi
    if $flatpak; then
      "$root/scripts/build-flatpak.sh" "$(find "$root/dist" -maxdepth 1 -type f -name 'planchette_*.deb' -printf '%T@\t%p\n' | sort -rn | head -n1 | cut -f2-)"
    fi
    if $install; then
      installed="$HOME/.local/opt/planchette"
      mkdir -p "$HOME/.local/opt" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/256x256/apps"
      rm -rf "$installed"
      cp -R "$destination" "$installed"
      cp "$root/media-sources/icon.png" "$HOME/.local/share/icons/hicolor/256x256/apps/planchette.png"
      rm -f "$HOME/.local/share/applications/com.lkm.planchette_app.desktop"
      # Repoint any saved default-handler association to the renamed desktop file.
      for mf in "$HOME/.config/mimeapps.list" "$HOME/.local/share/applications/mimeapps.list"; do
        sed -i --follow-symlinks 's/com\.lkm\.planchette_app\.desktop/ch.lkmc.planchette.desktop/g' "$mf" 2>/dev/null || true
      done
      cat > "$HOME/.local/share/applications/ch.lkmc.planchette.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Planchette
GenericName=Text Editor
Exec="$installed/planchette" %F
Icon=planchette
Terminal=false
Categories=Utility;TextEditor;
MimeType=text/plain;text/x-source;
StartupWMClass=Ch.lkmc.planchette
DESKTOP
      if command -v update-desktop-database >/dev/null; then
        update-desktop-database "$HOME/.local/share/applications"
      fi
      echo "Installed $installed"
    fi ;;
  windows)
    configuration=Release
    [[ "$mode" == debug ]] && configuration=Debug
    source="$app/build/windows/x64/runner/$configuration"
    destination="$root/dist/planchette-windows-x64"
    rm -rf "$destination"
    cp -R "$source" "$destination"
    if $install; then
      echo 'The Windows build is portable. Run dist/planchette-windows-x64/planchette.exe.'
    fi ;;
esac
echo "Built $destination"

# A bare --install covers the phone too: build the APK and install it on the
# connected device, where an Android SDK is found.
if $install && ! $named; then
  if detect_android_sdk >/dev/null; then
    build_android
  else
    echo 'Skipped the APK: no Android SDK found (set ANDROID_SDK_ROOT).'
  fi
fi
