#!/usr/bin/env bash
# Contract checks for the root CI/release infrastructure. Run in CI
# (the `contracts` job) and locally; exits non-zero on any violation.
#
# Checks:
#   1. every job in every root workflow carries a job-level
#      `timeout-minutes` (a stuck runner must cost red, not forever),
#   2. every `uses:` is pinned — immutable SHAs on the publish path
#      (release.yml), version tags elsewhere, matching the subtree
#      workflows' pinning convention,
#   3. release assets and scripts/release-manifest.txt cover each
#      other: every manifest entry is attached by some release leg,
#      and every asset a leg attaches (`files:` in release.yml) has
#      a manifest entry — the manifest header's own promise,
#   4. all tracked helper scripts pass `bash -n`,
#   5. scripts/test.sh and this script are executable,
#   6. the preserved-history gate and the root release_version contract
#      are wired into the workflows (full-history checkouts where the
#      gate runs; check-tag/check-order at the release gate),
#   7. the shared GLM workflow stays byte-identical to the fleet
#      canonical (the poltergeist copy — the evolved variant carrying
#      the bounded retry and unfinished-review report),
#   8. multi-line run scripts in jobs that can run on Windows name
#      their shell (Windows otherwise runs them under PowerShell),
#   9. release.yml grants packages: write to the docker job only
#      (least-privilege tokens: only that job pushes to GHCR), and that
#      job pushes after the release gates and before the publish,
#  10. the checksum job drops a stale SHA256SUMS before recomputing,
#      so re-running it stays idempotent,
#  11. all Android client legs verify the built APK's version code,
#  12. PR product-job selection follows every cross-product read,
#  13. every app's Android manifest opts out of backup and transfer
#      (the Keystore key that seals the vault is never backed up),
#  14. every Planchette Flutter package is analyzed and tested by CI,
#      the release gate and scripts/test.sh,
#  15. no checkout leaves the job token in .git/config.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0
err() { echo "!! $*" >&2; fail=1; }

# --- 1. Job-level timeouts ------------------------------------------------
# A job header is a 2-space-indented key under `jobs:`; a job-level
# timeout sits at 4 spaces. Step-level timeouts (8+ spaces) do not
# count — they bound one step, not the runner.
for wf in .github/workflows/*.yml; do
  awk -v file="$wf" '
    /^jobs:/ { injobs = 1; next }
    injobs && /^[^ ]/ { injobs = 0 }
    injobs && /^  [A-Za-z0-9_-]+:/ {
      if (job != "" && !seen) {
        printf "!! %s: job %s has no timeout-minutes\n", file, job > "/dev/stderr"
        bad = 1
      }
      job = $1; sub(/:.*/, "", job); seen = 0
      next
    }
    injobs && /^    timeout-minutes:/ { seen = 1 }
    END {
      if (job != "" && !seen) {
        printf "!! %s: job %s has no timeout-minutes\n", file, job > "/dev/stderr"
        bad = 1
      }
      exit bad
    }
  ' "$wf" || fail=1
done

