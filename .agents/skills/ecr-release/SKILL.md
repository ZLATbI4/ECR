---
name: ecr-release
description: Audit a local Engine Control Room candidate, verify macOS deployment and signatures and summarize remaining risks.
---

# ecr-release

Run `./qa.sh full` from the project root in an unlocked graphical session. Review the private log, result and source hashes. Check [TC-0018](../../../QA/TestCases/integrations/TC-0018.md) for the app identity, UI agent flag, executable names, signature and both minimum versions.

Compare the rendered fixtures with the layout expectations. Review open defects, coverage of the physical pointer, optional services, accessibility, OS versions actually run and any control paths tested only with doubles. Record the candidate hash, risks and readiness in a local [run record](../../../QA/Templates/Run.md) under `QA/Runs/`.

Keep the candidate separate from the working app. Local signing verifies the app and helper identities. Distribution and notarization require separate review. Do not install a login item, deploy, publish, change fan state or run disk purge as part of a review.
