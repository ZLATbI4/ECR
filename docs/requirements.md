# Engine Control Room requirements

Each acceptance group links to its numbered checks. Review [QA](../QA/README.md) before changing behavior.

## Menu actions

Network, Memory and Sensors each open their own panel. A second click closes it. Separate mode survives switching through the single icon.

- [TC-0001](../QA/TestCases/interactions/TC-0001.md) Physical menu bar routing
- [TC-0002](../QA/TestCases/functional/TC-0002.md) Native actions and repeat dismissal
- [TC-0003](../QA/TestCases/functional/TC-0003.md) Independent status items and single icon

## Memory and traffic

Show used and available memory independently from pressure. Do not double count tunnels or truncate counters. Show reset-safe rates and handle malformed process data.

- [TC-0004](../QA/TestCases/functional/TC-0004.md) U/F and pressure formula
- [TC-0005](../QA/TestCases/integrations/TC-0005.md) 64-bit counters and physical traffic
- [TC-0006](../QA/TestCases/functional/TC-0006.md) Network process parsing

## Sensors and charts

Offer Celsius and Fahrenheit in Settings → Appearance. Default to Celsius and save the choice. Update the menu bar immediately and use the same unit for live and last-known temperatures, chart axes, cursor values and fan rules. Keep history and control thresholds in Celsius. A 5°C change is a 9°F change. Switching units must never issue a fan command.

When a temperature poll is missing, retain the same sensor's last known reading in the menu and mark it in the tooltip and accessibility value. Refresh immediately on sensor changes and when recent history first supplies the missing value. Never backfill telemetry, history or fan decisions with display values. Keep missing RPM unavailable.

Ignore inactive cluster sentinels. Highlight the current row immediately and delay chart selection until the pointer settles. Use one noninteractive highlight for the equal-height temperature group. Its position must follow visible rows when earlier sensors are hidden or restored. Distinguish separate controls for one metric. Late exits must not cancel a newer selection. Time ranges stay with their module. Keep interaction smooth through live updates. While a sensor switch is pending, including gaps between exit and entry callbacks, update live values and history without refreshing the departing graph. Catch up on a new selection, return to the current row or handoff to the same graph. With a chart open, check a sensor row after 18 ms on the first switch or after an 80 ms gap between eligible entries. During successive crossings use 32 ms. Count reentry through the displayed metric as a crossing without selecting it again. If the preceding two entries were less than 32 ms apart, keep the 32 ms check for the next entry after a pause shorter than 400 ms. A click clears this history. If vertical displacement reaches five points at the check, extend once to a total requested wait of 56 ms. Keep stationary selections and clicks immediate after their normal trigger. Do not extend a fan handoff.

Omit all battery rows, bus current and picker choices on Macs without an internal battery. Omit fan controls and speed rows on fanless Macs. Keep the saved sensor selection and use an available fallback. With a battery, group battery temperature, current charge, maximum capacity and completed charge cycles in Sensors. Use macOS maximum capacity, independently of the current charge. Keep cycle counts as integers. Distinguish a real zero from unavailable data. Show history with the same range, hide and restore actions as other sensors. Keep the latest count and maximum capacity in each bucket. Refresh capacity off the sampling and UI paths.

- [TC-0007](../QA/TestCases/functional/TC-0007.md) Sleeping CPU clusters
- [TC-0008](../QA/TestCases/interactions/TC-0008.md) Late hover events and side panel retention
- [TC-0009](../QA/TestCases/interactions/TC-0009.md) Chart cursor, period and fan handoff
- [TC-0010](../QA/TestCases/performance/TC-0010.md) First versus repeated Memory opening
- [TC-0011](../QA/TestCases/performance/TC-0011.md) Internal menu action timing
- [TC-0026](../QA/TestCases/functional/TC-0026.md) Battery telemetry, history and unavailable values
- [TC-0027](../QA/TestCases/functional/TC-0027.md) Celsius and Fahrenheit across the app

## History and privacy

Clicking a public or local IP copies the address alone. Show “Copied to clipboard” immediately after a successful write and identify a failed write separately. Keep the full address visible and the layout stable. Repeated clicks restart the brief confirmation. Clear it when its address changes.

Average each metric over its valid observations. Persist sparse counts and keep discrete battery readings at the last valid value. Serialize atomic writes outside the sampling loop. Keep corrupt originals before replacement. Store aggregated values locally. Restore time series without restoring session totals. Never force a privileged action or optional network request during QA.

Use one history file for all charts. Apply a rolling 30-day limit to all chart timestamps, including sparse series. Keep the exact boundary. Keep daily transfer totals for today and the preceding 29 local calendar days. Validate older files before trimming. Apply retention on restore, migration, startup merge, sampling and each save. After a pause, the next successful save must remove expired entries from disk even if there is no new traffic. Preserve the current session and its peaks.

