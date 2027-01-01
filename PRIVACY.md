# Engine Control Room privacy policy

Effective January 1, 2027

Engine Control Room (ECR) runs on your Mac without an account. ECR does not send analytics, advertising data or crash reports to the developer.

## What stays on your Mac

ECR reads network interface counters, addresses, process activity, memory, temperature, power, battery and fan readings. It reads the local macOS power report for maximum battery capacity. Network monitoring uses counters and does not inspect the contents of your traffic.

- Preferences are stored in the `local.zlatych.ECR` defaults domain.
- ECR stores aggregate readings and daily traffic totals in `~/Library/Application Support/ECR/history.plist`. Saved history excludes process names and IP addresses. ECR automatically removes chart readings older than 30 days. Daily traffic totals cover today and the previous 29 local calendar days. If entries expire while ECR is closed, the next successful save after launch removes them from the file.
- ECR can migrate older preferences and history. If both the current and previous history files are missing, it can import numeric readings from a local iStat Menus database opened read-only. Before replacing a corrupt current history file, ECR saves a copy ending in `.backup` in the same directory. These copies remain until you remove them.
- Copying an address places it on the system clipboard. Optional fan control communicates with a privileged helper on this Mac.

## Optional public IP lookup

External lookup is off by default. If enabled, the Network panel requests your public IP and country from [country.is](https://country.is/) over HTTPS. The provider receives your public IP and standard connection metadata. Its handling of requests is outside ECR’s control. ECR uses an ephemeral session and does not attach monitoring history or process lists. Manual refresh bypasses the five-minute interval.

Turn off **Public IP and country via country.is** in Settings to stop future lookups.

## Optional application updates

A manual check or an enabled daily check contacts GitHub Releases and its delivery servers over HTTPS through Sparkle. These requests expose your IP address, app version and standard connection metadata. ECR does not attach sensor data, process lists or history. Sparkle system profiling is off. Downloads occur when you choose an update or enable installation on quit.

Settings lets you disable future checks and optional macOS reminders. ECR stores the last check date and the build last announced on this Mac. Disabling automatic checks also disables future automatic downloads. An already staged update may still install on exit.

## Your choices

Quit ECR before deleting its history file. To clear preferences, run `defaults delete local.zlatych.ECR` while ECR is closed. Removing the app alone can leave these files behind. Older local sources may populate history again on launch. Disable login items or the optional helper in System Settings separately.

Debug captures can contain addresses and process names. Review files before sharing. For privacy questions, contact the repository maintainer through GitHub without posting private readings or logs.
