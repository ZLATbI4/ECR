---
name: ecr-bugs
description: Reproduce, file, link, retest and archive ECR bugs with numbered cases and sanitized evidence.
---

# ecr-bugs

Search [open and closed records](../../../QA/README.md#open-defects) and the requirements map first. Record build, OS, hardware, scale, data state, exact input and reproduction frequency. Separate observations from hypotheses.

1. Reuse a regression case or allocate one with `python3 QA/records.py case interactions "Title"`. Choose the appropriate category from the QA guide. Link it from the matching requirement.
2. Run `python3 QA/records.py bug interactions "Title" --case TC-XXXX` with the real ID. Complete every draft field. Include expected and actual outcomes, severity and a concise description of the evidence. Link to a shared test if available. Keep session records local.
3. Repeat the original input on the candidate and test an adjacent behavior. Keep the issue open for any missing or failed original trigger. Update Verification with the current status and the scope of the retest.
4. Only after Pass, use `python3 QA/records.py close BUG-XXXX --evidence "Build, environment, trigger, outcome and report"`. Verify the archive, links and counters with `./qa.sh check`.