- [TC-0012](../QA/TestCases/integrations/TC-0012.md) History round trip and session boundaries
- [TC-0013](../QA/TestCases/functional/TC-0013.md) Clock discontinuities and bounded history
- [TC-0014](../QA/TestCases/interactions/TC-0014.md) Cancel disk cache purge
- [TC-0015](../QA/TestCases/integrations/TC-0015.md) Optional network services remain opt-in

## Desktop integration

Run native tests on each push. Publish a [GitHub release](releases.md) only for a matching version tag after tests, Developer ID verification of both binaries, signed DMG notarization, stapling and Gatekeeper assessment. Include a checksum of the final image.

Offer manual update checks and opt-in daily checks, notifications and installation on quit. Show scheduled updates in Settings even without notification permission. Limit system reminders to one per build. Require a signed, bundle-bound Sparkle feed, matching team and signed image. Block update termination if joint fan recovery cannot be confirmed.

Keep controls reachable with the keyboard and on scaled displays. Show one fan selection separately from live mode. Keep System reset available during overrides and confirm automatic mode on every controlled fan for three consecutive joint polls. Report the affected side on mode or target write failure. Withhold the System checkmark while recovery is unresolved. Accept verified zero automatic targets within valid sensor conditions. Enforce the manual minimum and preserve higher system targets per fan. Prioritize reset over queued changes and ignore outdated replies. Run overrides without a duration picker or session timer. Keep Sensors and Fans open after System reset. Confirm the mode in place, keep errors visible and allow immediate reselection. Show one slider per controllable fan within its validated limits. Moving one enters Custom and preserves any other target. Keep unsupported controls hidden. Require one-time service approval. Switch presets in one click without another authorization prompt. Make each fan row a continuous full-width button with hover and press feedback. Keep Fans open while the pointer travels diagonally across sensors toward its buttons. Cancel pending dismissal on mouse-down. Resume chart hover when the pointer settles on a sensor. Apply Custom on release or after keyboard adjustments settle. Authenticate both XPC peers and restore on disconnect. Guard fan control, report recovery failures and package both binaries for macOS 26+.

Keep the application identifier stable across signing changes. Give each signing team and certificate type its own fan daemon registration and authenticated endpoint. Reuse that registration across updates from the same team and certificate type. A legacy approval must not enable a different service.

- [TC-0016](../QA/TestCases/integrations/TC-0016.md) Fan refusal and rollback
- [TC-0017](../QA/TestCases/accessibility/TC-0017.md) VoiceOver labels and keyboard dismissal
- [TC-0018](../QA/TestCases/integrations/TC-0018.md) Candidate identity and minimum OS
- [TC-0019](../QA/TestCases/interactions/TC-0019.md) Panel placement across displays
- [TC-0028](../QA/TestCases/integrations/TC-0028.md) Signed application updates

## Layout and lifecycle

- Use native Liquid Glass on the main, Settings and detail panels. Persist tint and transparency independently of other options. Never fade text with the backing. Respect system transparency and contrast overrides. Clip the entire panel including native glass to transparent rounded corners. Center the exact label “Purge Cache” without an ellipsis even when a status appears beneath it. Retain confirmation. Keep the waiting status until authorization finishes. Clear each final cache message after 3.5 seconds, even if the panel closes. A previous timeout must never clear a newer status.
- Use 11.5-point body text for primary panels. Keep status figures at their existing size. Anchor digits to the trailing edge. Truncate long process names before shrinking values. Preserve units and align process rates with their direction headings.
- At the standard panel heights, five process rows, six disconnected services, 12 CPU cores and the default set of sensors must fit in their respective panels without vertical overflow. Render the same footer above the screen edge. Support scrolling for smaller viewports, expanded details and longer lists. When all fan controls fit, avoid allocating a scroll view. Keep a single refresh task and threshold observer when content grows or shrinks.
- Cache at most three main module views. On close release the detail content, detach all main hosts from the empty masked container, cancel the active process sampler and stop all outside click observation. On a reopen within one second, use up to three 40 ms mouse-down count checks before installing the global monitor. Allow 20 ms for queued local events. Rebase on a local press. First opens, unavailable counts and sustained panels use the event monitor. Opening a panel must never wait for a process sample or a network response.
- Compare the same process before and after 120 actions. Investigate any new leak stack or increased leaked bytes. Report existing system allocation cycles and resident memory separately. A short run cannot establish long-term stability.

- [TC-0021](../QA/TestCases/interactions/TC-0021.md) Panel fit, column layout and short-screen scrolling
- [TC-0022](../QA/TestCases/performance/TC-0022.md) Repeated openings and live leak attribution

