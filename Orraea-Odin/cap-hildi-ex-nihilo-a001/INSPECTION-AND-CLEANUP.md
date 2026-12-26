# CAP-HILDI-EX-NIHILO-a001 · Mandatory Inspection & Cleanup Receipt

**Campaign:** `cap-hildi-ex-nihilo-a001`  
**Policy:** `AGENTS.md` Mandatory · Inspect & Clean Up (Preflight, Post-Implementation, Engineering Cleanup & Final Adversarial Self-Review)  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## 1. What Was Inspected

- All 4 newly authored Odin files ([ex_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/src/ex_types.odin), [ex_worlds.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/src/ex_worlds.odin), [ex_grammars.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/src/ex_grammars.odin), [ex_evolution.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/src/ex_evolution.odin)) and build/oracle scripts (`build.ps1`, `oracles/verify_ex_nihilo.py`).
- Exact execution paths of all 6 grammar proposers (`G0..G5`), unified `ex_score_atom` / `ex_coherence_gate_b`, atomic conservation `ex_tx_apply`, live `cbwa-v2` serialization/reopen, and the 4-phase evolutionary reactor.
- Independent Python verification (`verify_ex_nihilo.py --mode=full`): static hygiene, 6/6 bit-exact world digest parity, 10/10 preflight, 0 conservation drifts across 2,687,415 transactions, live donor counts, and 129/129 donor custody.

## 2. Defects Discovered

1. **Outlier Contamination in Initial `G1` Additive Gauge Mean (`EX-HC0`):** Sparse `±15` exceptions corrupted row/column mean estimates when `cnt == 0`.
2. **Disconnected Parity Component Blindness in Initial `G5` Modulated Gate (`EX-HC0`):** Seeding only one row left the second disjoint GF(2) parity component (`par_a = 1, par_b = 1^p`) unpropagated (50% of carrier missed).
3. **In-Sample Overfit Bias & Overcharged MDL Lengths (`EX-HC1`):** Scoring by `l1a + l1b` and overcharging `G5` at `4N+40` bits instead of its true `2N+24` bits biased tournaments toward `G4`.
4. **Premature Early-Pass Hijacking (`EX-HC1`/`EX-HC2`):** Crystallizing at 25–50% observation density let low-DOF `G0`/`G4` cannibalize residuals before `G1`/`G5` had sufficient per-row coverage.

## 3. What Was Repaired, Removed, or Consolidated

- **Repaired** all 4 defects: exact integer median solver for `G1`, dual-component GF(2) seeding + post-certification full-$\Omega$ polish for `G5`, honest Shannon MDL bit lengths + strict $\Omega_B$ scoring (`8*l1b - 4*mdl_bits`), and `min_obs = (5/8)*N^2` tournament readiness gate.
- **Removed** all temporary `[E06/E09 DIAG]` diagnostic print statements prior to final build and 600-second run.
- **Preserved** all 129 frozen donor files and the sibling `cap-polygenesis-a001/` branch completely untouched (`0/0/0`).

## 4. Experiments Re-Run & Verified After Final Code State

- Final clean build (`605,184 B`, SHA-256 `46164af9a65be9d5f7d8441ed0624290ecd7a2844f6a53d915fe4dff5d85d775`), `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`.
- 10/10 preflight (`PREFLIGHT-RECEIPT.json`), 600,112 ms 4-phase Evolutionary Reactor (`1,019,900` trials, `1,189,405,519` obs, `2,687,415` transactions, **`0` drifts**), and independent Python oracle (`ORACLE-VERIFY.json`): **ALL PASS**.

## 5. Adversarial Self-Review — What Remains Unresolved

1. **Regime-switch transient interference (EX-NR-01):** `107/1,017` losses on `S5` and `90/1,018` on `S6` vs `Rank1_Only` during transient contradiction windows (even while winning net MAE on both).
2. **No online atomic grammar-upgrade replacement (EX-NR-03):** Waiting until `62.5%` observation density increases early Pass-1 prequential error; an atomic `G0 -> G1/G5` upgrade transaction would enable both eager Pass-1 learning and optimal final grammar selection.
3. **Dimension cap $N \le 64$ & 6-grammar closure (EX-NR-04):** Does not yet scale to $N=128$ (`Mask128`) or arbitrary non-grammar dense structures.
4. **S3 trailing Reference CAP (EX-NR-02):** `1.489` vs Reference `CAP-POLYGENESIS` `1.388` MAE.
5. **Review level:** `ai_only_self_audit`; scientific qualification remains **`HOLD`**.
