---
name: ecr-explore
description: Inspect ECR SwiftUI panel layout, scrolling, keyboard focus, pointer routing and graph hover on a Mac.
---

# ecr-explore

Create a short [charter](../../../QA/Templates/Exploration.md). Use swiftui-pro and exploratory-testing when available. Record the build, display scale and starting options. Run `./qa.sh layout` for deterministic renders and `./qa.sh panels` for internal actions.

Open each status item by its own physical trigger. Verify the selected module, title, first and last rows, footer, stable digits, long service names and five process rows as samples arrive. Compare native height with a short viewport. Expanded content must remain reachable. Check the notch, screen edges and display changes separately.

Move from a row to a graph, choose a period, cross a second row and press Esc twice. Check VoiceOver names and keyboard dismissal. Never apply a fan preset or confirm purge. Keep personal screen captures local. Log observed gaps with ecr-bugs.
