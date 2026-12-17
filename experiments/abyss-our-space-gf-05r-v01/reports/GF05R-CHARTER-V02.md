# GF-05R · The Continuity Reckoning · Corrected freeze binding

**Run identity:** `gf05r-continuity-reckoning-v01-a002`  
**Execution authority:** Owner GO, 2026-12-12  
**Scientific qualification:** HOLD

This binding supersedes the V01 charter's population action-count description. The V01 source files were frozen before evaluation and remain byte-identical. A manifest review found that the deterministic schedule contains 62 actions (two cycles of 12 inserts plus 11 deletes, followed by 16 updates), not 64. No fixture values or action were changed. V02 records the actual counts and has a distinct run identity. The earlier a001 receipt is retained as a superseded attempt.

All other scope, comparator and gate terms in [GF05R-CHARTER-V01.md](GF05R-CHARTER-V01.md) continue to apply: synthetic ranking frontier and lifecycle reconciliation only; exact top-k; no real archive traversal, semantic encoder, holdout, production integration or GF-06. Qualification remains HOLD.

## Corrected frozen inputs

DEV (128 candidates), SELECT (1,024), STRESS (16,384), and the six-object burst/deletion control are identical to the V01 frozen files. V02 population metadata verifies the on-disk SHA-256 values and derives `actions` from each serialized action array. The three main populations each have 62 actions. V03 remains a regression source, not a fresh GF-05R population.

