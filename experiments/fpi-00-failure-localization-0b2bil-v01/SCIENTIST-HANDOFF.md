# FPI-00 Stage 0B.2B-I-L — Scientist Handoff (`FPI-00-0B2BI-LOCALIZE-V01`)

- **Authorization executed:** `BOUNDED_ACQUISITION_FAILURE_LOCALIZATION_ONLY` (`Qualification: HOLD`)
- **Decision-Contract Outcomes:** **`Outcome C`** (`P0_MatchedFixedP_W64` succeeds on fixed `L3` `100%`, fails paired `L4` sequential switch `66.93%` / `56.25%`) and **`Outcome D`** (**`P1_PlasticCTM_FastP_T4_W64` passes BOTH `L3` (`100.0%`) and paired `L4` (`99.91% / 100.0%`, `CI-B` Zero-`P` collapse to `49.74% / 50.43%`)** within `<= 120` updates across both seeds `20261204` and `20261205`).
- **Resource Compliance:** **`452.547 / 1,200.0 CPU-s`** (`448.547s` measured + `4.0s` dev bug estimates), `747.453 CPU-s` unused; `max_inc_rss = 125.86 MiB`; `min_avail_ram = 5,357.66 MiB`. `DEV_CONFIRM_0B2B` (`54` rules) untouched.

## 1. Where the Predecessor Failure Is Cleanly Localized

1. **NOT Implementation / Transport (`Gates 00–01` PASS):** All `12` code checks pass with `0` material defects (`8` predecessor checkpoints verified bit-for-bit, ledger reconciled `585.670s` measured + `60.0s` conservative estimates + `0.047s` = `645.717s`). In frozen `0B.2B-I-P`, swapping authoritative labels on identical inputs flips `41.7–69.8%` of `P1` queries and propagates `||ΔP||_F = 0.88–2.31` with non-vanishing gradients (`dL/dP_ctx0 = 0.006–0.025`).
2. **NOT Representational Expressivity (`Gate 02` & `L3` PASS):** Symbolic proof across all `243` rules + `10,935 / 10,935` exact evaluations across all `135` `DEV_TRAIN` rules (`rank <= 1`, `||P||_F <= 2.2361 < 4.0`), and `100.0%` `L3` execution in both `P0` & `P1`.
3. **NOT Incapacity of `P` to Drive Within-Episode Execution (`L4` PASS FOR `P1`, FAIL FOR `P0`):** `P1` converts support experience into query-frozen `P` (`eff_rank_2 = 1.94–2.11`), yielding `99.91%–100.0%` paired accuracy (`TV_swap = 0.996–0.999`) where `P0` fails sequentially (`66.93% / 56.25%`) due to query-time `0.5*M_old + 0.5*obs_v` slot erosion (`indep_fork` reaches `91.58%` on `s20261204`).
4. **LOCALIZED BOTTLENECK:** **Multi-rule developmental meta-generalization & frozen linear probe accessibility** across `135 -> 27` disjoint rules (`Gate 03` Ridge probes sit at `0.302–0.357` coef / `0.319–0.368` derived query acc), whereas the `W64 + T=4 + P` computational substrate executes exact modular acquisition once meta-optimization succeeds (`L3`/`L4`).

## 2. All `19` Registered Deliverables (`experiments/fpi-00-failure-localization-0b2bil-v01/`)

1. `FAILURE-LOCALIZATION-EXECUTION-CONTRACT.md`
2. `PREDECESSOR-INTEGRITY-RECEIPTS.json`
3. `SUPPORT-QUERY-IMPLEMENTATION-AUDIT.md`
4. `SUPPORT-INFORMATION-TRANSPORT-ATLAS.md`
5. `ACQUISITION-GRADIENT-ANATOMY.md`
6. `MEMORY-COLLISION-ATLAS.md`
7. `RANK-ONE-EXPRESSIVITY-WITNESS.md`
8. `EXACT-EXPRESSIVITY-RECEIPTS.json`
9. `FROZEN-STATE-ACCESSIBILITY-REPORT.md`
10. `POSITIVE-CONTROL-POPULATION-LOCK.json`
11. `SINGLE-OPERATION-MICROFIT-RESULTS.json`
12. `TWO-OPERATION-ACQUISITION-RESULTS.json`
13. `POSITIVE-CONTROL-CAUSAL-ATLAS.md`
14. `ACQUISITION-GEOMETRY-COMPARISON.md`
15. `LOCALIZATION-RESOURCE-LEDGER.jsonl`
16. `NEGATIVE-DATA-LEDGER.md`
17. `ACQUISITION-FAILURE-DISPOSITION.json`
18. `PROPOSED-NEXT-EXPEDITION.md`
19. `SCIENTIST-HANDOFF.md`
