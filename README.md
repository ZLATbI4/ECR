<p align="center">
  <a href="https://github.com/ZLATbI4/ECR/releases/latest/download/Engine-Control-Room-arm64.dmg"><img src="docs/images/Download.svg" width="268" alt="Download the latest Engine Control Room DMG for Mac"></a>
</p>

<p align="center">
  <a href="https://github.com/ZLATbI4/ECR/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/ZLATbI4/ECR?label=Release&amp;color=1671d9&amp;logo=github"></a>
  <a href="https://github.com/ZLATbI4/ECR/actions/workflows/ci.yml"><img alt="CI on main" src="https://github.com/ZLATbI4/ECR/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <img alt="macOS 26 or later" src="https://img.shields.io/badge/macOS-26%2B-52647a?logo=apple">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple-Silicon-7055bc">
  <a href="#build-locally"><img alt="Swift 6.4" src="https://img.shields.io/badge/Swift-6.4-d74722?logo=swift&amp;logoColor=white"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/License-MIT-087f70"></a>
</p>

<h1 align="center">
  <img src="docs/images/Overview.png" width="100%" alt="Engine Control Room for Mac — Network, Memory and Sensors in the menu bar">
</h1>

**Engine Control Room** puts live network speeds, memory usage and temperature in your Mac’s menu bar. Click a reading to see what changed. Hover over a metric to explore up to 30 days of local history. ECR runs without a Dock icon or an account.

<p align="center">
  <a href="#inside-ecr">Screenshots</a> &nbsp; · &nbsp;
  <a href="#build-locally">Build locally</a> &nbsp; · &nbsp;
  <a href="#developing-with-ai">Developing with AI</a> &nbsp; · &nbsp;
  <a href="#fan-control">Fan control</a> &nbsp; · &nbsp;
  <a href="PRIVACY.md">Privacy policy</a> &nbsp; · &nbsp;
  <a href="LICENSE">License</a>
</p>

## Inside ECR

<p align="center">
  <a href="docs/images/Network.png"><img src="docs/images/Network.png" width="32%" alt="Network showing an IP copy confirmation above the addresses and traffic graphs"></a>
  <a href="docs/images/Memory.png"><img src="docs/images/Memory.png" width="30%" alt="Memory pressure, allocation breakdown, processes and swap"></a>
  <a href="docs/images/Sensors.png"><img src="docs/images/Sensors.png" width="29%" alt="Sensors showing Celsius readings, fan speeds, battery health and power"></a>
</p>

| With a panel open | What to look for |
| --- | --- |
| **⌘1 · Network** | Follow a spike in downloads to the busiest processes, then expand Data Transfer for daily totals. |
| **⌘2 · Memory** | Compare wired and compressed memory with swap usage and the largest apps. |
| **⌘3 · Sensors** | Check CPU and GPU temperatures, fan speeds and battery health. Pause on a sensor for its history. |

<img src="docs/images/Controls.png" width="100%" alt="Settings with optional update checks and notifications alongside Fans in the Iris theme">

[Settings](docs/images/Settings.png) and [Fans](docs/images/Fans.png) use the Iris tint here. Compare the same readings in [Celsius](docs/images/Sensors.png) and [Fahrenheit](docs/images/Fahrenheit.png). All screenshots use simulated readings, processes and addresses.

## App updates

Right-click a menu bar reading and choose **Check for Updates…** in [Settings](docs/images/Settings.png). The first version with this feature must be installed manually. Copy the app to Applications before updating.

- **Check GitHub daily** adds a blue dot to Settings when an update is ready for review.
- **Notify me about new versions** asks macOS for permission to show one reminder per build. Click the notification to review the release.
- **Download and install on quit** lets Sparkle stage an update and install it when ECR exits. Leave this off to review each installation first.

All three options start off. Updates require the same Apple signing team as the installed app. A local build signed by a different team cannot upgrade directly to the public release. Return fan control to System Controlled before switching builds.

For automated builds, see [GitHub releases and signing setup](docs/releases.md).

