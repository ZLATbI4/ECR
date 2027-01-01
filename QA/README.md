# ECR quality assurance

Start with the [acceptance map](../docs/requirements.md), [agent guide](../AGENTS.md#skills) and [project context](../.agents/qa-project-context.md). Follow a requirement to its numbered case, check [open defects](#open-defects) and [closed regressions](#closed-regressions), then select the smallest test that exercises the trigger.

The [worked example](#worked-example) shows how to reproduce a regression. The [record workflow](#records-and-verification) covers creating a case, filing a defect and verifying the fix. All commands run from the project root.

Next available TC is TC-0029. Next available BUG is BUG-0017.

## Run the native suite

Use Xcode with Swift 6.4, macOS 26+ and Python 3.9+. No third-party Python packages or administrator access are needed. Use a logged-in session for pasteboard tests and an unlocked desktop for window checks. Release and full runs require an [Apple signing identity](../README.md#build-locally).

| Command | Checks |
| --- | --- |
| `./qa.sh check` | Validate record IDs, requirements, cross-links, evidence sections and skill metadata |
| `./qa.sh test` | Check records, test the report lifecycle in a temporary project and run Swift Testing plus the compiled fan simulation |
| `./qa.sh layout` | Render deterministic SwiftUI windows, check usable heights and verify overflow on a short screen |
| `./qa.sh memory` | Exercise 120 panel and detail cycles, log resident memory and run macOS leaks on the test PID |
| `./qa.sh panels` | Build Debug and check nine actions, six in-process mouse events, three shortcuts, battery details and view eviction in an unlocked Mac session |
| `./qa.sh benchmark` | Compare optimized direct and pre-laid-out navigation with full generated history. Check frozen and live synthetic sweeps on both sides and count inactive view bodies. This separate profiling run has no pass threshold for speed. |
| `./qa.sh release` | Build a private candidate, verify app identity, both Mach-O deployment targets and both XPC signing requirements |
| `./qa.sh full` | Run check, test, layout, panels, memory and release in order, stopping on failure. Benchmarking is separate. |

Each run writes its output, status and source hashes to a private directory under `.build/qa/`. Run one panel session at a time. Keep the pointer outside the test windows. Physical input and VoiceOver need separate verification.

<details>
<summary>Optional profiling, frame capture and extended lifecycle checks</summary>

For extended teardown run `python3 QA/memory.py .build/benchmark/release/ECR --endurance` after the benchmark. It runs 600 actions in one process. A sustained Network visit starts a cancellable local fixture. Weak probes check Settings, detail and all three main hosts. Allow two 47-second eviction windows, with one module active during the first. Compare logged RSS, footprint, CPU and leak roots separately. Append `--fixed-history` to the endurance command to freeze the generated history and disable the live sampler. Both endurance modes exercise outside-click detection. Compare the number of actual registrations against the number of visits. A brief reopen can finish during the temporary mouse-down count checks. Both invisible endurance runs count and ignore external clicks and skip speculative preparation from physical tracking. Normal user input is unchanged. Run a separate control with `--endurance --fixed-history --footprint-only` to measure memory without allocation stacks. This control skips leak scans. Always run the attributed scans separately. Add `--inspect-heap` to the footprint control to count AppKit dependencies and dispatch sources after 120, 360 and 600 actions. The driver pauses for four seconds at each of those closed checkpoints. The footprint lines also include in-process resident size in MiB before the pause. Keep heap analysis separate from latency measurements.

For the extended comparison append `--long-run` to the fixed-history control for 2,400 actions. Heap observations also run after 1,200, 1,800 and 2,400 actions and after eviction. Use `--charts-only` with fixed history to replace Fans with another battery chart. The invisible memory driver ignores SwiftUI tracking callbacks, including those from a stationary pointer. All explicit selections, window lifecycle checks and weak release probes still run.

Run `python3 -B QA/cycles.py .build/benchmark/release/ECR` for six batches of 30 actions with explicit teardown between batches. This control uses fixed generated history. It samples the heap after teardown at 30, 90 and 180 actions. Compare resident memory, physical footprint and dependency counts separately. This forced teardown does not cover the actual 45-second inactivity timer.

The opt-in frame checks require existing screen recording access and visible synthetic windows. Run `python3 -B QA/frames.py .build/benchmark/release/ECR --openings` for local menu events. Use `--direct-frames` instead for handler-to-compositor timing without moving the system pointer. This injects row callbacks and skips seam and button checks. The separate `--move-pointer` option also requires existing event access. It moves the pointer across each eligible display, so run only during an uninterrupted session with no buttons down. It posts no global clicks. A changed pointer position or obscured target interrupts the pass. The test observes only its own windows and saves no pixels. Compare slow, fast and moving passes separately. The phases lines split posting-to-marker, marker-to-frame and matched commit-to-title delays. Direct callbacks exclude system delivery. A changed title fingerprint and a matching selection are different observations. Neither proves hardware input latency.

After the benchmark, run the following isolated diagnostics from the project root. Keep logs under the ignored build directory. These commands use generated history and never write the personal store.

```sh
.build/benchmark/release/ECR --panels --benchmark --sweep --sensor-updates
.build/benchmark/release/ECR --panels --benchmark --sweep --chart-images
.build/benchmark/release/ECR --panels --benchmark --sweep --storage
.build/benchmark/release/ECR --panels --benchmark --idle
```

Inspect the generated hour, day and reopened charge charts in `.build/chart-images`. The storage probe exercises 120 subprocess cycles and three temporary history round trips. The idle probe samples read-only metrics with hidden status items for 30 minutes. The sweep prints handler, entry-to-selection and side callback durations, interrupt wakeups and CPU per 100 entries and commits. These internal times exclude display presentation.

The panel and memory checks run in temporary, locally signed menu agent bundles with a separate QA identifier. Layout checks overwrite generated fixtures in `.build/layout/`. Memory checks require permission to inspect the test process. They use allocation stacks to identify startup AppIntents cycles and fail if their totals increase or a new root appears. Compare the resident memory trend separately from unreachable allocations.

The optional `.build/debug/ECR --panels --fan-pointer` check moves the system cursor and posts clicks to the isolated fan panel. Run it separately after a debug build in an unlocked session with event posting already allowed. Leave the mouse untouched. Expect three successful High center clicks and three returns to the adjacent chart. It uses a simulated service and restores the cursor. The default runner never posts system clicks.

</details>

## Records and verification

1. Pick a requirement and search for a matching case before allocating a new ID. Use `python3 QA/records.py case interactions "Panel follows the active screen"` only when a new case is needed. Complete the draft and add its relative link to [requirements](../docs/requirements.md). Use a single editor for ID allocation.
2. Run the smallest meaningful check, then relevant neighbors. Put a concise result under Verification in each affected case. Include the tested scope, expected outcome, build where relevant and any manual limits. Use a local copy of the [run template](Templates/Run.md) for detailed evidence.
3. Use Pass, Fail, Blocked or Not run. Record a test harness failure separately. Log unconfirmed reports in exploration until sufficient evidence exists. For a reproducible defect run `python3 QA/records.py bug interactions "Wrong panel opens" --case TC-0001`. Complete the environment, severity, steps, expected, observed, evidence and regression link. Run `./qa.sh check` before handing off.
4. After fixing, repeat the original trigger in the matching environment and check one adjacent path. Record the latest Pass and evidence in the case. Close with `python3 QA/records.py close BUG-XXXX --evidence "Build, environment, original trigger and result"` using the actual ID. The script moves the report to QA/Closed, keeps its case and preserves the counters. Update any direct links to the moved report. For a recurrence link the prior regression and allocate a fresh defect ID.
5. Run `./qa.sh check` and review the files selected for Git. Keep reproducible test inputs, findings and limitations in the shared records. Keep prompts, investigation history, local measurements and captures private.

The categories are functional, interactions, accessibility, performance and integrations. Four-digit TC and BUG counters are independent. Never renumber cases to fill a gap. Track automated and manual checks separately when they prove different things.

### Local evidence

Create `QA/Runs/` for dated runs and `QA/Exploration/` for exploratory notes when needed. Keep implementation journals in `docs/plan.md` or `docs/local/`. Git ignores these paths. The shared records must work in a fresh checkout, so link to a case, test or source file for supporting evidence.

## Worked example

The [history requirement](../docs/requirements.md#history-and-privacy) limits chart samples to 30 days. [BUG-0015](Closed/integrations/BUG-0015.md) showed that a count limit could keep expired samples when observations were sparse. [TC-0012](TestCases/integrations/TC-0012.md) covers the file on disk and [TC-0013](TestCases/functional/TC-0013.md) covers the exact cutoff.

Run the two [Swift fixtures](../Tests/ECRTests/HistoryLifecycleTests.swift) with synthetic timestamps and temporary files.

```sh
swift test --filter 'sparseHistoryExpiresOnDiskAfterLongGap|historyRetainsExactMonthBoundaryUntilNextSample'
```

After a 45-day gap, only the fresh sample should remain in each saved series. At exactly 30 days a reading stays valid. One second later it expires. Compare the [pruning code](../Sources/ECR/History.swift) against both cases. The closed defect keeps the original failure and the retest result together.

For [TC-0016](TestCases/integrations/TC-0016.md), reproduce a delayed return to automatic mode with the compiled fan doubles. Run `./qa.sh test` and record the build, the simulated sequence and the observed modes in the case. Verify the visible selection separately with `./qa.sh panels`. A simulated reset cannot close a report about physical fan speeds.

## Exploring layout changes

Start a [charter](Templates/Exploration.md) in QA/Exploration. Vary one condition at a time. Open each item from the bar, then from Settings. Compare the selected module and the position relative to the trigger. Repeat near the notch, on another display, after a scaling change and with an incoming update. Move from a row into its graph, change the period and return by another row. Check clipping, contrast, keyboard navigation, VoiceOver names and Esc. Capture a transition if the failure is transient. Redact IPs, app names, user paths and other desktop content.

### Checking motion and responsiveness

Measure first and repeat interactions on the same build and host. Record whether the layout was prepared and the process was already running. Internal timing spans dispatch through displayIfNeeded. A screen recording can measure pointer to first visible response and settling. Step through the recording with a fixed neighboring row as a reference. If a pause persists, inspect the same interval in Instruments with Time Profiler and SwiftUI updates. Report the symptom separately from a suspected cause.

## Release review

Review [TC-0018](TestCases/integrations/TC-0018.md), outstanding reports and the manual matrix. Record the candidate fingerprint, verified OS versions, blockers and decision. Never equate a deployment target with a run on that OS. Keep consent, real hardware, optional services and user data out of automated verification. Use the isolated candidate for comparison. Running build.sh directly replaces the normal local bundle.

## Open defects

- [BUG-0016](Bugs/integrations/BUG-0016.md) Fan service disconnects after switching signing teams
- [BUG-0013](Bugs/performance/BUG-0013.md) Resident growth across repeated detail visits
- [BUG-0012](Bugs/performance/BUG-0012.md) Sensor sweep hesitation during pointer travel
- [BUG-0009](Bugs/integrations/BUG-0009.md) High returns error 11 with asymmetric fan speeds
- [BUG-0002](Bugs/performance/BUG-0002.md) Visible hesitation while opening Memory
- [BUG-0001](Bugs/interactions/BUG-0001.md) Menu bar clicks selected Memory for other modules

## Closed regressions

- [BUG-0006](Closed/interactions/BUG-0006.md) · [TC-0021](TestCases/interactions/TC-0021.md) · Black remnants outside rounded panel corners
- [BUG-0015](Closed/integrations/BUG-0015.md) · [TC-0012](TestCases/integrations/TC-0012.md) · Sparse readings persisted beyond 30 days
- [BUG-0014](Closed/functional/BUG-0014.md) · [TC-0027](TestCases/functional/TC-0027.md) · Temperature disappears between valid menu readings
- [BUG-0011](Closed/integrations/BUG-0011.md) · [TC-0016](TestCases/integrations/TC-0016.md) · High rejects stopped automatic fans with code 7
- [BUG-0010](Closed/interactions/BUG-0010.md) · [TC-0016](TestCases/integrations/TC-0016.md) · Fan row hit areas and hover dismissal
- [BUG-0008](Closed/interactions/BUG-0008.md) · [TC-0016](TestCases/integrations/TC-0016.md) · Fan menu dismissal superseded by in-place confirmation
- [BUG-0007](Closed/integrations/BUG-0007.md) · [TC-0016](TestCases/integrations/TC-0016.md) · System selection remains checked alongside a fan preset
- [BUG-0005](Closed/performance/BUG-0005.md) · [TC-0022](TestCases/performance/TC-0022.md) · String allocation in process collection
- [BUG-0004](Closed/interactions/BUG-0004.md) · [TC-0021](TestCases/interactions/TC-0021.md) · Unnecessary scrolling and uneven numeric columns
- [BUG-0003](Closed/integrations/BUG-0003.md) · [TC-0005](TestCases/integrations/TC-0005.md) · Truncated network traffic counters
