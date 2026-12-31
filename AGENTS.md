# Engine Control Room agent guide

Open [Package.swift](Package.swift) in Xcode. ECR targets Apple Silicon and macOS 26 or later with Swift 6.4. Keep the interface in modern SwiftUI and use AppKit for system menu extras, window integration and event handling.

## Start here

- Read the [requirements](docs/requirements.md), [QA guide](QA/README.md) and [project context](.agents/qa-project-context.md). Find the matching numbered case and check for existing defects. If a local implementation log exists at `docs/plan.md`, read the relevant entries. A fresh checkout needs no prior conversations or private files.
- Whenever a design, visible copy, layout, theme, icon or other UI change affects the README presentation, run `./Scripts/gallery.sh` in an unlocked Mac session. Review every regenerated screenshot and spread at GitHub width for clipping, stale text and private data. Update the captions, alt text and links, and include the refreshed assets in the same change. Extend the synthetic fixtures when new UI needs coverage. Never publish live captures or use `--inspect` for README images. If rendering is blocked, record the outstanding refresh explicitly.
- After app changes, rebuild and verify the release, update the project-root Engine Control Room.app with a backup and gracefully restart it if running. Preserve unrelated edits, login preferences, history, local identifiers and private data. Keep logs, process names, addresses, local captures and personal machine paths out of source control. Keep all project documentation and QA records in English.
- For a localized change run the relevant checks and smoke the adjacent path. Expand for shared sampling, persistence, permissions or broad UI changes. Documentation-only edits need `./qa.sh check`. For a release candidate run `./qa.sh full` on an interactive Mac and review manual limits.
- Update acceptance criteria and numbered cases when behavior changes. Put a concise, reproducible result and any limits in each affected case. Keep the regression and evidence when closing a defect. See the [worked example](QA/README.md#worked-example).
- Keep task prompts, plans and investigation notes in `docs/local/` or `docs/plan.md`. Store per-run results in `QA/Runs/` and exploratory sessions in `QA/Exploration/`. Create those ignored paths only when needed. Never link from a shared document to a private file. Run `./qa.sh check` before handing off.
- Test the rendered interface at the actual trigger. Clicking an item in Settings does not cover menu bar pointer routing. Compare first and subsequent actions, long values, screen edges, alternate scaling, keyboard access and concurrent refresh.
- Default QA never invokes purge, applies a fan profile, changes login items, grants permissions or calls external services. Use mock inputs for control writes and recovery. Keep real hardware interventions separate from automated runs.

## Source map

| Area | Entry points |
| --- | --- |
| Menu actions, anchoring and panels | [Application](Sources/ECR/Application.swift), [StatusStrip](Sources/ECR/StatusStrip.swift), [PanelView](Sources/ECR/PanelView.swift) |
| Sampling and aggregation | [Monitor](Sources/ECR/Monitor.swift), [Sampler](Sources/ECR/Sampler.swift), [MacStats](Sources/MacStats/) |
| History and visualization | [History](Sources/ECR/History.swift), [sample storage](Sources/ECR/SampleValues.swift), [Legacy](Sources/ECR/Legacy.swift), [Charts](Sources/ECR/Charts.swift) |
| Privileged actions | [Fans](Sources/ECR/Fans.swift), [Boost](Helper/Boost.m), [CacheAction](Sources/ECR/CacheAction.swift) |
| Tests and packaging | [Swift Testing](Tests/ECRTests/), [fan doubles](Scripts/FanTests.m), [QA runner](qa.sh), [build](build.sh) |

## Skills

Use the project skills under `.agents/skills` even if the host only exposes them as files. Read the matching SKILL.md. The optional shared skills add depth where installed.

| Task | Project workflow | Optional shared skills |
| --- | --- | --- |
| Change impact and regression selection | [ecr-qa](.agents/skills/ecr-qa/SKILL.md) | qa-project-context, test-case-management, risk-based-testing |
| Native tests and asynchronous failures | [ecr-native-tests](.agents/skills/ecr-native-tests/SKILL.md) | axiom-testing, unit-testing, test-reliability |
| Report, reproduce, verify and close | [ecr-bugs](.agents/skills/ecr-bugs/SKILL.md) | bug-reproduction, ai-bug-triage, qa-report-humanizer |
| Liquid Glass, tint and transparency | [ecr-glass](.agents/skills/ecr-glass/SKILL.md) | swiftui-pro, swiftui-liquid-glass, accessibility-testing |
| Layout, VoiceOver and exploration | [ecr-explore](.agents/skills/ecr-explore/SKILL.md) | swiftui-pro, exploratory-testing, accessibility-testing, visual-testing |
| Pointer latency, UI hitches and memory leaks | [ecr-performance](.agents/skills/ecr-performance/SKILL.md) | performance-testing, swiftui-pro, video-understanding |
| Candidate audit | [ecr-release](.agents/skills/ecr-release/SKILL.md) | release-readiness, ai-qa-review |
