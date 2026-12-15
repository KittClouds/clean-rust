# Mechanism Readiness Report (`DV-00A.3b-M`)

**Campaign:** `discovery-virus-dv-00a-03b-mechanism-v01`  
**Terminal Disposition:** **`MECHANISM_SUPPORTED__COMPUTATIONAL_ECONOMY_UNRESOLVED`**  
**Authority:** `proposed` exploratory research (`Qualification: HOLD`)  
**Code Verification:** `cargo clippy --all-targets --release -- -D warnings` (`0` warnings), `cargo test --release` (`37 passed; 0 failed`), `25/25` negative controls (`perm F1 = 0.0000` vs real `0.8813`), exact independent replay (`sha256: be6a20bf2c6cb6a9c7e68cd2c964af18de144752956191b9406622c6a10ec267`).

## 1. Gate Summary (`10 / 12 PASS`, `2 / 12 FAIL`)

- **PASSED (`GA-G0..G6, G8, G10, G11`):** Zero leakage/integrity violations (`GA-G0`); exact `12,726` `AR_FRESH` `P6_B02` parity (`GA-G1`); `M4_BALANCED_BC3` on `GA_MECHANISM_FRESH` reached **`P = 0.9078, novel_R = 0.8563, eF1 = 0.8813`** (`GA-G2` passed cleanly vs `M0 = 0.3953`), **`joint_F1 = 0.6998`** vs `M1_JOINT = 0.5551` (`GA-G3`), identifiable conditional type acc **`0.9412`** (`GA-G4`), lowercase **`0.7500`** & nested **`1.0000`** (`GA-G5`), full separation + Brier `0.0200` / ECE `0.0398` (`GA-G6`), complete supervision/selection ledger (`GA-G8`), `fd = 3.26e-11` / `K0..K4` `<= 7.02e-7` (`GA-G10`), `12/12` `dv-acquisition-v1` fixtures (`GA-G11`).
- **FAILED HONESTLY (`GA-G7`, `GA-G9`):**
  1. **`GA-G7 FAIL`:** `DEV_ORIGINAL` regressed `-0.0400` (`0.9405` vs `0.9805`) under `CAL3_SHIFTED_PLATT` fitted solely on shifted `GA_CAL`.
  2. **`GA-G9 FAIL`:** Full `W1_shortrun` (`14,172` cands) ran `53.709–69.900 ms p50` (`> 50 ms`, `PROVISIONAL_PARTIAL_ISOLATION` `47.61%` CPU), even though micro-scoring alone (`K3 = 5.655 ms`) fits well within budget and `p95 <= 100 ms` (`79.608 ms`) passed.

## 2. Readiness Verdict for `DV-00A.3b-L` & `A5`

The **computational recognition mechanism** (factorized admission + conditional typing, `BC3` local boundary compatibility, generalized `C5` invariance features, `dv-acquisition-v1` adapter) is **scientifically verified and ready for separately authorized `DV-00A.3b-L` natural-language rendezvous**, subject to three explicit preconditions:
1. Quiet-host re-benchmark + `A5` selective candidate execution (`GA-G9` / `29.5K` Shortrun extraction cost).
2. Mixture calibration (`DEV + Atlas-CAL`) to protect known-source precision (`GA-G7`).
3. Tighter `tau_type` / OOD support tuning for natural ambiguous twins (`GA-H10`) and measurement of frozen `P6_B02` recall gaps on uncapitalized natural phrases (`GM02` analog).
