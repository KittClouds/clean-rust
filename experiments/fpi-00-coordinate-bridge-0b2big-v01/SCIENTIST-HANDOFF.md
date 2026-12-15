# FPI-00 Stage 0B.2B-I-G — Scientist Handoff (`FPI-00-0B2BI-COORDINATE-V01`)

- **Disposition:** **`Decision A`** (Coordinate-Assisted Novel Acquisition confirmed in BOTH seeds including strict `TUNE -> TUNE`) + **`Decision C`** (Partial Coordinate Rescue: `G1 vs G3` basis dependence & `34–39%` joint ceiling) | **`Qualification: HOLD`**
- **Authorization executed:** `BOUNDED_PUBLIC_COORDINATE_TRANSPORT_DIAGNOSTIC_ONLY` (`0` fits, `16/16` frozen `u300` checkpoints evaluated unchanged, `54` `DEV_CONFIRM` rules unmaterialized)
- **Resource compliance (`PASS`, Hard-Stop Active):** **`37.8907 / 600.0 CPU-s`** (incl. `7.0 s` billed dev failure), `562.1093 s` unused, `max_inc_rss = 38.26 MiB`, **`min_avail_ram = 6,963.68 MiB >= 2,048 MiB`** across all checks.

## 1. Central Scientific Answer Across All `12` Gates

1. **Gate 00 Predecessor Reconciliation & Custody:** Documented the `739.55 MiB < 2,048 MiB` host-RAM floor breach during `0B.2B-I-CM` `Fit_R_M01_s20261204` (`NONCOMPLIANT_TRANSIENT_HOST_RAM_FLOOR`), preserved `65.0 CPU-s` failed attempt billing (`task-3847` `DEV_TRAIN`-only check), verified all `64/64` milestone & `16/16` `u300` hashes, and enforced active hard-stop `check_resource_guard`.
2. **Gates 01–04 Public Adapter & Firewall:** Deterministic label-free `G1_lex_canonical` (`t, B = [s1-t..s4-t], u = B^-1(x-t) mod 3`; non-streaming `8`-operand buffer, `36 B/ep`, `0.2344 s` total) verified `729/729` (`243 × 3`) symbolic parity. Evaluator firewall across `108` `TUNE_R` excluded `29` (`13` `DEV_PREFLIGHT`, `16` sealed `DEV_CONFIRM`), yielding **`Cohort_G1_79` (`61 TUNE->TRAIN`, `18` strict unseen `TUNE->TUNE`)**, `Cohort_G012_41` (`33 / 8`), and `Cohort_G13_55` (`15` `TUNE`).
3. **Gates 05–08 Rescue of `K_M11` on Both Seeds & Unseen `TUNE -> TUNE` (`Decision A`):**
   - `K_M11_s20261204`: `G0 = 0.3362 -> G1 = 0.5752` (**`TUNE->TUNE 18`: `0.3090 -> 0.6042`, cluster `+0.2991 [+0.121, +0.478]`, `P_cll = +0.3158`**, overall `P_cll = +0.3365`, `joint_omega_x = 0.3797 / 0.3889`).
   - `K_M11_s20261205`: `G0 = 0.3323 -> G1 = 0.5696` (**`TUNE->TUNE 18`: `0.3403 -> 0.5868`, cluster `+0.2545 [+0.083, +0.426]`, `P_cll = +0.3272`**, overall `P_cll = +0.3082`, `joint_omega_x = 0.3418 / 0.3889`).
   - Double dissociation: **`G2_scramble` (`Cohort_G012_41`) gives `0.3262 / 0.3582`** (`G1 - G2 = +0.3211 / +0.1871`), and **all `8` `Branch R` checkpoints remain at `0.327–0.368` under `G1`**. `243`-rule pushforward matches native `u` to `1.9e-7` whereas marginal `x` multiplication fails (`0.586–0.635` divergence).
4. **Gates 09–10 Basis Sensitivity & Resource Frontier (`Decision C`):** Lawful frame change `G1 vs G3` shifts predictions (`hard_agree = 44.4% / 40.3%`, `TV = 0.297 / 0.240`; `G3` hits `0.6341` on `s20261204` vs `0.5114` on `s20261205`); fixed-frame permutation shifts `TV = 0.069 / 0.070`. Exact `GF(3)` solves raw inputs in `0.0156 s`.

## 2. All `17` Deliverables (`experiments/fpi-00-coordinate-bridge-0b2big-v01/`)

1. `COORDINATE-BRIDGE-EXECUTION-CONTRACT.md`
2. `COMPOSITIONAL-PREDECESSOR-RECONCILIATION.md`
3. `PUBLIC-AFFINE-ADAPTER-SPEC.md`
4. `EXACT-COORDINATE-PARITY-RECEIPTS.json`
5. `ADAPTER-INFORMATION-FIREWALL.json`
6. `NOVELTY-AND-POPULATION-ADMISSION-ATLAS.md`
7. `FROZEN-CHECKPOINT-INTEGRITY.json`
8. `COORDINATE-BRIDGE-MATCHED-RESULTS.json`
9. `COEFFICIENT-REPRESENTATION-TRANSPORT.md`
10. `ACQUIRED-P-CAUSAL-TRANSPORT-ATLAS.md`
11. `BASIS-AND-PRESENTATION-SENSITIVITY.md`
12. `COORDINATE-COMPATIBILITY-RESOURCE-FRONTIER.md`
13. `RESOURCE-LEDGER.jsonl`
14. `NEGATIVE-DATA-LEDGER.md`
15. `COORDINATE-BRIDGE-DISPOSITION.json`
16. `PROPOSED-NEXT-EXPEDITION.md` (`DESIGN_ONLY`, `HOLD`)
17. `SCIENTIST-HANDOFF.md`
