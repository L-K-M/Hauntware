# D12 benchmark checker (08 §6)

Offline evaluation of Poltergeist's D12 performance budgets. The CI
`bench` job (08 §8) produces the inputs; this checker only
consumes files, prints an honest table plus notices, and exits with the
plan's status. The
tier-A scenarios P3/P5/P7 are `landed: true` under a populated
`calibratedFingerprint` — they crossed both gates on 2026-09-17 (owner
decision on STATUS item 22; provenance under "Tier-A calibration and
the landed flip" below) — and the tier-B scenarios P1/P2/P4 are
`landed: true` since the M9 enforcement flip (2026-09-22): the trend
gate compares each run's median against the committed baseline and
fails a > 25 % regression once `BENCH_ENFORCE_B` is set. P6 stays
`landed: false` — its suite only ever produced insufficient-frame
error rows, so no honest median exists to trend against; the checker
reports its rows but never judges them. The tier-B baseline **is**
committed
(`tier-b-baseline.json`, measured from real main-branch bench artifacts —
provenance below), so a declared tier-B scope runs the per-run
fingerprint-drift evaluation plus per-scenario trend lines.

The tier-A collector job pins standalone Dart to `3.13.4`, matching
`budgets.json`'s recorded calibration. A floating `stable` SDK can turn
every tier-A comparison into a controlled-axis drift skip when a patch
release arrives. Change this benchmark runtime only with a deliberate
calibration update; ordinary Dart CI continues to test the latest stable
SDK. The workflow contract tests require the exact pin to match the
calibration's version.

## Invocation

```
dart run test/benchmarks/check.dart --results <bench-results.json> \
    --tiers a|b|ab [--budgets <path>] [--baseline <path>] \
    [--drift-state <path>] [--update-drift-state]
```

Exit codes: `0` success (including soft overruns and drift skips that 08
§6 keeps non-failing), `1` graded failure (missing/errored expected
scenario in every mode; overruns/drift once the tier's enforcement flag
is set — and a declared tier whose baseline file is absent once that
tier is enforced), `64` usage, `65` malformed input documents (including
files that are not valid UTF-8), `74` IO errors.

`BENCH_ENFORCE_A` / `BENCH_ENFORCE_B` (environment) carry the two tiers'
separate enforcement semantics (08 §6). Accepted values are
`0`/`false`/unset and `1`/`true`; anything else is a usage error — an
unexpected value never silently reads as unenforced.

## Input documents

All JSON, versioned by a `schema` string. These are D12-specific formats;
they deliberately do not reuse or alter the M0 evidence envelope in
`packages/poltergeist_bench` (different schema, validator, provenance).

**`budgets.json`** — the committed P1–P7 catalog mirroring 02 §12:
per-scenario `tier`, `operator` (`lessThan`/`atMost`/`atLeast` — the
exact boundary operators of 02 §12), `value`, `unit`,
`minimumRepetitions` (P3: 5 per 07 §3.4's median-of-≥5 warm runs; all
other scenarios: 3 per 08 §6's in-job repetition floor), `landed`, plus
the tier-A calibration. Scenario config is a **per-scenario** axis: in
schema `poltergeist-d12-budgets-2` (the committed canonical form) each
tier-A scenario carries its own `calibratedScenarioConfig` — required
when landed, because a budget measured under an unrecorded config could
never be honestly compared — and the singular `calibratedFingerprint`
records only the common controlled axes (null until a real calibration
run records it; a landed tier-A scenario with a null calibration is
rejected). The legacy schema `-1` (a singular
calibratedFingerprint.scenarioConfig) remains readable: its config,
when present, calibrates every tier-A scenario, with a loud deprecation
notice; a `-1` file carrying `calibratedScenarioConfig` (or a `-2`
calibration claiming a job-wide config) is rejected as a mixed form.

**bench-results.json** — one job's observations: rows of
`{scenario, repetition, status, value?, unit?, error?, fingerprint}`.
The repetition index is part of the aggregation key: duplicates are
rejected, and the tier comparison uses the median of the per-repetition
values. `status: "error"` rows are kept and reported, never silently
dropped — and an errored repetition of an expected scenario fails the
run in every mode, with the repetition and message attributed in the
failure line; successful siblings cannot hide it. An empty `rows` list
is a valid, fully unobserved job (no fingerprint is fabricated for it):
it yields the honest no-budgets-evaluated outcome when nothing is
landed, and explicit missing-scenario failures when something is. Rows
must share one environment fingerprint **per tier** — within a tier,
every axis except `scenarioConfig` (two runtimes in one tier are two
measurement classes). Across tiers only the machine axes `runnerImage`,
`arch`, and `cpuModel` must agree (two machines in one job are two
environments); the runtime axes differ per tier by construction — tier
A runs standalone Dart AOT collectors, tier B runs inside the Flutter
engine under profile mode, so `dartVersion`, `flutterVersion`, and
`mode` never carry the same values and one `--tiers ab` job writes both
sets into this file. The runtime axes are instead validated per store:
row eligibility filters non-AOT/non-profile rows as ineligible with a
loud notice, and the calibration/baseline must record their tier's
runtime. `scenarioConfig` is
agreed **per scenario**: one scenario's repetitions must share one
config (conflicting configs are a malformed measurement set, exit 65),
while distinct scenarios may carry distinct configs in the one results
file — each landed tier-A scenario is compared against its own
calibrated config, never another scenario's, so two config-carrying
scenarios coexist in one file and both still compare.

**tier-B baseline** (`tier-b-baseline.json`, committed) — per-scenario
medians under one
fingerprint, plus each entry's own `scenarioConfig`: the config its
median was measured under. In schema
`poltergeist-d12-baseline-2` (the committed canonical form) every entry
must carry the key explicitly — `null` records a config-free collector;
an absent key is ambiguous and rejected. A run compares a scenario only
against the entry recording the same config: a recorded-but-different
config is a loud non-comparison skip (never cross-compared — a changed
workload is a changed measurement), and a legacy
`poltergeist-d12-baseline-1` file — still readable, with a loud
deprecation notice — records no configs at all, so every entry reports
`baseline-config-missing` and skips rather than inventing one. Both
non-comparison outcomes stay soft (notice, exit zero) while
`BENCH_ENFORCE_B` is unset and fail once it is set, and both veto the
drift-state reset like any unexecuted comparison. The fingerprint's
`scenarioConfig` must still be null — a job-wide claim could never be
attributed to one scenario. Tier-B comparisons that do run fail on a
median regressing
strictly more than 25 % against the baseline median once enforced. A
declared tier whose baseline file is absent prints a loud non-enforced
notice and exits zero while soft, non-zero once `BENCH_ENFORCE_B` is
set (the M3 spike window).

**drift state** — the small store time-boxing drift skips
(`consecutiveMainRuns` per drift-notice key, tier-B keys only: tier-A
drift skips never redden in any mode). Main-branch runs pass
`--update-drift-state` (a `DriftRunKind.mainRun` in the evaluator); PR
invocations are read-only: they may inspect persisted history but never
grade a hypothetical next main count — six actual main runs stay six
for a PR, and only an actual main run can reach the escalation
threshold. A tier-A-only invocation reports persisted stale tier-B
history as a notice and leaves it unchanged. Tier-B staleness is graded
only when tier B is declared, so its main-branch history cannot prevent
the corrective baseline or performance PR from passing its tier-A gate.
The same tier-B controlled-axis drift notice firing on ≥ 7 consecutive
main runs reddens tier-B invocations with `baseline stale — refresh required` once
`BENCH_ENFORCE_B` is set. Only a genuinely clean main run — no graded
failures, no fresh controlled-axis drift, and every expected tier-B
comparison actually observed (at least one), or a CPU-model mismatch
alone over the expected tier-B rows — may reset prior counts. A
CPU-only run matched every controlled axis, which is all a streak
records. Failed, missing, or otherwise unobserved tier-B
comparisons preserve them (though drift that genuinely fired still
counts even when other gates fail: measurement validity, drift, and
budget failures are distinct). A run with nothing to record leaves the
store byte-identical. A missing or unreadable state means history is
unknown: fired notices count conservatively at the escalation
threshold, never as a fresh count (08 §6's "never a reset").
Controlled-axis mismatch against the baseline is a hard non-zero exit
once enforced but a loud exit-zero notice while soft; the CPU-model axis
skips with a notice, keeps no streak and exits zero in soft and enforced
mode alike (owner decision,
2026-11-04: a mixed CPU fleet tracks runner assignment, which no refresh
can change; a store's legacy `tier-b/cpu` streak is never graded). State
publication is atomic through an owned, uniquely named temporary file
(`<state>.checker-<pid>-<seq>.tmp`) on the target filesystem: a
pre-existing `<state>.tmp` file or symlink is never overwritten or
followed, and cleanup removes only the temp this run created.

## CI artifact handoff

The `bench` job in `.github/workflows/ci.yml` writes
`bench-results.json` by merging the collectors' per-scenario documents
(`scripts/bench-tier-a.sh` for P3/P5/P7 under
`test/integration/run.sh --lifecycle-only`; `scripts/bench-tier-b.sh`
for P1/P2/P4/P6 — see below), evaluates it here with `if: always()` so
partial results are graded, and uploads it as the always-present
`bench-results` artifact. The evaluate step forwards the
`BENCH_ENFORCE_A` and `BENCH_ENFORCE_B` repo variables into the
checker's environment (`BENCH_ENFORCE_A` was set 2026-09-17 with the
tier-A landed flip — an unset/empty variable reads as unenforced), so
landed tier-A rows gate on their calibrated fingerprint and landed
tier-B rows gate on the committed baseline trend once the B variable
is set. The step also wires 08 §6's de-flaking policy: the drift-state
store is restored from `actions/cache` before grading, main-branch
runs regrade with `--update-drift-state` and save the store back, and
a failed `ab` evaluation reruns the tier-B collectors once before
reddening.

**Tier-B leg (M3 spike).** On pushes to `main` and manual dispatch the
job additionally runs the profile-mode UI benchmarks under Xvfb:
`scripts/bench-tier-b.sh` builds local filesystem fixtures
(`entries-10000`, `entries-100000` under a per-run temp root — no
Docker) and drives each suite in
`app/poltergeist_app/integration_test/perf/` via
`flutter drive --driver=test_driver/integration_test.dart --profile
--device-id linux`. Each suite boots the real app over a real engine
session, drives the left pane's production `PaneController`, and
captures raster timing through
`SchedulerBinding.addTimingsCallback` — the primary mechanism;
`traceAction` summaries are not consumed. P1/P2 anchor first paint on
the navigate()-issue timestamp through the first frame whose build
began after the listing landed; P4 seeds a five-tab strip on the
10 000-entry fixture and times each scripted `activateTab` from issue
to the first post-activation frame's raster completion (a switch is an
atomic active-pointer change — 02 §3 — so that frame is the first that
can carry the target tab's already-loaded listing); P6 runs a scripted
30 s linear scroll of the 100 000-entry fixture, derives the refresh
rate from the smallest positive vsync interval (recorded in the row's
`scenarioConfig`; dropped frames only ever lengthen an interval, so
the minimum is the display period a median would mask), and reports
the percent of frames whose vsync-to-raster span exceeded the deadline
— or an error row carrying the captured count when the window delivered
fewer than `floor(30 s × measured Hz)` frames (>= 1800 at 60 Hz), never
a ratio over a too-small sample. Timing reduction lives in
`app/poltergeist_app/lib/bench/` with deterministic unit tests under
`test/bench/`. One harness subtlety: the suites run under
`LiveTestWidgetsFlutterBindingFramePolicy.fullyLive` — the default
`fadePointers` policy silently skips platform BeginFrames nothing
explicitly pumped, and under Xvfb (no Present extension, no free-running
vsync) a ticker-driven scroll would starve without ever timing out.
Under llvmpipe the observed platform rate is ~11 fps; the measured-Hz
floor and deadline scale accordingly, which is real trend evidence for
a software stack.

Tier-B rows land in the same `bench-results.json` and the checker runs
`--tiers ab` on main/dispatch, `--tiers a` on PRs (the tier-B leg never
runs on a PR — PR invocations must not write drift state). Since the
M9 flip P1/P2/P4 are landed and trend-checked against the committed
baseline (below); P6 remains unlanded — reported, never judged —
because every run so far produced insufficient-frame error rows.

To collect tier-B profile evidence on a branch while running all regular
CI checks, dispatch with `skip_m0=true`. This skips only the historical
M0 SSH measurement shards; dispatch without the input still runs them.
Replace `YOUR_BRANCH` with the branch to measure:

```bash
gh workflow run CI --ref YOUR_BRANCH -f skip_m0=true
```

Local iteration needs a display plus the Linux toolchain; the same
script honors `XVFB_RUN`/`FLUTTER_BIN`/`DART_BIN` overrides, e.g.
`XVFB_RUN="xvfb-run -a" scripts/bench-tier-b.sh`, and software GL via
`LIBGL_ALWAYS_SOFTWARE=1` suffices for real Impeller raster timings.

The drift-state store rides `actions/cache` (the second documented
store option): the job restores the newest `d12-drift-state-*` entry
before grading and saves a fresh entry on main-branch runs — push to
`main` or dispatch on `main` — only. PR invocations and side-branch
dispatches stay read-only and never mutate the store. The checker
rejects `--update-drift-state` on tier-B-blind runs, so drift state
only ever flows through a run that evaluated tier B.

Still ahead for tier B: a P6 harness fix (the llvmpipe capture floor —
see P6's entry under "First committed baseline") before any P6 landing
or baseline is possible.

## Baseline refresh procedure (08 §6's dedicated PR)

A tier-B drift notice — controlled-axis or CPU — never auto-clears: a
human opens a **dedicated baseline-refresh PR** that re-measures on the
current fingerprint and updates `tier-b-baseline.json` in one commit.
The refresh is measurement, not authoring:

1. Download the `bench-results` artifact of the last few `ci.yml` runs
   whose collectors completed (the tier-B leg runs only on main pushes
   and manual dispatch; PR artifacts never carry it). During enforced
   controlled-axis drift, the expected stale-baseline failure does not
   invalidate an otherwise complete artifact. Main-branch runs are the
   default source. When main CI is held up, dispatch `ci.yml` on side
   branches pushed at main's tip instead: they measure main's tree and
   never write drift state. Never dispatch on main while a push run is
   queued there, because the dispatch supersedes it. Use at least three
   runs that include the tier-B leg
   (a scenario whose suite has reached main fewer times pools whatever
   `ok` rows exist — its `repetitions` records the shortfall, as P4's
   first entry below does); the merged `bench-results.json` holds the
   per-repetition rows.
2. Read the tier-B rows' shared fingerprint (every axis except
   `scenarioConfig`, which is per scenario). The baseline records that
   fingerprint — including the **tier-B** runtime axes (`dartVersion`
   is the Flutter-bundled Dart, `flutterVersion` the pinned Flutter,
   `mode` `profile`), never the job SDK's tier-A runtime. Pool
   observations only from runs matching the recorded fingerprint in
   full — a run on a different CPU model is a different environment
   (the uncontrolled axis skips its comparison anyway), so its numbers
   never fold into a baseline it would not be compared against. A
   mixed fleet (two CPU models serving `ubuntu-latest` concurrently)
   keeps printing the CPU-axis notice on the non-recorded CPU even
   after a refresh — that notice then tracks runner assignment, not
   baseline staleness, and is noted rather than refreshed away. If the
   pool's controlled axes moved, the refresh re-measures on the **new**
   fingerprint — that is the point of the procedure.
3. Per tier-B scenario, take the median of all pooled `ok` rows and set
   `repetitions` to the pooled observation count — and record the
   scenario's own `scenarioConfig` from the same rows (schema
   `poltergeist-d12-baseline-2`; the within-run agreement check
   guarantees each scenario carried one config per run, so pooling is
   only honest when every pooled run's config for that scenario agrees —
   a run measured under a different config belongs to a new baseline,
   not this one). A scenario with no
   `ok` rows gets **no entry** — never a fabricated median; the checker
   reports a landed scenario without an entry loudly (and fails it once
   enforced).
4. Run the checker against one of the real artifacts and confirm the
   drift notice is gone; update the fingerprint, median, and pooled-row
   repetition expectations in `test/benchmarks/check_test.dart`, then run
   `dart test test/benchmarks` and `dart analyze test/benchmarks`, and open
   the refresh PR. Nothing else rides along:
   no `landed` flips, no `BENCH_ENFORCE_*`, no budget-threshold edits.
   A shared controlled-axis change, such as the runner image, also updates
   tier A's calibration metadata so its existing thresholds become active
   on the new fingerprint.

`refresh.dart` automates steps 1–3 with the checker's own parser and
median, and needs an authenticated `gh`. Run it from `poltergeist/`:

```bash
image=ubuntu-latest@20261023.334.3   # the rotated runnerImage
dir=build/d12-refresh                # one <run-id>/ per artifact

# Step 1: main-branch artifacts since the rotation surfaced.
dart run test/benchmarks/refresh.dart collect \
  --since 2026-10-23T15:00:00Z --artifacts "$dir"

# Optional while main CI is held up: side-branch samples (bench/*
# branches only). Each run is cancelled once its D12 job uploads
# results, then redispatched until three runs qualify (--runs,
# --max-dispatches).
git fetch origin main
git push origin origin/main:refs/heads/bench/d12-sample
dart run test/benchmarks/refresh.dart sample --branch bench/d12-sample \
  --artifacts "$dir" --set runnerImage="$image"

# Steps 2-3: print used and excluded runs, entries and warnings; --write
# updates tier-b-baseline.json and the tier-A calibration's machine axes.
dart run test/benchmarks/refresh.dart pool \
  --artifacts "$dir" --set runnerImage="$image" --write
```

`--set` moves any fingerprint axis, e.g. `dartVersion` and
`flutterVersion` after a Flutter pin bump. Step 4 stays manual. Delete
the side branch afterwards and cite its runs in the refresh entry.

## First committed baseline (2026-09-15)

Measured from the `bench-results` artifacts of the main-branch CI runs
34920829912, 34925105848, 34925201167, and 34937535607 (run
34934485531 ran on `AMD EPYC 9V74`, a different uncontrolled-axis
environment, so its rows were excluded; the dispatch run 34935534520 on
the P4-suite branch corroborates P4 at a 36.8 ms median but is not a
main-branch artifact). The recorded fingerprint is the one those runs
share: `ubuntu-latest@20260907.300.1`, `linux_x64`, Flutter 3.47.2's
bundled Dart 3.13.2, `profile`, `AMD EPYC 7763 64-Core Processor`.
Per-run medians of the pooled runs: P1 1006.5–1089.3 ms (pooled median
1061.087, n=12), P2 10465.3–11286.0 ms (pooled 10781.459, n=12), P4
35.398 ms (n=5, one run — the P4 suite landed in #127 and has run on
main only once). **P6 has no baseline entry**: every tier-B leg so far
returned error rows for it (insufficient frame capture — ~750–800
frames in 30 s against the >= 1800-frame floor the ~60 Hz measured
vsync cadence implies under llvmpipe), so no honest median exists; a
harness fix lands with its owner before any P6 baseline is possible.
The trend these medians anchor is environment-scale (llvmpipe raster),
not a budget read — P1's ~1.06 s against the < 150 ms budget is the
software stack talking, which is exactly what trend-only exists to
expose before M9.

The file moved to schema `poltergeist-d12-baseline-2` the same day
(fusion review round 2, finding F9): each entry now records the
`scenarioConfig` its rows actually carried in those artifacts — P1
`local-entries-10000-first-paint`, P2
`local-entries-100000-first-paint`, P4
`local-tabs-5-entries-10000-tab-switch` — so a run only ever compares
against a median measured under the same workload. Medians, repetition
counts, and the fingerprint are unchanged from the -1 commit (re-verified
against the same artifacts).

## Baseline refresh — runner image rotation (2026-09-22)

The `ubuntu-latest` image rotated to `20260920.314.1` (a controlled
axis): every post-rotation run would fingerprint-drift against the
`20260907.300.1` baseline. The baseline and the tier-A
`calibratedFingerprint` were re-measured/recalibrated on the new image
as part of the M9 enforcement-flip PR — a deliberate deviation from the
dedicated-refresh-PR procedure above, because a landed tier-B gate on a
stale fingerprint would hard-fail the very run that arms it.

The only main-branch run on the new fingerprint so far is 35763533669
(CPU `AMD EPYC 7763 64-Core Processor`, matching the recorded pool
axis), so it is the whole pool — `repetitions` records the shortfall
(3/3/5). Pooled medians: P1 1044.803 ms, P2 11836.997 ms, P4 40.004 ms
— each scenario's `scenarioConfig` unchanged. **P6 still has no
entry**: the rotation run's three repetitions all errored on the same
insufficient-frame floor (827–829 frames vs the >= 1800 required).
The tier-A `calibratedFingerprint` moved to the same image and P5's
`calibratedScenarioConfig` tracks the rotation's readdir-order shift
(`first-file` is now `entry-02814.txt`); the tier-A budgets themselves
are unchanged — P3/P5/P7 all still pass on the new image
(4498.053/4818.734 ms, 2248.033 entries/s).

## Baseline refresh: runner image rotation (2026-10-01)

Main run 36850276493 exposed the controlled `ubuntu-latest` rotation from
`20260920.314.1` to `20260927.320.1`. The refresh pools raw rows from that
run and main dispatches 36864425925 and 36865790902. All three share the
complete recorded fingerprint, including `AMD EPYC 7763 64-Core Processor`,
and the scenario configs are unchanged. Pooled medians: P1 1100.721 ms
(n=9), P2 11008.042 ms (n=9), and P4 47.532 ms (n=15). P6 still has no
entry: all nine rows errored at 794–813 captured frames against the required
minimum of 1800.

Runs 36860150853 and 36863209872 carried the old image plus an AMD EPYC
9V74; 36860394341 carried the new image plus that CPU; 36861373252 carried
the old image plus the target AMD EPYC 7763. All were excluded. The pooled
tier-A medians are P3 4454.823 ms, P5 4775.724 ms, and P7 2278.172
entries/s; all pass the unchanged budgets. Only the shared runner-image
calibration moves. Budget thresholds, landed flags, enforcement, and
per-scenario configs are unchanged.

## Baseline refresh: runner image rotation (2026-10-07)

Main run 37509970591 exposed the controlled `ubuntu-latest` rotation from
`20260927.320.1` to `20261004.327.1`. The refresh pools raw rows from that
run and main runs 37610163919 and 37650844135. All three share the complete
recorded fingerprint, including `AMD EPYC 7763 64-Core Processor`, and the
scenario configs are unchanged. Pooled medians: P1 1084.964 ms (n=9), P2
11146.722 ms (n=9), and P4 49.641 ms (n=15). P6 still has no entry: all nine
rows errored at 811–910 captured frames against the required minimum of 1800.

The new image rolled out over a day. Main runs 37514863977, 37516749547,
37521829674, 37593823722, 37593905549, 37599078500, 37603120663, and
37608094388 still carried the old image; 37642560178 and 37654488587 carried
the new image on `AMD EPYC 9V74` and `Intel(R) Xeon(R) 6973P-C`. All were
excluded. The pooled tier-A medians are P3 4450.073 ms, P5 4774.867 ms, and
P7 2278.627 entries/s; all pass the unchanged budgets. Only the shared
runner-image calibration moves. Budget thresholds, landed flags, enforcement,
and per-scenario configs are unchanged.

## Baseline refresh: runner image rotation (2026-10-16)

Main run 38642392417 exposed the controlled `ubuntu-latest` rotation from
`20261004.327.1` to `20261012.334.1`. The refresh pools raw rows from main
runs 38668350527, 38718111021, 38790068258, 38841624155, and 38865653985,
every main run through 38865653985 whose collectors completed on the new
image with the complete recorded fingerprint, including `AMD EPYC 7763
64-Core Processor`. The scenario configs are unchanged. Pooled medians: P1
1119.692 ms (n=15), P2 11119.811 ms (n=15), and P4 49.156 ms (n=25). P6
still has no entry: all fifteen rows errored at 761–924 captured frames
against the required minimum of 1800.

The new image rolled out over about 14 hours. Main runs 38666146313,
38703018778, and 38731620543 still carried the old image; 38642392417 and
38843616853 carried the new image on `Intel(R) Xeon(R) 6973P-C` and
`Intel(R) Xeon(R) Platinum 8370C`, 38652856582, 38813589271, and
38864865807 on `AMD EPYC 9V45`, and 38690105853, 38748394472, 38779467171,
38800520929, 38837468044, and 38846113304 on `AMD EPYC 9V74`. All were
excluded; cancelled main runs never started the bench job. The pooled
tier-A medians are P3 596.387 ms, P5 608.782 ms, and P7 16496.660
entries/s; all pass the unchanged budgets. They sit far from the previous
refresh's tier-A medians because old-image runs already moved to this
level from main run 38073703656 (the dartssh2 4.1.0 merge) on, before the
rotation. Only the shared runner-image calibration moves. Budget
thresholds, landed flags, enforcement, and per-scenario configs are
unchanged.

## Baseline refresh: Ubuntu 26 runner image (2026-11-08)

The recorded `20261026.354.1` image retired. Main run 42317057042 first
reported `20261101.360.1`, but the hosted fleet moved again before a third
matching measurement was available. This refresh measures the actual
`ubuntu-latest@20261101.186.1` Ubuntu 26 image, without pooling the two
rotations.

Three complete collector artifacts share every recorded axis and
per-scenario config: 42441538913, 42441540630, and 42447248691. They are
`ci.yml` dispatches on `bench/*` side branches at main's exact tip
`ed6939dc860772b0a9870639074735bd34609260`. The reference stays
`linux_x64` on `AMD EPYC 7763 64-Core Processor`, with Flutter 3.47.2 and
its bundled Dart 3.13.2 in profile mode for tier B. Tier A still uses
standalone Dart 3.13.4 in AOT mode. Main run 42441402705 used the same
image but an `AMD EPYC 9V74 80-Core Processor`; it is excluded, not
relabeled. Non-reference CPUs retain the CPU-axis notice. Main CI was
left running; extra side sampling stopped after three matching runs.

Pooling every healthy row gives P1 1211.403 ms (n=9), P2 12916.379 ms
(n=9), and P4 48.810 ms (n=15). P6 still has no entry: all nine rows
errored at 782 to 907 captured frames against the required minimum of
1800. No zero or replacement median is fabricated.

All three artifacts record P5's first file as `entry-04105.txt`, rather
than the previous image's `entry-06844.txt`. Its calibrated scenario
config moves with that observed order. The pooled tier-A medians are
P3 608.701 ms, P5 609.127 ms, and P7 16759.586 entries/s (n=15 each).
Each included artifact passes all six landed comparisons with both
enforcement flags enabled after this refresh, without drift-skipping.
Thresholds, minimum repetitions, landed flags, enforcement, and the
Dart 3.13.4 job pin are unchanged.

## Baseline refresh: runner image rotation (2027-01-02)

`ubuntu-latest` moved from the recorded `20261214.36.1` to
`20261220.41.1`. Main run 53283731083 failed on the stale tier-B
runner-image axis with `BENCH_ENFORCE_B` set; its tier-A budgets only
drift-skipped. The new image initially served different CPUs, so the
reference fingerprint moves to `AMD EPYC 9V74 80-Core Processor`, shared
by side-branch dispatches 53302710292, 53306556062, and 53318761045 on
`bench/t0647-d12-sample` at main's tip 32d4a9232. Side dispatches never
write drift state, and each was cancelled after its D12 artifact uploaded.

Pooled medians are P1 963.959 ms (n=9), P2 10235.912 ms (n=9), and P4
42.329 ms (n=15). The faster 9V74 host lowers all three medians; this is
not a cross-CPU comparison. P6 still has no entry: all nine rows errored
against the required minimum of 1800 captured frames.

All three included artifacts record P5's first file as `entry-08862.txt`,
so its calibrated scenario config moves with the new image. The pooled
tier-A medians are P3 497.340 ms, P5 495.051 ms, and P7 20594.974
entries/s (n=15 each); all pass the unchanged budgets. Each included
artifact passes all six landed comparisons with both enforcement flags
set after this refresh, without drift-skipping. Thresholds, landed flags,
and enforcement are unchanged.

Main run 53283731083 ran on `INTEL(R) XEON(R) PLATINUM 8573C` and was
excluded. Dispatches 53304644291 and 53316950864 ran on `AMD EPYC 9V45`,
53309449431 and 53314478329 on `AMD EPYC 7763`, and 53312460450 on the
old image with `Intel(R) Xeon(R) 6975P-C`. None contributes rows to this
baseline; those CPUs retain the CPU-axis notice.

## Baseline refresh: runner image rotation (2026-12-29)

`ubuntu-latest` moved from the recorded `20261111.196.1` through
`20261122.9.1` and `20261129.15.1` to `20261214.36.1`, and main's D12 job
fails on the stale tier-B runner-image axis with `BENCH_ENFORCE_B` set.
Three runs on the new image share the complete recorded fingerprint,
including `AMD EPYC 7763 64-Core Processor`: main runs 52240612990 (at
36734a52c) and 52538821304 (at bbb6b3ffd), and run 52509537267, a `ci.yml`
dispatch on the #896 branch at b7e5e1949, whose tree is identical to main
at 4a8250da5. Its first attempt is the sample; a later rerun of its failed
jobs is not used. #896 changes only workflows and documentation. Run
52538821304 also contains #897 and #898; #898 changes the pane
controller's Back cancellation, and that run's medians (P1 1061.454 ms,
P2 13850.944 ms, P4 51.016 ms) lie within the range of the other two runs'
rows.

Pooled medians: P1 1239.674 ms (n=9), P2 13539.628 ms (n=9), and P4
50.307 ms (n=15). P1 is 16% above the previously recorded median, at the
level of the 2026-10-31 and 2026-11-08 refreshes; its nine rows spread
from 1006 to 1620 ms. The December runs on other CPUs show no slowdown:
the P1 median went from 1083.9 ms (47007976353) to 1041.4 ms (52518583573)
on `AMD EPYC 9V74`, and from 508.4 to 537.0 ms (47180828577, 47443094112,
48063620073) to 480.1 ms (52538794052) on `Intel(R) Xeon(R) 6975P-C`. P6
still has no entry: all nine rows errored at 765 to 802 captured frames
against the required minimum of 1800.

Four new-image runs were excluded: 50129181722 ran on `AMD EPYC 9V45`,
52518583573 on `AMD EPYC 9V74`, 52538794052 on `Intel(R) Xeon(R)
6975P-C`, and 50141342107, also on `6975P-C`, has no tier-B rows.

P5's first file moves from `entry-04105.txt` to `entry-06151.txt`, and its
calibrated scenario config with it. All five new-image runs on AMD CPUs
record that file; both runs on `6975P-C` record `entry-01935.txt`, so P5
keeps drift-skipping its budget on those hosts. The pooled tier-A medians
are P3 605.417 ms, P5 610.805 ms, and P7 16607.331 entries/s (n=15 each);
all pass the unchanged budgets. Each included artifact passes all six
landed comparisons with both enforcement flags set after this refresh,
without drift-skipping. Thresholds, landed flags, and enforcement are
unchanged.

## Baseline refresh: runner image rotation (2026-11-15)

Main run 43627319868 first reported the controlled `ubuntu-latest`
rotation from `20261101.186.1` to `20261111.196.1`, and main run
43649654883 failed on that stale axis with `BENCH_ENFORCE_B` set. That run
is the only main run on the new image that shares the complete recorded
fingerprint, including `AMD EPYC 7763 64-Core Processor`. The other
samples come from `ci.yml` dispatches on the side branch
`bench/d12-sample` at main's tip af3f165dc: runs 43673357513 and
43675483012. Run 43649654883 measured ea74a726f; the one merge between
the two tips only touches Séance store code. A side-branch dispatch never
writes drift state, and each was cancelled only after its D12 job uploaded
`bench-results`. The scenario configs are unchanged. Pooled medians: P1
1067.420 ms (n=9), P2 13465.021 ms (n=9), and P4 48.936 ms (n=15). P6
still has no entry: all nine rows errored at 759 to 822 captured frames
against the required minimum of 1800.

The fleet stayed mixed, and nine side dispatches yielded two matching
runs. Main runs 43635158639, 43641916028, and 43657890953 carried the new
image on `AMD EPYC 9V74`, and 43627319868 on `AMD EPYC 9V45`. Side runs
43664174671 and 43666840863 ran on `AMD EPYC 9V74`, 43671232226 on
`AMD EPYC 9V45`, and 43661972006 on `Intel(R) Xeon(R) 6973P-C`; 43657275190,
43660114398, and 43669106641 reported a different image,
`ubuntu-latest@20261111.82.6`, on `Intel(R) Xeon(R) 6975P-C`. All were
excluded. Main run 43405063032, the last before the rotation, still
carried `20261101.186.1`. P5's first file stays `entry-04105.txt` on the
new image, so its calibrated config is unchanged. The pooled tier-A
medians are P3 601.635 ms, P5 601.597 ms, and P7 16803.105 entries/s
(n=15 each); all pass the unchanged budgets. Each included artifact passes
all six landed comparisons with both enforcement flags set after this
refresh, without drift-skipping. Only the shared runner-image calibration
moves. Thresholds, landed flags, enforcement, and per-scenario configs
are unchanged.

## Baseline refresh: runner image rotation (2026-10-31)

Main run 40489638863 exposed the controlled `ubuntu-latest` rotation from
`20261023.334.3` to `20261026.354.1`. After seven consecutive main runs
with the tier-B runner-image drift notice, main failed on
`baseline stale`. Six main runs on the new image share the complete
recorded fingerprint, including `AMD EPYC 7763 64-Core Processor`:
40850909878, 40889669710, 41053019746, 41053719874, 41083812970, and
41204678397. Pooled medians: P1 1235.376 ms (n=18), P2 12989.269 ms
(n=18), and P4 53.724 ms (n=30). P1 and P2 are 12% and 16% slower than on
the previous image. P6 still has no entry: all eighteen rows errored at
745–792 captured frames against the required minimum of 1800.

The new image also changes the readdir order of the P5 fixture. All 15
new-image runs recorded `first-file=…/entry-06844.txt`, and all 34
old-image runs since Oct 26 recorded `entry-02814.txt`. P5's calibrated
scenario config moves with the runner image, so its unchanged threshold
applies again instead of drift-skipping. The pooled tier-A medians are
P3 598.280 ms, P5 605.048 ms, and P7 16418.048 entries/s. All pass the
unchanged budgets.

The 34 old-image runs were excluded, and so were nine new-image runs on
`AMD EPYC 9V45` or `9V74` CPUs. Those CPUs keep printing the CPU-axis
notice after this refresh; it tracks runner assignment. Thresholds,
landed flags, and enforcement are unchanged. The proxy in the refreshing
environment refused `gh run list` paging, so the artifacts were
downloaded through the `repos/` API into the layout `refresh.dart pool`
reads.

## Baseline refresh: runner image rotation (2026-10-25)

Main run 40135900306 exposed the controlled `ubuntu-latest` rotation from
`20261012.334.1` to `20261023.334.3`. Main CI then stalled behind that
run's pre-#454 Flatpak legs, and a dispatch on main would have superseded
the queued main push run. The other samples therefore come from `ci.yml`
dispatches on side branches at main's tip 49e835007: runs 40193700726,
40193702588, and 40195802077. They measure main's tree, a side-branch
dispatch never writes drift state, and each was cancelled only after its
D12 job uploaded `bench-results`. All four runs share the complete
recorded fingerprint, including `AMD EPYC 7763 64-Core Processor`, and the
scenario configs are unchanged. Pooled medians: P1 1100.812 ms (n=12), P2
11233.333 ms (n=12), and P4 52.090 ms (n=20). P6 still has no entry: all
twelve rows errored at 720–902 captured frames against the required
minimum of 1799–1800.

Main runs 39985181416, 40007390312, 40036896303, 40047931891, and
40056084851 still carried the old image and were excluded. The pooled
tier-A medians are P3 609.639 ms, P5 618.894 ms, and P7 16447.233
entries/s; all pass the unchanged budgets. Only the shared runner-image
calibration moves. Budget thresholds, landed flags, enforcement, and
per-scenario configs are unchanged.

## First fixture-backed observations (2026-09-14)

The job's first real runs produced stable medians (within-run spread
< 2 %): P3 ≈ 4.3–4.6 s, P5 ≈ 4.7–4.9 s, P7 ≈ 2 230–2 330 entries/s.
These miss 02 §12's P3 (< 50 ms) and P5 (< 500 ms) budgets by ~90×/~10×
while P7 (≥ 1 000 entries/s) passes — and the gap is environment, not
measurement error.

The measured legs are dominated by serialized SFTP round trips, not
collector overhead: OpenSSH sftp-server caps one `READDIR` reply at 100
entries (each `lstat`'d server-side), and dartssh2 3.0.2's `listdir`
awaits each batch before requesting the next, so one 10 000-entry
`listDirectory` is ~104 strictly sequential request/response pairs. On
this job's path — loopback to a Docker-published port on a shared
`ubuntu-latest` runner, with no netem shaping applied — one such pair
costs ~35–52 ms (P3's 4-request control leg prices it at ~35 ms; M0's
`pipeline-readdir-1-lan` priced it at ~41–52 ms on the same stack — its
800 entries span 8 sibling directories listed serially, ~4–5 round trips
each). P5's leg
contains that same root listing plus a stat, a transfer-channel lease,
and the first-byte read; P7's critical path is the same serialized
10 000-entry stream, so its passing rate is the bottleneck's ceiling,
not health.

Consequence: the absolute P3/P5 budgets are unreachable by construction
on this environment (≈104 sequential round trips would need < 0.5 ms
each). Landing them needed the 08 §6 calibration path plus an
owner-level budget decision — resolved 2026-09-17 (STATUS item 22); see
the next section.

## Tier-A calibration and the landed flip (2026-09-17)

Owner ruling on STATUS item 22 (Option 1, recommendation accepted):
recalibrate the P3/P5 budgets to the CI-fingerprint reference values,
flip the tier-A scenarios `landed`, and enable `BENCH_ENFORCE_A`. P7
kept its plan budget (≥ 1 000 entries/s — it passes at ~2 280/s
observed). An upstream pipelined READDIR is explicitly not a blocker.

**Calibration pool.** The five main-branch `ci.yml` runs matching the
recorded tier-A fingerprint in full — 35005140193, 35028604913,
35033568776, 35086417157, 35125183171 (2026-09-15/16) — 25 `ok`
repetitions per scenario. Recorded fingerprint: runner image
`ubuntu-latest@20260907.300.1`, `linux_x64`, Dart `3.13.4` (the job
SDK's stable, AOT collectors), `aot` mode, `AMD EPYC 7763 64-Core
Processor`, no job-wide `scenarioConfig` (each scenario records its own
`calibratedScenarioConfig` — the strings the artifacts actually carry).
Earlier same-image runs on Dart 3.13.3 (34920829912, 34925105848,
34925201167, 34937535607) corroborate within ~1.5 % but sit on the other
side of the controlled `dartVersion` axis, so they are not pooled. Runs
on the fleet's other CPUs (9V74, 9V45, Xeon 6973P-C/8573C) are likewise
excluded — a different environment, per the pooling rule.

**Policy and derived budgets.** observed pooled median × 1.2 headroom,
rounded up to the next 500 ms:

| Scenario | Pooled median (n=25) | × 1.2 | Budget |
|---|---|---|---|
| P3 | 4 451.612 ms | 5 341.9 ms | < 5 500 ms |
| P5 | 4 775.815 ms | 5 731.0 ms | < 6 000 ms |
| P7 | 2 280.1 entries/s | — | ≥ 1 000 entries/s (unchanged) |

Within-pool spread is < 0.4 % per scenario; the pooled runs' per-run
medians sit within ~0.1 % of the pooled value — the serialized-READDIR
fixture is remarkably stable. The same four named 3.13.3 runs put P3 at
4 448–4 521 ms and P5 at 4 774–4 843 ms, corroborating the calibration
independently of the pooled set.

The committed `calibratedScenarioConfig` strings are part of the
calibration record — including the absolute `/home/poltergeist/bench`
fixture paths and P5's enumerated `first-file` — so fixture generation
and the bench checkout layout must stay deterministic (identical across
all 20 sampled runs on four CPU models). A regeneration or path change
shows up as a `scenarioConfig` drift-skip, not a budget failure; the
evaluate step annotates that state while `BENCH_ENFORCE_A` is set.

## Tests

`check_test.dart` covers the pure arithmetic/validation (medians, exact
boundary operators, regression fractions, axis comparison, drift-state
transitions, document validation, and the committed catalog mirroring
02 §12). `check_cli_test.dart` drives the CLI end to end with synthetic
temp-file fixtures (no fabricated production baselines) — scoped
expectations, repetition floors, soft/enforced combinations, both drift
axes, drift-state progression/reset/PR-read-only, and exit codes.
`legacy_entrypoints_test.dart` is the pre-existing M0 relocation
contract suite.