# --- 2. Pinned actions ----------------------------------------------------
for wf in .github/workflows/*.yml; do
  while IFS= read -r line; do
    ref="${line##*@}"
    case "$(basename "$wf")" in
      release.yml)
        # The publish path must not follow a mutable tag.
        [[ "$ref" =~ ^[0-9a-f]{40}$ ]] ||
          err "$wf: unpinned action ref on the publish path: $line"
        ;;
      *)
        [[ "$ref" =~ ^(v[0-9]+(\.[0-9]+)*|[0-9a-f]{40})$ ]] ||
          err "$wf: unpinned action ref: $line"
        ;;
    esac
  done < <(grep -oE 'uses: [^ #]+@[^ #]+' "$wf" | sed 's/^uses: //')
done

# --- 3. Manifest and attached assets cover each other ----------------------
# Collect every asset-looking name or template the workflow produces —
# literal `files:` lines and matrix `files: |` lists — then match each
# manifest entry against them. `${{ matrix.X }}` templates behave like
# `*` for the match (their expansion set is the leg's declared files).
# `${{…}}` expressions normalize to `*` first, so templated entries
# like `seance-sync-${{ matrix.platform }}.tar.gz` cover their
# expansion set rather than breaking the literal match.
mapfile -t candidates < <(
  sed -E 's/\$\{\{[^}]*\}\}/*/g' .github/workflows/release.yml |
    grep -oE '[A-Za-z0-9_.*+-]+\.(apk|tar\.gz|zip|ipa|deb|rpm|AppImage|flatpak)' |
    sort -u
)
missing=0
while IFS= read -r pattern; do
  [[ -z "$pattern" || "$pattern" =~ ^# ]] && continue
  covered=0
  for candidate in "${candidates[@]}"; do
    # shellcheck disable=SC2053
    [[ "$pattern" == $candidate ]] && { covered=1; break; }
  done
  [[ "$covered" -eq 1 ]] ||
    { err "release-manifest entry not attached by any leg: $pattern"; missing=1; }
done < scripts/release-manifest.txt
[[ "${#candidates[@]}" -gt 0 ]] || err "no asset candidates found in release.yml"

# The reverse promise (the manifest header's own contract): every asset
# name or glob a leg attaches through a `files:` stanza must be covered
# by a manifest entry — an asset the floor does not know about would
# publish outside the rehearsed, checksummed set. `files:` may be an
# inline value, a block scalar (`|`, one name per line) or a YAML list
# (`- name`). Templates normalize to `*`; `files: ${{ matrix.files }}`
# becomes bare `*` and is dropped, because the matrix stanzas it
# expands to are read directly. Any file name counts, whatever its
# extension, so a new asset type cannot slip past.
mapfile -t attached < <(
  awk '
    /^ *files:/ {
      key_indent = match($0, /[^ ]/) - 1
      value = $0
      sub(/^ *files: */, "", value)
      mode = (value ~ /^[|>]/) ? "block" : (value == "" ? "list" : "")
      if (mode == "") print value
      next
    }
    mode != "" {
      indent = match($0, /[^ ]/) - 1
      if ($0 ~ /[^ ]/ && mode == "list" && $1 == "-" && indent >= key_indent) {
        print $2
        next
      }
      if ($0 ~ /[^ ]/ && mode == "block" && indent > key_indent) {
        print $1
        next
      }
      mode = ""
    }
  ' .github/workflows/release.yml |
    sed -E 's/\$\{\{[^}]*\}\}/*/g; s/^["'"'"']//; s/["'"'"']$//' |
    awk '$0 != "*" && $0 ~ /\./' |
    sort -u
)
uncovered=0
for name in "${attached[@]}"; do
  covered=0
  while IFS= read -r pattern; do
    [[ -z "$pattern" || "$pattern" =~ ^# ]] && continue
    # shellcheck disable=SC2053
    if [[ "$name" == $pattern || "$pattern" == $name ]]; then
      covered=1
      break
    fi
  done < scripts/release-manifest.txt
  [[ "$covered" -eq 1 ]] ||
    { err "leg asset not covered by any manifest entry: $name"; uncovered=1; }
done
[[ "${#attached[@]}" -gt 0 ]] || err "no attached assets found in release.yml files: stanzas"

# --- 4. Shell syntax on helper scripts ------------------------------------
while IFS= read -r script; do
  bash -n "$script" || err "bash -n failed: $script"
done < <(find scripts -name '*.sh' -type f)

# --- 5. Executable bits ----------------------------------------------------
for script in scripts/test.sh scripts/check-workflows.sh; do
  [[ -x "$script" ]] || err "not executable: $script (chmod +x)"
done

# --- 6. History gate + root version contract -------------------------------
for wf in ci release; do
  grep -q 'python3 scripts/check-history.py' ".github/workflows/$wf.yml" ||
    err "$wf.yml must run scripts/check-history.py (preserved-history gate)"
done
# The gate walks the whole imported graph; the checkouts that run it must
# fetch every M0-era object, not a shallow tip.
grep -q 'fetch-depth: 0' .github/workflows/ci.yml ||
  err "ci.yml must fetch full history for the preserved-history gate"
grep -q 'fetch-depth: 0' .github/workflows/release.yml ||
  err "release.yml must fetch full history for the preserved-history gate"
# The release gate defers version semantics to the root tool (the root
# `hauntware` manifest is the first RELEASE_PUBSPEC); a re-implemented
# shell scan must not creep back in.
grep -q 'tool/release_version/bin/release_version.dart' \
  .github/workflows/release.yml ||
  err "release.yml must verify versions via the root release_version tool"
# The sync fixture resolves seance_core's rootUri against the
# package_config file, not the shell's working directory — the self-test
# pins relative/absolute/encoded URI handling and the missing-anchor
# fail-closed path, so a regression cannot silently build the wrong
# Docker context again.
grep -q 'resolve-package-root.py' .github/workflows/ci.yml ||
  err "ci.yml sync fixture must resolve seance_core via scripts/resolve-package-root.py"
python3 scripts/resolve-package-root.py --self-test ||
  err "resolve-package-root self-test failed"

# --- 7. GLM canonical identity ---------------------------------------------
cmp -s .github/workflows/zai-code-review.yml \
       poltergeist/.github/workflows/zai-code-review.yml ||
  err "zai-code-review.yml differs from the fleet canonical (poltergeist/)"

# --- 8. Windows legs run bash scripts under bash ----------------------------
python3 scripts/check-windows-shells.py --self-test ||
  err "check-windows-shells self-test failed"
python3 scripts/check-windows-shells.py .github/workflows/*.yml ||
  err "a Windows-capable job runs a multi-line script without shell:"

# --- 9. Least-privilege release tokens --------------------------------------
# Only the docker job pushes to GHCR, so a `packages: write` grant may
# appear exactly once in release.yml — in that job's block, nowhere else
# (workflow-level defaults included). A second occurrence would hand
# image-push rights to a job that never uses them. The pattern matches
# grant lines only (an optional trailing comment), not prose that
# mentions the permission.
package_writes="$(
  grep -cE '^[[:space:]]*packages: write([[:space:]]#.*)?$' \
    .github/workflows/release.yml || true
)"
docker_package_writes="$(
  awk '
    $0 == "  docker:" { inside = 1; next }
    inside && /^  [A-Za-z0-9_-]+:/ { inside = 0 }
    inside && /^[[:space:]]*packages: write([[:space:]]#.*)?$/ { n++ }
    END { print n + 0 }
  ' .github/workflows/release.yml
)"
[[ "$package_writes" -eq 1 && "$docker_package_writes" -eq 1 ]] ||
  err "release.yml must grant packages: write to the docker job only (found $package_writes, $docker_package_writes in docker)"
# A pushed image is public at once, so the push waits for the sums
# job's floor and checksum gates, and the release goes public only
# after the push.
job_needs() {
  awk -v job="$1" -v dep="$2" '
    $0 == "  " job ":" { inside = 1; next }
    inside && /^  [A-Za-z0-9_-]+:/ { inside = 0 }
    inside && /^    needs:/ { needs = 1; next }
    inside && needs && /^    [A-Za-z]/ { needs = 0 }
    inside && needs && $0 ~ "^      - " dep "$" { found = 1 }
    END { exit !found }
  ' .github/workflows/release.yml
}
job_needs docker sums ||
  err "release.yml docker job must need sums (no image before the release gates)"
job_needs publish docker ||
  err "release.yml publish job must need docker"

# --- 10. Re-runnable checksum job ------------------------------------------
# The sums job downloads the draft's assets before recomputing
# SHA256SUMS; a stale sums asset from a failed attempt must be dropped
# first, or the re-run folds it into the new sums and fails the verify
# bijection on every retry.
grep -q 'rm -f "$assets_dir/SHA256SUMS"' .github/workflows/release.yml ||
  err "release.yml sums job must drop a stale SHA256SUMS before computing sums"

# --- 11. Android legs verify the APK version code ---------------------------
# All APK legs must prove Gradle consumed the synchronized pubspec
# version code in the real APK (Poltergeist's mechanism), so a stale
# build cannot ship an APK that refuses to upgrade in place.
# awk matches by itself: `| grep -q` would exit at the first hit and,
# under pipefail, the SIGPIPE awk gets would fail a passing check.
for leg in client_planchette client_seance client_poltergeist client_klabautermann; do
  awk -v leg="$leg" '
    $0 == "  " leg ":" { inside = 1; next }
    inside && /^  [A-Za-z0-9_-]+:/ { inside = 0 }
    inside && /verify-android-version\.sh/ { found = 1 }
    END { exit !found }
  ' .github/workflows/release.yml ||
    err "release.yml $leg must verify the APK version code (verify-android-version.sh)"
done

# --- 14. Planchette Flutter package lists ------------------------------------
# ci.yml, release.yml's gate and scripts/test.sh each list the shared
# Flutter packages by hand; a package missing from one list ships
# untested from that path. Every package that depends on the Flutter SDK
# must appear in all three.
for pubspec in planchette/packages/*/pubspec.yaml; do
  grep -qE '^[[:space:]]+sdk:[[:space:]]+flutter' "$pubspec" || continue
  package="$(basename "$(dirname "$pubspec")")"
  grep -qxF "        working-directory: planchette/packages/$package" \
    .github/workflows/ci.yml ||
    err "ci.yml planchette_flutter must analyze and test $package"
  grep -qF "(cd planchette/packages/$package && flutter analyze --no-pub && flutter test --no-pub)" \
    .github/workflows/release.yml ||
    err "release.yml test gate must analyze and test $package"
  # The analyze loop is the `for dir in ...; do` list whose body runs
  # flutter analyze.
  awk -v want="packages/$package" '
    /for dir in / { list = ""; collecting = 1 }
    collecting { list = list " " $0 }
    collecting && /; do$/ { collecting = 0; next }
    /run flutter analyze/ && list != "" {
      n = split(list, words, /[[:space:]\\]+/)
      for (i = 1; i <= n; i++) if (words[i] == want) found = 1
    }
    END { exit !found }
  ' scripts/test.sh ||
    err "scripts/test.sh must analyze and test planchette/$package"
done

# --- 15. Checkouts drop the job token ---------------------------------------
# actions/checkout otherwise writes the job token into .git/config, where
# every later step (pub build hooks, Gradle, CocoaPods) can read it; in
# release.yml that token can write releases. No workflow pushes with git,
# and the repo is public, so origin fetches still work without it. The
# option must be the first `with:` key right after the uses line.
for wf in .github/workflows/*.yml; do
  awk -v file="$wf" '
    checkout == 1 { checkout = ($0 ~ /^ +with:$/) ? 2 : 3 }
    checkout == 2 && /^ +with:$/ { next }
    checkout == 2 {
      if ($0 !~ /^ +persist-credentials: false$/) checkout = 3
      else checkout = 0
    }
    checkout == 3 {
      printf "!! %s:%d: actions/checkout must set persist-credentials: false\n", file, line > "/dev/stderr"
      bad = 1
      checkout = 0
    }
    /- uses: actions\/checkout@/ { checkout = 1; line = NR }
    END { exit bad }
  ' "$wf" || fail=1
done

# --- 12. PR product-job selection -------------------------------------------
# ci.yml skips a product's jobs on PRs that cannot reach it. A product
# file naming another product's path outside pub (a fixture mount, a
# relative script call) must select the reader too, or a PR could break
# that product unseen until main runs.
python3 scripts/ci-affected-products.py --self-test ||
  err "ci-affected-products self-test failed"
python3 scripts/ci-affected-products.py --check-references ||
  err "a cross-product file read is missing from ci-affected-products.py"

# --- 13. Android backup stays off -------------------------------------------
# Every app seals its saved credentials with an Android Keystore key that
# no backup carries. A restored or transferred copy would bring back a
# vault nothing can open and a device id two devices then share, so each
# manifest opts out of Auto Backup and of device-to-device transfer.
for manifest in */app/*/android/app/src/main/AndroidManifest.xml; do
  for attribute in \
    'android:allowBackup="false"' \
    'android:fullBackupContent="false"' \
    'android:dataExtractionRules="@xml/data_extraction_rules"'; do
    grep -qF "$attribute" "$manifest" ||
      err "$manifest must set $attribute"
  done
  rules="${manifest%/AndroidManifest.xml}/res/xml/data_extraction_rules.xml"
  if [[ ! -f "$rules" ]]; then
    err "$rules is missing"
    continue
  fi
  for section in cloud-backup device-transfer; do
    for domain in root file database sharedpref external; do
      awk -v section="$section" -v domain="$domain" '
        $0 ~ "<" section ">" { inside = 1; next }
        $0 ~ "</" section ">" { inside = 0 }
        inside && $0 ~ "<exclude domain=\"" domain "\" path=\"\\.\"" { found = 1 }
        END { exit !found }
      ' "$rules" ||
        err "$rules must exclude the $domain domain from $section"
    done
  done
done

if [[ "$fail" -ne 0 || "$missing" -ne 0 || "$uncovered" -ne 0 ]]; then
  echo "workflow contract checks FAILED" >&2
  exit 1
fi
echo "workflow contract checks passed"
