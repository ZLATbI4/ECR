# Engine Control Room QA context

## Product

Local macOS menu bar monitor. Critical flows are independent menu item clicks, upload and download updates, U/F memory and processes, thermal and battery readings, chart hover and period switching, fan recovery, cache confirmation, and history restoration. There is no deployed website.

## Tech Stack

Swift 6.4 package ECR, SwiftUI, Observation and AppKit. Objective-C MacStats reads Mach, IOKit and system counters. Local binary plists store history. Optional legacy SQLite import is read-only. ECRBoost is a separate local executable. The optional public IP lookup requires explicit configuration.

## Test Stack

Swift Testing in Tests/ECRTests with the Swift 6.4 toolchain. Objective-C doubles in Scripts/FanTests.m. Debug action smoke in Sources/ECR/Application.swift. Python 3.9+ standard library and zsh run record and bundle checks. Manual testing covers WindowServer pointer dispatch, VoiceOver, visible motion and hardware.

## CI/CD

[GitHub releases](../docs/releases.md) use the native test suite for pushes and pull requests. Version tags call the same suite before the protected production job signs and notarizes the DMG. Keep Apple credentials in environment secrets and run interactive checks locally.

Run [qa.sh](../qa.sh) locally. The runner stores metadata, hashes, console output and status under `.build/qa/`. UI fixtures use an isolated, ad hoc signed agent. Release checks require an Apple signing identity and build a separate candidate. Keep detailed records in the ignored `QA/Runs/` directory. Publish concise results and limits in the numbered cases.

## Environments

Use an Apple silicon Mac with macOS 26 or later and Xcode with Swift 6.4. Record the OS actually tested. A deployment target alone cannot establish runtime coverage. Run panels in an unlocked graphical session. Unit and menu smoke use in-memory options. Sensors and process counters are live read-only inputs. Use temporary files for persistence tests.

## Quality Goals

Target 100% of required automated checks passing, 9 of 9 internal menu actions and 6 of 6 in-process mouse events correct, all three local keyboard shortcuts functional, no open critical defects accepted for release, and zero real control writes from automation. Initial investigation thresholds on a comparable warm host are 100 ms for the first internal panel action and 50 ms for repeats. Log the sample size and visible symptoms separately. These targets guide investigation and are not measured display latency.

## Risk Areas

| Area | Impact × likelihood | Business impact | Evidence |
| --- | --- | --- | --- |
| Fan override and restoration | Critical × medium | Loss of system control | Simulated refusal, rollback, readback and recovery |
| Menu and hover routing | High × high | Main tools unreachable | Native actions plus pointer checks |
| Incorrect counters or history | High × medium | Misleading monitoring | Counter resets, 64-bit input, bucket and restart tests |
| Cache, IP and permissions | High × medium | Unintended actions or disclosure | Cancel paths, opt-in and isolation |
| Display placement and response | Medium × high | Clipping, flicker, stalled input | Scaled screens and transition samples |

## Team

The change author owns the regression test and verification summary. Agents can reproduce failures, implement changes and run isolated checks. Keep live hardware tests, permission changes and publication under human control.

## Conventions

Use stable module identities and accessibility labels ECR · Network, ECR · Memory and ECR · Sensors. Prefer condition checks and bounded waits. Record status per evidence layer. Never mark a real pointer, hardware or service case as passed on a mock result. New QA records use English.
