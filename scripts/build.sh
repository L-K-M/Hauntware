#!/usr/bin/env bash
# Build every product feasible on this host and stage the products'
# artifacts under dist/.
#
# Usage:
#   scripts/build.sh                  # every product feasible on this host
#   scripts/build.sh seance           # only the named products (an
#                                     # explicit selection is mandatory)
#   scripts/build.sh --debug          # forward the debug build profile
#   scripts/build.sh --install        # build each product's app for this host
#                                     # and install it (macOS: /Applications,
#                                     # which then opens in the Finder), and
#                                     # its APK on the connected Android
#                                     # device (skipped when none is)
#   scripts/build.sh --check          # print the resolved config and run the
#                                     # copy-ledger check; build nothing
#
# Each product keeps its own build (planchette/scripts/build.sh and
# siblings) — this orchestrator runs them in sequence and unions their
# product-prefixed artifacts into dist/ (the same names
# scripts/release-manifest.txt expects on a release). The products are
# Planchette, Séance, Poltergeist and Klabautermann; Klabautermann's
# names carry the preview label until its v1 (docs/design/klabautermann,
# decision 16).
# A product whose build script is absent is skipped on a default run and
# fails when named explicitly; tool/toolchain feasibility inside a
# product stays that product's own decision (see each
# <product>/scripts/build.sh).
#
# Environment: HAUNTWARE_BUILD_ROOT overrides the repository root (used by
# the contract tests). Product builds run with HAUNTWARE_BUILD_ORCHESTRATED=1,
# so they leave revealing the result to this script: one Finder window for
# the whole run.
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${HAUNTWARE_BUILD_ROOT:-$(cd "$SELF_DIR/.." && pwd)}"
PRODUCTS="planchette seance poltergeist klabautermann"
DIST="$ROOT/dist"
MODE=release
CHECK=false
INSTALL=false
SELECTED=""

for argument in "$@"; do
  case "$argument" in
    --debug) MODE=debug ;;
    --check) CHECK=true ;;
    --install) INSTALL=true ;;
    --help|-h)
      sed -n '2,/^set -uo/p' "$SELF_DIR/build.sh" | sed 's/^# \?//;/^set -uo/d'
      exit 0 ;;
    planchette|seance|poltergeist|klabautermann) SELECTED="${SELECTED:+$SELECTED }$argument" ;;
    *)
      echo "Unknown argument: $argument" >&2
      echo "Try 'scripts/build.sh --help'." >&2
      exit 2 ;;
  esac
done

script_for() {
  printf '%s/%s/scripts/build.sh' "$ROOT" "$1"
}

if $CHECK; then
  echo "Host:  $(uname -s) $(uname -m)"
  echo "Mode:  $MODE"
  echo "Install: $($INSTALL && echo yes || echo no)"
  echo "Root:  $ROOT"
  echo "Dist:  $DIST"
  echo
  echo "Products:"
  for product in $PRODUCTS; do
    script="$(script_for "$product")"
    if [[ -f "$script" ]]; then
      echo "  $product  ready  ($product/scripts/build.sh)"
    else
      echo "  $product  missing  (no scripts/build.sh)"
    fi
  done
  echo
  echo "Tools (each product decides its own feasibility):"
  for tool in dart flutter docker; do
    found="$(command -v "$tool" 2>/dev/null || true)"
    echo "  $tool  ${found:-not found}"
  done
  echo
  echo "Checks:"
  echo "  shared ledger:"
  # HAUNTWARE_BUILD_ROOT can be a partial contract-test fixture, while the
  # ledger belongs to the checkout that owns this script.
  ledger_output="$(python3 "$SELF_DIR/check-shared-ledger.py" 2>&1)"
  ledger_status=$?
  printf '%s\n' "$ledger_output" | sed 's/^/    /'
  exit "$ledger_status"
fi

explicit=false
[[ -n "$SELECTED" ]] && explicit=true
WANTED="${SELECTED:-$PRODUCTS}"

RESULTS=()
FAILED=0
BUILT=0
for product in $WANTED; do
  script="$(script_for "$product")"
  if [[ ! -f "$script" ]]; then
    if $explicit; then
      echo "!! $product: no build script at $product/scripts/build.sh" >&2
      RESULTS+=("$product  FAILED (missing)")
      FAILED=$((FAILED + 1))
    else
      echo ".. skip $product (no build script)"
      RESULTS+=("$product  skipped")
    fi
    continue
  fi

  echo "== Building $product ($MODE) =="
  child_args=()
  [[ "$MODE" == debug ]] && child_args+=(--debug)
  $INSTALL && child_args+=(--install)
  if (cd "$ROOT/$product" &&
      HAUNTWARE_BUILD_ORCHESTRATED=1 scripts/build.sh ${child_args[@]+"${child_args[@]}"}); then
    RESULTS+=("$product  built")
    BUILT=$((BUILT + 1))
    if [[ -d "$ROOT/$product/dist" ]]; then
      mkdir -p "$DIST"
      cp -R "$ROOT/$product/dist/." "$DIST/"
    fi
  else
    RESULTS+=("$product  FAILED")
    FAILED=$((FAILED + 1))
  fi
done

echo
echo "Build summary ($MODE):"
for result in ${RESULTS[@]+"${RESULTS[@]}"}; do
  echo "  $result"
done
echo "Artifacts: $DIST"

if [[ $BUILT -gt 0 && "$(uname -s)" == Darwin ]]; then
  if $INSTALL; then open /Applications; else open "$DIST"; fi
fi

[[ $FAILED -eq 0 ]] || exit 1
exit 0