## Build locally

You’ll need an Apple silicon Mac running macOS 26 or later and Xcode with Swift 6.4. Open [Package.swift](Package.swift) in Xcode or run the commands below from the project root. SwiftPM downloads the pinned [Sparkle](https://github.com/sparkle-project/Sparkle) framework on the first build and verifies its checksum.

```sh
./test.sh
```

Run the [Swift tests](Tests/ECRTests/) and [fan simulation](Scripts/FanTests.m) in a logged-in Mac session. The address-copy test uses a separate macOS pasteboard. The tests require no signing identity and leave fan speeds unchanged.

To build the app and its helper, you’ll need an **Apple Development signing identity** in your keychain. If you’re updating an existing copy, return fan control to **System Controlled** and quit ECR first. The build replaces the app in the project root.

```sh
./build.sh
open "Engine Control Room.app"
```

The [build script](build.sh) uses the first available Apple Development identity. Set `ECR_SIGN_IDENTITY` to choose a different one. Keep the same team and app location across updates to avoid another approval prompt. The resulting app is signed for local use. The script does not notarize it.

## Using the menu bar

- **Open a panel** by clicking a reading. Click again to close it. With a panel open, use ⌘1, ⌘2 or ⌘3 to switch modules. Esc closes the detail first, then the panel.
- **Explore a chart** by hovering over a reading and moving into the side panel. Choose 1 Hour, 24 Hours, 7 Days or 30 Days. The cursor shows the nearest sample and timestamp. Each module remembers its range until you quit.
- **Customize the menu bar** by right-clicking a reading. Choose a sensor, set the update interval to 1, 2 or 5 seconds, or enable **Single icon**. If the menu bar is crowded, reopen ECR in Finder to reach Settings.
- **Change the appearance** in Settings → Appearance. Choose a tint and transparency, or switch between Celsius and Fahrenheit. This preserves history and fan thresholds. The system’s Reduce Transparency and Increase Contrast settings take precedence.

<details>
<summary>How to read the numbers</summary>

### Network

Expand **Data Transfer** for the current session, today, seven days and 30 days. ECR counts traffic while running. **Reset Session** clears the session totals and peaks. The interface counters come from macOS. Automatic selection sums `en*` interfaces, including local traffic. Select a tunnel explicitly to see its totals. Process rates use system-wide `nettop` figures and require two samples.

### Memory

**U** combines active, wired and compressed memory. **F** combines inactive and free memory. System reservations can account for a difference from physical capacity. **Pressure** estimates the share of wired and compressed memory. The system pressure level is read separately. Sizes use binary units labeled GB and MB.

**Purge Cache** asks for confirmation and system authorization before running `/usr/sbin/purge`. This clears the disk cache. Application allocations stay in place and subsequent file reads may slow temporarily. ECR never purges automatically.

### Sensors

The CPU average excludes low sentinel values from sleeping clusters. **Battery Charge** shows the current level. **Maximum Capacity** compares full-charge capacity with a new battery. ECR reads this percentage from the macOS power report at startup and every six hours, retrying after 15 minutes if the lookup fails. Charge and cycle counts come from the battery controller.

A dim sensor value is the last known reading. A dash means no reading is available. Use **Hide This Sensor** to remove a row and **Restore hidden sensors** in Settings to bring it back. A [fanless laptop](docs/images/Fanless.png) omits fan readings and controls. A [desktop without a battery](docs/images/Desktop.png) omits battery rows and the battery temperature picker option.

</details>

## Fan control

**macOS controls cooling by default. Hardware writes are experimental.** Live switching and reset were verified on one M2 Max MacBook Pro (Mac14,5). [Single-fan control](docs/images/SingleFan.png) was tested in simulation. ECR shows speeds alone when it cannot establish control support.

Keep other controllers in system mode. Avoid overrides when cooling or sensor readings are unreliable. Use only builds you trust for privileged actions.

1. In **Sensors**, hover over **Fan** or **Fans**. Choose **Enable Fan Control** and approve ECR under System Settings → General → Login Items & Extensions. Reopen Fans after approval.
2. Choose a profile and check **Mode** and **Live RPM**. Presets start immediately and have no time limit. **Medium** requests the midpoint and **High** the maximum. **Automatic Fan Rules** returns to Medium after a 5 °C (9 °F) drop. Move a slider to enter **Custom** and release to apply the target.
3. Select **System Controlled** to stop an override. Verify that each fan returns to automatic mode. ECR also checks this on quit. If restoration fails, check cooling immediately. The quit dialog offers retry, cancel and an explicit override.

<details>
<summary>How the privileged helper works</summary>

After upgrading from a build with the older fan service or switching signing teams, choose **Sensors → Fans → Enable Fan Control…** and approve the new background service if prompted. Updates with the same team and signing type reuse this registration.

ECR registers the bundled ECRBoost launch daemon on request through `SMAppService`. To disable it, return to **System Controlled** first, then use Login Items & Extensions.

The app and service check each other’s Apple signing team and identifiers. Only the console user’s signed client can open a session. The service accepts numeric profile parameters, heartbeat and reset over XPC. It validates the fan count, supported model and target ranges, refuses an occupied controller and keeps the initial system targets as a lower bound for the session.

The helper requests automatic mode on reset, sleep, loss of the heartbeat, missing readings, the 88 °C cutoff or a serious thermal state. It checks the resulting mode. Force-quitting the helper or a controller failure could prevent recovery. The private SMC interface may change between OS versions.

</details>

## Privacy

ECR stores chart history in `~/Library/Application Support/ECR/history.plist`. On save, it removes readings older than 30 days. Daily traffic totals cover today and the previous 29 local calendar days. Saved history excludes process names and IP addresses.

**Public IP lookup is off by default.** Enabling it lets Network request your public IP and country from `api.country.is`. Click a local or public address to copy just the IP. Read the [privacy policy](PRIVACY.md) for details on storage, migration and removing your data.

## Developing with AI

ECR includes the instructions, requirements and checks an AI coding agent needs to work from a fresh clone. Start with [AGENTS.md](AGENTS.md) and the [project context](.agents/qa-project-context.md). The seven [project skills](AGENTS.md#skills) cover regression selection, native tests, bug reports, visual review, interaction testing, performance and release checks.

| Step | What to do |
| --- | --- |
| Define the change | Find the observable behavior in the [requirements](docs/requirements.md) and follow its link to a numbered case. |
| Reproduce it | Use the case’s inputs to write a failing test or reproduce the problem at the actual UI control. Record a confirmed defect in the [QA index](QA/README.md#open-defects). |
| Implement and verify | Run the focused test, check a neighboring behavior and use the [QA guide](QA/README.md) to select broader checks. |
| Preserve the regression | Keep the test, the verified outcome and any manual gaps with the case. Close a defect only after the original trigger passes. |

For a concrete example, follow the [30-day history requirement](docs/requirements.md#history-and-privacy) through [TC-0012](QA/TestCases/integrations/TC-0012.md), the [retention tests](Tests/ECRTests/HistoryLifecycleTests.swift), the [implementation](Sources/ECR/History.swift) and the [verified fix](QA/Closed/integrations/BUG-0015.md).

With Python 3.9 or later, run `./qa.sh check` to validate the documentation and `./qa.sh test` to exercise the report lifecycle and native tests. On an unlocked Mac with a signing identity, `./qa.sh full` also checks layout, menu actions, memory and a separate signed build. The [worked example](QA/README.md#worked-example) shows how to repeat a single regression. Keep task notes, raw logs and personal captures local.

## Project artwork

Run `./Scripts/gallery.sh` on an unlocked Mac to refresh the screenshots from sample data. Review the images before committing. Keep live captures private.

<details>
<summary>Rebuild the app icon</summary>

```sh
swift Scripts/Icon.swift
iconutil -c icns .build/ECR.iconset -o Resources/ECR.icns
```

</details>
