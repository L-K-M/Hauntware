#!/usr/bin/env bash
# Compiles Séance's native view controller into the shared back buffer
# cache fixture (../../scripts/macos-surface-cache-fixture.m) and runs it.
# macOS only; --stock-engine runs the same checks without the controller's
# size guard and fails while Flutter has flutter/flutter#185394.
# The body is shared by the four products:
# ../../scripts/macos-native-fixtures.sh.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE_PRODUCT=seance
FIXTURE_APP=app/seance_app
FIXTURE_CONTROLLER=SeanceFlutterViewController

# shellcheck source=SCRIPTDIR/../../scripts/macos-native-fixtures.sh
source "$repo_root/../scripts/macos-native-fixtures.sh"
macos_surface_cache_fixture "$@"
