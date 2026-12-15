# Failure ledger: cross-organ graph exercise (G0-G5)

Every failed attempt made while building the exercise. None of them was overwritten by a claim of success. The final receipt is `cross-organ-exercise-v01.json`.

## Attempt 1 · engineering failure, fixed

- Symptom: `exercise failed: InvalidInput("duplicate revision ID r1")`.
- Cause: every resource used revision id `r1`. The Memory Ascent database requires revision ids to be unique across the whole database.
- Effect: no receipt was written. The fixture database was rebuilt from scratch on the next run.
- Fix: revision ids are `<resource>-r1`, and the superseding revision is `<resource>-r2`.

## Attempt 2 · measurement-pipeline defect, fixed

- Symptom: the fixture ran and the arms produced the expected traversal counts, but every acquired-evidence resolution failed. Lineage arm: 0 resolved, 24 failures. Identity arm: 0 resolved, 30 failures. Error: `BindingMismatch`.
- Cause: the source binding carried the evidence-line span (0 to end of first line). The core requires the binding span to name the whole revision (start 0 to the revision's byte length), and takes the requested sub-span as a separate argument.
- Effect: the receipt from this attempt was overwritten by attempt 3. The counts above were read from its printed JSON before it was overwritten.
- Fix: the binding spans the whole revision. The requested span is the first evidence line.

## Attempt 3 · passed

- Full receipt: `cross-organ-exercise-v01.json`.
- Test log: `memory-ascent-graph-test.log` (4 tests, 0 failures, 0 warnings).
