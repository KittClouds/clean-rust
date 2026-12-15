# CHIASMA BCI-02 · Reconciliation Addendum V06

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Qualification:** HOLD (awaiting formal Scientist/Owner crosswalk admission; exploratory BCI-03 math remains decoupled)

## 1. Reconciliation of `RC-H01..RC-H10` Hypothesis Crosswalk

- **Defect Identified:** `foundation-v04/HYPOTHESIS-DISPOSITION-MATRIX-V04.json` lists `RC-H01..RC-H10` without inline prose definitions, and the full operative commission conversation text is absent from disk (`MATHEMATICAL-LOCK-OWNER-GO-V01.txt` stores a 3,508-byte summary). Our prior `PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json` therefore **inferred** `RC-H04..RC-H07` onto First Incarnation `H04..H07`, `RC-H08` onto Phase D, and `RC-H09` onto Phase E.
- **Correction:** That inferred Phase-to-ID crosswalk is formally **retracted** for `RC-H04..RC-H09` (`CROSSWALK_OPEN_PENDING_ORIGINAL_COMMISSION_TEXT`). `BCI-01 H04..H07` and `BCI-02 RC-H01..RC-H10` remain separated.
- **Empirical Computation Unchanged & Reverified:** All computational organ gates remain `PASS` (`0` oracle mismatches across Phase B Resurrection, Phase C Chamber + Optional Geometry, Phase D Receipt Algebra, Phase E Numerical Bloodstream, and Phase F Continuity Ledger).

## 2. `RC-H10` Autonomous Baseline Selection Inspection & Bugfix

- **What V05 Actually Checked:** `run_phase_f_integrated_and_controls` tested `512` revocation probes (`b0.applicable = false`, `b1.applicable = true` at `step % 16 == 0`), exercising revoked-slot fallback only (`rc_h10_fallback_acquisitions: 0`).
- **Real Defect Caught in V06 Audit (`H10_AUDIT`):** Testing stateful 4-slot multi-baseline competition across all `8,192` transactions exposed **`7,085` tightness-suboptimal selections** caused by an early-return on `preferred_idx = 0` inside `autonomous_select_baseline`.
- **Fix Verified:** Updated `autonomous_select_baseline` to select strictly minimal `bound` (`min B`) across all applicable finite baselines. Re-running both `F` and `H10_AUDIT` across all **8,192** steps yields:
  - `enclosure_mismatches`: **`0`**
  - `multi_candidate_decisions` / `tightness_optimality_verified`: **`6,976` / `6,976`**
  - `strict_non_preferred_switches`: **`7,216`**
  - `overflow_or_revoked_fallbacks` (`NeedsAcquisition` -> lawful reacquisition -> exact parity): **`256`**
  - `zero_oracle_leakage`: **`true`**

## 3. Static Fresh-Process Checks vs. Genuine OS Interruption Tests

- **Static Fresh-Process Readback & Audit Checks (5/5, preserved from V05):** Tested recovery and rejection against pre-written fixture directories (`before-stage`, `after-stage`, `after-publication`, `corrupt-bytes`, `valid-hash-wrong-semantics`).
- **Genuine Win32 Crash-Interruption Tests (3/3, newly executed in V06):** Live writer processes (`bci02_recovery_worker.exe live-writer`) synchronously persisted disk artifacts, wrote partial/staging files, signaled exact persistence boundaries, and were **terminated mid-flight via Win32 `TerminateJobObject` (`guard = INTERRUPTION_AT_BOUNDARY`)**, after which separate fresh guarded recovery processes verified exact survival (`before-stage -> old`, `after-stage -> old` despite orphan `staging.tmp.partial`/`staging.json`, `after-publication -> new`).
