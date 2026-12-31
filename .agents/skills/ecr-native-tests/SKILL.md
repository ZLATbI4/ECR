---
name: ecr-native-tests
description: Write or run Swift Testing and Objective-C regression tests for ECR metrics, history, event ordering and simulated fan controls.
---

# ecr-native-tests

Use [native tests](../../../Tests/ECRTests/) for deterministic calculations. Check the shared axiom-testing guide when available. Use `@Test`, explicit inputs and one observable outcome per assertion. Keep AppKit state on the main actor. Construct `Monitor(isolated: true)`. Never let a personal preference skip an assertion.

- Counters need zero, reset, wrap, elapsed time and mixed physical and tunnel fixtures. History needs boundary dates, restart, out-of-order samples and a temporary URL.
- For hover races, dispatch a stale exit after a newer entry, await a bounded condition and verify that dismissal cannot reopen the panel.
- Use [fan doubles](../../../Scripts/FanTests.m) for refusal, rollback and recovery. Never run a hardware write during QA.

Run `swift test --filter <testName>` for diagnosis and `./qa.sh test` for the native group. Preserve the initial failure and retest evidence. A test that cannot reach its assertion needs repair.
