# CHIASMA BCI-02 · Phases B–G Native Terminal Atlas (V05)

**Qualification:** HOLD  
**Authority:** `OWNER:GO · BCI-02 · Native Construction Resource Amendment V03`  
**Build Target:** `D:\abyss-chiasma-bci02-target` (`8,530,145` bytes) | **G: Untouched:** `true`

## 1. Resource Accounting Summary

- **Amended Cumulative Ceilings:** `3,600.0` CPU-s / `7,200.0` wall-s (`2` logical processors affinity, `2 GiB` Job RSS ceiling, `6 GiB` host RAM floor, `4 GiB` D: floor).
- **Prior Foundation V04 Debit Preserved:** `1793.7059999999997` CPU-s / `241.579` wall-s.
- **Native Phases B–F + Guarded Builds Total Debit:** `42.834375` CPU-s across `16` logged Job invocations (including 3 preserved stopped/failed invocations).
- **Remaining Post-Expedition Balance:** `1763.459625` CPU-s / `6909.929717` wall-s.
- **Verified Hash-Chained Journals (`native/runs/`):** `16` journals checked with zero chain breaks.

## 2. Phase Results Against Immutable Frozen V04 Confirmation Populations

- **Phase B · Resurrection Engine** ([PHASE-B-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-B-RESULT-V05.json)): `64` models, `16384` exhaustive contexts, `4096` toggles, `0` oracle mismatches, `0` certificate failures, `6` adverse controls rejected (`gate_passed: True`).
- **Phase C · Forgetting Chamber + Optional Geometric Arm** ([PHASE-C-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-C-RESULT-V05.json)):
  - *Mandatory Chamber:* `4096` dynamic transitions, `1133` resurrections, `595` unchanged-output invalidated proofs, `0` mismatches, `4` negative controls rejected (`mandatory_chamber_passed: True`).
  - *Optional Geometric Arm (`RC-H03`):* `48` models, `1536` polygon states (`690` restorations, `142` sequential deletions, `519` empty), `0` mismatches (`optional_geometry_arm_passed: True`).
- **Phase D · Receipt Algebra** ([PHASE-D-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-D-RESULT-V05.json)): `4096` compositions, `1048576` context checks, `45281` minimal antichain terms vs `65536` raw records (`4090` strict reductions), `4095` triple associativity checks, `2845` omitted-term controls rejected, `0` mismatches (`gate_passed: True`).
- **Phase E · Numerical Bloodstream** ([PHASE-E-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-E-RESULT-V05.json)): `12288` exact multi-limb integer records (`11,903` finite intervals, `385` overflow refusals, `8192` cumulative history checks: `7373` net tighter, `10` path tighter, `809` ties), `7` named controls passed, `3` named refusals verified, `0` mismatches (`gate_passed: True`).
- **Phase F · Continuity Ledger & Fresh-Process Recovery** ([PHASE-F-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-F-RESULT-V05.json)): `64` models, `8192` transactions (`0` finite/numerical mismatches, `512` autonomous `RC-H10` boundary selections, `1` alternative-baseline recovery control), PLUS 5 external Win32-guarded fresh-process `bci02_recovery_worker.exe` verification runs covering `before-stage`, `after-stage`, `after-publication`, `corrupt-bytes`, and `valid-hash-wrong-semantics`.
