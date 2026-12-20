# Distinguishing-Sequence Witness Ledger (`SBP-06`)

- **`A1` Intervention twin (`(0, 0)` vs `(0, 1)`):** `COND_FLIP_X_IF_A -> READ_X` (`('COND_FLIP_X_IF_A', 'READ_X')`). Passive `READ_X` outputs `X=0` on both, yet intervention breaks symmetry.
- **`A2` Payload-identical Authority twins (`CURRENT` vs `DELAYED`):** `('READ_CURR',)` (`silent_stale_resurrections = 0`). Complete transition table frozen in [STAGE-A2-AUTHORITY-TRANSITIONS.json](file:///C:/code%20land/clean-rust/experiments/sbp-06-anatomy-of-function-v01/STAGE-A2-AUTHORITY-TRANSITIONS.json).
- **`A3` Static Snapshot vs Online FIFO (`(0, 1)` vs `(1, 0)`):** `('SHIFT_APP_0', 'READ_SUM')` (`01 -> 10` sum `1`, `10 -> 00` sum `0`).
- **`A4` Public Twins Information Boundary:** `learned_nuisance_public` accuracy = `0.4921` (`CI [0.4723, 0.5119]`); deferral coverage = `0.0000` (cond risk = `None`); privileged oracle = `1.0000`; public evidence positive control = `1.0000`.
