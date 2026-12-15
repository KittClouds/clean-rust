# CHIASMA BCI-02 · Phases B–G Scientist Handoff (V05)

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Qualification:** HOLD (awaiting independent scientific review; no promotion or BCI-03 authorized)

## Preserved & Newly Established Scope

1. **Zero Foundation Perturbation:** All 12 frozen population files (`foundation-v04/populations/MANIFEST.json`) and Foundation gate/ledger receipts remain intact and verified.
2. **All Mandatory Organs Passed With Zero Oracle Mismatches:**
   - Pure-`std`, `#![forbid(unsafe_code)]` Rust implementations for Phases B–F compiled offline into `D:\abyss-chiasma-bci02-target` (`--jobs 1`) and passed all assertions under the 2-CPU-affinity / 2 GiB Win32 Job Object guard.
   - Independently verified multi-limb exact binary32 dyadic arithmetic (Phase E) matches Python `Fraction`/integer rounding bit-for-bit (`0 / 12,288` mismatches).
   - **RC-H10** autonomous baseline selection succeeded purely over observable transport receipts & baseline applicability (`512` selections + alternative-baseline control, zero hidden oracle dependency).
   - Fresh-process recovery (`bci02_recovery_worker.exe`) verified atomicity across interruption boundaries (`before-stage` -> `old`, `after-stage` -> `old`, `after-publication` -> `new`) and rejected both hash-broken and hash-valid/semantically-corrupted checkpoints.
3. **Preserved Guarded Failures & Inheritance Limits:**
   - Preserved initial `phase-b-resurrection` (`THREAD_CAP_EXCEEDED` at OS threadpool count 3 under strict `MaxThreadsGuard=2`), initial `phase-c` rational sort defect (`199` polygon mismatches fixed by exact `Rat::cmp`), and initial `phase-e` test-constant typo (`rounding-jump` delta vs norm assertion) cleanly in [RESOURCE-LEDGER-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/RESOURCE-LEDGER-V05.json).
   - `Pass I` executable replay remains deferred; `H06` historical autonomous selector and `Living Eye V02` remain `UNAVAILABLE EVIDENCE`.

## Primary Evidence Files

- [FOUNDATION-EXIT-RECEIPT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/FOUNDATION-EXIT-RECEIPT-V05.json)
- [RESOURCE-LEDGER-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/RESOURCE-LEDGER-V05.json)
- [PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json)
- [PHASE-G-TERMINAL-ATLAS-V05.md](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/reports/PHASE-G-TERMINAL-ATLAS-V05.md)
