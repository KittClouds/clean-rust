# SEVEN-LAW-MINDS-A001 — Results

- **Campaign:** `seven-law-minds-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Seven Live Unmodified Donors:**
  1. `FORAGE-LAW` (`forage_law/v02/src`)
  2. `CREDIT-LAW` (`credit_law/src`)
  3. `ACT-LAW` (`act_law-a004/src`)
  4. `CBWA-V2` (`cbwa-v2/src`)
  5. `QUANTUM MIND EYE` (`eye-tiles/eye_10_quantum_mind/src`, companion `slm_eye_a001.exe`)
  6. `GLASSWING` (`glasswing-phoenix-a001/src`, `PHX_WingV3`)
  7. `MIMESIS` (`mimesis/src`)

## Build, Hygiene & Verification Summary

- **Static scan (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
- **`odin test`:** **2/2 PASS** (`2.55 s`, `0` memory leaks)
- **Main 6-organ binary:** `C:\orraea-odin-target\seven-law-minds-a001\seven_law_minds_a001.exe` (`227.13 ms`, `reactions_ok=10/10`, `det_ok=true`, `all_ok=true`, `origin_root=0xd2eb3c48388fabdb`)
- **Companion Quantum Mind Eye:** `C:\orraea-odin-target\seven-law-minds-a001\slm_eye_a001.exe` (`0.13 ms`, `det_ok=true`, `all_ok=true`, `pm_lift=true`, `specker_nolift=true`, `pm_cf_dual_x1e6=999999`, `tab_pm=25/25`, `tab_ghz=25/25`, `betti1=2`, `imposs_belnap=3`)
- **Pure-Python Oracle:** `SEVEN_LAW_MINDS_A001_ORACLE_OK = true`
  - Main dual-run JSON SHA-256: `8f0ca562b7ff7e4bff9abdeae475bdd8020d19f3e80908e9c1df0fd927759e43`
  - Eye dual-run JSON SHA-256: `b5be47d55dac6668b8d74c9822fe9b160a405082210b7f6c9d72ceb60b37513f`

## Complete 10-Reaction Scoreboard (`R01`–`R10`)

| ID | Cross-Organ Reaction | Key Measured Outcomes | Pass |
| --- | --- | --- | :---: |
| **`R01`** | `FORAGE-LAW → ACT-LAW` | Active minimax probing (`6` probes, `cost=10`) **quarantines lying pin (`quar=1`)**, resolves `win=1` (`ST_RESOLVED_UNIQUE`); `ACT-LAW` achieves **`res=0` exact (`1` law)** on clean data vs **`res=720`** residual blowup on raw unfiltered pins | PASS |
| **`R02`** | `ACT-LAW ↔ MIMESIS` | Forward: `ACT-LAW` discovers 2-law composed ecology (`C0+C2`, `res=0`) → `MM` clones blind (`SURE`, `0` mistakes, `2,767` pokes). Reverse: `MM` clones step table → `ACT-LAW.transmute_table` compresses 64-entry table into **`1` exact symbolic law (`res=0`)** | PASS |
| **`R03`** | `GLASSWING × ACT-LAW` (`A→B→A` Twin Memory) | `GW` Ash-to-Phoenix Vault: **`908 pm` (ON) vs `772 pm` (OFF), `+13.6 pp`, `4/4` full hits**; `ACT-LAW` Shelter/Wake: **sheltered `1`, woke `1`, `res=0`**; honest boundary: `ACT-LAW.transmute_table` refuses nonlinear `GW` XOR table (`ok=false, st=5`) | PASS |
| **`R04`** | `CREDIT-LAW` Exact 4-Organ Shapley | `phi = [ACT: 11,008, MM: 6,400, GW: 256, DUMMY: 0]`; `sum = 17,664 == 24 × 736` (`4! × v(grand_coalition)` **exact**); dummy organ earns exact `0` | PASS |
| **`R05`** | `CREDIT-LAW → FORAGE-LAW` Closed Repair | Compound 2-fault graph (`FAULT_COMPOUND=7`): **`176 → 0`** holdout L1; 4-stage reversible pipeline: localizes **stage `2`**, `0` err; `FORAGE-LAW` independently certifies repaired graph (`ST_RESOLVED_UNIQUE, win=1`) | PASS |
| **`R06`** | `CBWA-V2 × QUANTUM MIND EYE` (+ `MM` GF(2)) | Peres-Mermin 9-var #SAT: `5 eqs → 16`, `6 eqs → 0 UNSAT` (corroborated by live `eye_10_quantum_mind` `pm_lift=true`, `imposs_belnap=3`, `betti1=2`); shared-origin dedup `4 → 2`, nuisance proj `2`; `MM` cracks 4-bit LFSR (`ODD_EVEN`, `SURE`) → `CBWA` `16` valid vs `0` contradictory models | PASS |
| **`R07`** | `GLASSWING + MIMESIS + CREDIT-LAW` Forensic Audit | `GW` under 12.5% noise (`914 pm` live) → `MM` extracts exact `0`-mistake XOR (`SURE`); `CREDIT-LAW` Shapley awards `MM: +864`, `GW: +576`, and indicts sabotaged anti-clone at **`-1,920`** (`eff=true`) | PASS |
| **`R08`** | **Full 7-Organ Autonomous Scientist Loop** | `FORAGE` (`st=1, q=1`) → `ACT` (`res=0, woken=1`) + `GW` (`1,000 pm`) → `MM` (`SURE, 0 err`) → `CREDIT` (`repaired=0, shapley=true`) → `CBWA` (`4` valid / `0` adversarial) + `EYE` (`all_ok=true`), sealed `prov=0x0b5b1062bbd4fae9` | PASS |
| **`R09`** | **Three Causal Organ Ablations** | Removing `FORAGE` quarantine: `ACT` residual **`0 → 720`**; removing `CBWA` shared-origin binding: world count **`2 → 4` (`2×` inflation)**; removing `CREDIT` repair: graph holdout L1 **`0 ← 176`** | PASS |
| **`R10`** | **Five Honest Adversarial Walls** | `W1` white noise: `ACT=OK_REFUSED_NOISE`, `MM=!SURE`; `W2` 50% jammed pins: `FORAGE=ST_DOMAIN_OVERJAMMED(5)`; `W3` `STAGE_CLAMP`: strict `CREDIT=REFUSED_NON_INVERT(4)` vs selective rescue `OK_REPAIRED(1)`; `W4` Peres-Mermin 6-eq: `CBWA=0 UNSAT`; `W5` 6-wire bent table: `ACT transmute_table` honestly refuses (`ok=false, st=5`) | PASS |
