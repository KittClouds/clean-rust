# Gate 4 V02 — selection failure record (protocol R2.1 §3.2)

Recorded 2026-11-30. Append-only.

## What happened
- Stage-0 freeze written before inspection (`STAGE0_FREEZE.json`, seed commitment `ae19bad7…`).
- Selector run 1 stopped before any step: the brief lacked the seed. No document was inspected and nothing was written.
- Selector run 2 (seed committed, verified) ran the frozen script once. Result: FAIL `3 revision families with two eligible members; 8 required. Stopped; no corpus written.` No corpus, manifest or receipt exists.

## Why no retry with another seed
- The family count is determined by the universe and eligibility, not by the seed. The seed only orders selection. A different seed cannot make 8 families appear.
- Name-only check (no content read): 4 version-suffix groups with two or more files in the universe (`fas-s12-observer-plane-causal-dependence-v01`/`fas-s12-protocol`, `kammi-live-library-gateway-gap-closeout-20261129`/`gap-closeout`, `ssa-02`/`fit-preflight`, `ssa-02`/`ssa-cb-01-proposal`). Content eligibility reduces this to 3.
- Trying another seed to clear the quota would be selection shopping, and is not permitted.

## Decision required (owner)
The frozen rule cannot be met. Options, each needing a new protocol revision and new stage-0 freeze:
1. Lower the revision-family minimum to what the universe supports, and say so in the report.
2. Broaden the family definition (for example, same base name across directories, or authentic in-document version statements), with the broader rule frozen before any inspection.
3. Use Library-hosted documents that carry real revision histories (requires a new source-authorization decision, S1).
4. Drop the family requirement and limit revision-sensitive questions to authentic in-document version statements, with the category reduced accordingly.

Whatever is chosen, the protocol amendment is recorded, a new stage-0 freeze is written before any inspection, and the seed is recommitted. The failed attempt stays in the record.