## Navigation and efficiency

- In Sensors update individual readings independently of the list structure. Keep the last valid value marked stale and show a genuine zero. In a plot, moving over the same nearest timestamp must avoid redundant cursor updates. Reproject on data or geometry changes.
- Load history off the main actor while sampling. Merge startup readings once before saving. Preserve sparse counters across relaunch. On a clock rollback discard affected aggregates. Serialize writes and bound quit-time waiting for history to five seconds after fan recovery.
- Publish samples to the active module and visible chart. Cached views must see the latest sample when opened. Keep the status strip current when panels are closed.
- Restrict cadence to 1, 2 or 5 seconds. Bound process collection time and output. Clear page baselines on missing counters. Show session peaks independently of plot retention.
- Disable new manual control on contradictory fan limits. Preserve recovery and System reset. Apply transparency immediately and flush the latest preference at quit.

- Offer only Network, Memory and Sensors in the menu bar, grid and Settings. Local ⌘1–⌘3 shortcuts must open them in that order, with one active view. A shortcut must leave other applications alone.
- Retain valid preferences on upgrade. Ignore retired CPU and RAM notification settings and omit them on save. Do not offer threshold notifications, request notification permission or send alerts for these readings. Ignore retired module names and use the three primary indicators when no selection survives. Keep the aggregate history readable by the prior file format, including custom sensor, volume and interface keys.
- Prepare Memory on launch if enabled. Prepare other primary panels after 12 ms of uninterrupted pointer entry. A click bypasses this wait. Superseding entries and exits cancel speculative work. Release each hidden main view independently after 45 seconds or on memory pressure. Keep the active view attached. Release chart content on close. An empty detached detail host may survive until memory pressure or the last primary expiry. Its axis cache must leave with the chart and hold at most 36 resolved labels. Avoid starting network process collection for visits shorter than 180 ms.
- Keep CPU, GPU and SSD temperatures. Stop sampling processor utilization, disk activity, mounted volumes and per-process CPU and disk counters.
- A chart may omit interior vertices from a horizontal run, preserving gaps, endpoints, isolated samples and all cursor data. Time labels must stay correct across minute and grid changes. Keep the last 150 raw samples for the network rate plot. Preserve the independent hour, day, week and month series. Keep a maximum of five rows per process ranking. Rank memory processes on a separate serial actor. Retain the current display while awaiting fresh samples. A failed network read breaks the rate baseline. Compare footprint and repeated interaction latency on the same Mac with the same generated history.

- [TC-0023](../QA/TestCases/functional/TC-0023.md) Module selection and preference upgrades
- [TC-0024](../QA/TestCases/interactions/TC-0024.md) Keyboard navigation and view eviction
- [TC-0025](../QA/TestCases/performance/TC-0025.md) History storage and navigation performance

## Product behavior

| Area | Acceptance criteria |
| --- | --- |
| Status bar | Display upload over download, U over F, and the selected sensor. Refresh at the selected 1, 2 or 5 second cadence. Keep item identity and width stable during changes. Right-click opens Settings. |
| Network | Show address, connected interface, live rates, peaks, disconnected services and five processes. Keep session, today, seven-day and 30-day totals separate. Reset only the session and peaks. |
| Memory | Show pressure, app, wired, compressed, cached, active and available memory, five processes, swap and page rates. Ask for confirmation and OS authorization before clearing disk cache. Cancellation preserves data. |
| Sensors | Show available CPU and GPU groups, individual cores, storage temperature, fans, power, voltage and current. Distinguish stale and missing values. Support hide and restore. |
| Detail charts | Show the nearest timestamp and value. Support one hour, 24 hours, seven days and 30 days. Allow pointer movement across the window seam. Esc dismisses one layer at a time. |
| Cooling | Default to system control. Apply presets directly. Verify all required manual modes before writing targets. Check all requested targets after switching. Quit waits for automatic readback and warns if it fails. Reject invalid targets, unsupported hardware and conflicting control. Attempt recovery on stop, sleep, fault or lost heartbeat and report failed verification. |
| Persistence | Restore local aggregate history and settings. Exclude IPs and process names from history. Session counters restart at zero. Public IP requests require provider-specific opt-in. Show the country flag when known, display full IPv6 without ellipses, copy only the clicked public or local address and allow immediate refresh without concurrent requests. |
| Navigation | Keep Settings and Quit reachable with limited menu space. |

This table defines desired behavior. Each numbered case records what has been verified and which steps still need manual testing. The [QA guide](../QA/README.md#open-defects) lists known gaps and closed regressions.

## Archived behavior

- [TC-0020](../QA/TestCases/functional/TC-0020.md) CPU tick rollover applied to utilization through 0.3.0. It is outside the current regression suite.
