# shellcheck shell=bash
# Android helpers for the products' scripts/build.sh: find the SDK, and
# install a built APK on the connected device through adb.
# product-build-common.sh and Planchette's build.sh source this file.
# Planchette's runs under `set -e`, so every failure here is a return
# status the caller handles, never a failing bare command.

# An installed Android SDK is what separates "can build the APK" from a long
# doomed Gradle run; probe the usual locations like `flutter doctor` does.
detect_android_sdk() {
  local c
  for c in "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}" \
           "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    [[ -n "$c" && -d "$c/platforms" ]] && { echo "$c"; return 0; }
  done
  return 1
}

# Prints what `adb devices -l` reports under a heading, so a failed choice
# names the devices instead of leaving the reader to run adb by hand.
list_devices() {
  local adb="$1" heading="$2" listing
  listing="$("$adb" devices -l 2>/dev/null | sed -e '1d' -e '/^[[:space:]]*$/d')" || listing=""
  [[ -n "$listing" ]] || return 0
  echo "$heading" >&2
  printf '%s\n' "$listing" | sed 's/^/   /' >&2
}

# install_apk_on_device APK [RERUN_COMMAND]
#
# Installs APK, replacing an installed copy, on the one ready device that
# `adb devices` lists, through the SDK's adb or else the adb on PATH.
# ANDROID_SERIAL limits the choice to that device. With no device
# connected the install is skipped and the call succeeds. It fails when
# adb is missing or fails, every listed device is unauthorized or offline,
# several devices are ready, or the ANDROID_SERIAL device is not ready.
# A failed choice prints what `adb devices -l` reports and, after
# ANDROID_SERIAL=<serial>, RERUN_COMMAND: the caller's own command line,
# which defaults to the products' `scripts/build.sh apk --install`.
#
# Sets ANDROID_INSTALL_RESULT for a summary line: "installed -> <serial>",
# "install skipped (...)" or "install FAILED (...)".
# shellcheck disable=SC2034  # ANDROID_INSTALL_RESULT is the caller's to read
install_apk_on_device() {
  local apk="$1" adb=adb sdk devices serial state selected="" first_ready="" ready=0 unready=0
  local rerun="${2:-scripts/build.sh apk --install}"
  ANDROID_INSTALL_RESULT=""

  if sdk="$(detect_android_sdk)" && [[ -x "$sdk/platform-tools/adb" ]]; then
    adb="$sdk/platform-tools/adb"
  elif ! command -v adb >/dev/null 2>&1; then
    echo "!! adb not found; install the Android SDK platform tools" >&2
    ANDROID_INSTALL_RESULT="install FAILED (adb not found)"; return 1
  fi

  if ! devices="$("$adb" devices)"; then
    echo "!! adb devices failed; the connected devices are unknown" >&2
    ANDROID_INSTALL_RESULT="install FAILED (adb devices)"; return 1
  fi
  # Device lines are "<serial><TAB><state>"; the header and adb's daemon
  # notices have no tab. Windows' adb ends lines with CR.
  while IFS=$'\t' read -r serial state _; do
    state="${state%$'\r'}"
    [[ -n "$serial" && -n "$state" ]] || continue
    [[ -z "${ANDROID_SERIAL:-}" || "$serial" == "$ANDROID_SERIAL" ]] || continue
    if [[ "$state" == device ]]; then
      selected="$serial"
      [[ -n "$first_ready" ]] || first_ready="$serial"
      ready=$((ready + 1))
    else
      unready=$((unready + 1))
    fi
  done <<< "$devices"

  if [[ $ready -eq 0 ]]; then
    if [[ -n "${ANDROID_SERIAL:-}" || $unready -gt 0 ]]; then
      echo "!! no ready Android device${ANDROID_SERIAL:+ matches ANDROID_SERIAL=$ANDROID_SERIAL}; enable and authorize USB debugging, or reconnect the device" >&2
      list_devices "$adb" 'adb devices -l reports:'
      ANDROID_INSTALL_RESULT="install FAILED (device not ready)"; return 1
    fi
    echo ".. no Android device connected; $apk was not installed"
    ANDROID_INSTALL_RESULT="install skipped (no connected device)"; return 0
  fi
  if [[ $ready -gt 1 ]]; then
    echo "!! $ready Android devices are connected:" >&2
    list_devices "$adb" 'adb devices -l reports:'
    echo "   Set ANDROID_SERIAL to choose one, for example:" >&2
    echo "   ANDROID_SERIAL=$first_ready $rerun" >&2
    ANDROID_INSTALL_RESULT="install FAILED (several devices)"; return 1
  fi

  echo "-- adb install -r $apk on $selected"
  if ! "$adb" -s "$selected" install -r "$apk"; then
    echo "!! adb could not install $apk on $selected" >&2
    ANDROID_INSTALL_RESULT="install FAILED (adb install)"; return 1
  fi
  ANDROID_INSTALL_RESULT="installed -> $selected"
}
