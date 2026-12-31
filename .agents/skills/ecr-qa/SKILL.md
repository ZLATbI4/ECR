---
name: ecr-qa
description: Select ECR regression tests, map acceptance criteria and record QA results for macOS changes.
---

# ecr-qa

Read the [context](../../qa-project-context.md) and [acceptance map](../../../docs/requirements.md). Identify the trigger, component, user impact and neighboring behavior. Search the numbered cases before creating one.

1. Reproduce with the current build and record the initial state. Use a temporary fixture for history and isolated options for UI tests.
2. Route counters or persistence to ecr-native-tests, window changes to ecr-explore and latency or retained memory to ecr-performance. Use ecr-bugs for discrepancies.
3. Run the narrow check first and expand to `./qa.sh full` for shared behavior or packaging. Record the actual command, OS, build, sample size, result and remaining manual checks in a local copy of the [run template](../../../QA/Templates/Run.md) under `QA/Runs/`.
4. Summarize the verified scope in the relevant case, preserve prior evidence locally, then run `./qa.sh check`. Report a manual result separately from automated coverage.
