# FIREFLY XVII · CA-1R (`sbp-15-ca01-anchored-acquisition-v02`)

## Transport Recurrence Repair & Distributed Anchor Verification

- **Campaign:** `sbp-15-ca01-anchored-acquisition-v02` (Alias: `CA-1R`)
- **Camp:** VI · Mountain of Computational Continuity
- **Classification:** Targeted instrument repair (`Review: ai_only`, `Qualification: HOLD`, `15 minute` CPU-only envelope)
- **Immutable Parent Run:** `research:run:sbp-15-ca01-anchored-acquisition-v01:firefly17-ca01-20261203t1112z:a001`

## Scope
Isolates and repairs the 3-line `stage_p4_dim3.py` previous-state transport recurrence defect (`L_i = P_i R_{i-1}^{-1}`, `R_i = L_{i-1}^{-1}` evaluated before list append) without altering v01 files, verified through:
- **Stage R0:** Static blast-radius audit, exact `CA01R-REPAIR-DIFF.patch`, `60 DEV` instrument preflight (`8111, 8222, 8333`), pre-EVAL freeze.
- **Stage R1:** Nonidentity `e1/e3` swap witness, `197,568` exhaustive `GL(3,2)` first-link checks (`197,568/0` repaired vs `28,224/169,344` defective), multi-link invariants.
- **Stage R2:** `120` fresh `d=3, K=4` EVAL chains (`77101..81505`, `ca1r_p4_core_v02`), acquisition nonregression, and exhaustive `441,840` subset candidate-set mask checks (`3,360` singles, `45,360` pairs, `393,120` triples).
- **Stage R3:** `360` matched predecessor-delivery withholding forks, contradiction block, missing-product halt, and `CA-1` 8-item historical reconciliation.
- **Stage R4:** Certified Win32 `0x4000` priority & `K32GetProcessMemoryInfo` monitoring, indexable source/diff companions, and Gates `R-A..R-G`.
