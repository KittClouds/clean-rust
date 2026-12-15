# FPI-00 Stage 0B.2B-I-D — Scientist Handoff (`FPI-00-0B2BI-DIVERSITY-V01`)

- **Disposition:** **`Decision_E_No_Useful_Acquisition_Improvement`** (`Qualification: HOLD`)
- **Authorization executed:** `BOUNDED_RULE_DIVERSITY_AND_CURRICULUM_DEVELOPMENT_ONLY` (`DEV_CONFIRM_0B2B` `54` rules strictly untouched)
- **Resource compliance:** **`1,927.485 / 2,400.0 CPU-s`** (`1,607.485s` measured clean + `320.0s` billed honestly for killed `task-3582` unpooled generator), `472.515s` unused; `max_inc_rss = 133.31 MiB`; `min_avail_ram = 5,150.09 MiB`.

## 1. Key Findings Across All Gates (`00–15`)

1. **Gate 00 Custody & L4 Terminology Reconciliation:** All `16` Stage `0B.2B-I-L` & `8` `0B.2B-I-P` checkpoints verified bit-for-bit. Explicitly reconciled `L4` train (`72` operand pairs = `144` worlds = `4 x 36` batches -> `4,320` world presentations; within-episode disjointness only) & diag (`36` pairs = `72` worlds = `1,152` individual queries / `576` paired slots; used for checkpoint selection) plus `0B.2B-I-L`'s `3` fast startup exits inside `4.0 CPU-s` (`452.547s` total).
2. **Gate 01 Frozen Query-Preservation Audit (`Q0..Q4` on `L4`):** Disabling query `M` writes alone (`Q1`) fails to fix `P0` (`0.669 -> 0.629` `s20261204`, `0.563 -> 0.578` `s20261205`), whereas resetting `h` alone (`Q2_h_reset`) recovers ALL lost accuracy (`0.9271` and `0.6832`). Shows recurrent `h` drift (+ trained single-step `0.5*M+0.5*obs_v` dependence, `Q3 != Q4`) drove `P0` sequential decay.
3. **Gate 02–03 Diversity Sets (`S2 c S6 c S18 c S54 c S135`) & Ceilings:** Full `GF(3)` slope span rank `4` reached by `S6` (`[6,4,4,4]` cov). `Exact_GF3` hits `1.0000` on `diag_L4`, `diag_S135`, and `diag_TUNE_fullrank`; `0.66172 / 0.55875` on `diag_TUNE_orig`. Support-free priors drop `0.500 -> 0.519 -> 0.449 -> 0.399 -> 0.360`.
4. **Gates 04–15 Matched `6 x 600`-Update Runs (`D0`, `D1`, `D2`):**
   - **Retention works, `S2` selection generalizes via exposure frequency (`D0/D1`), NOT ordering:** Both `D0` (`L4 = 0.9948 / 0.9792`, `S2 = 1.000 / 0.984`) and shuffled `D1` (`L4 = 0.9965 / 0.9965`) achieve near-`100%` on high-frequency `S2` (`~3,223–3,255` eps/rule) via `P` (`CI-B` drops to `8.7–48.4%`), while uniform `D2` (`123–196` eps/rule) reaches `0.3507 / 0.5946`.
   - **Zero Novel-Operation Acquisition (`Decision E`):** On unseen `E1` (`0.326–0.348`), `TUNE_orig rank-5` (`0.3158–0.3327` vs `>= 0.45` screen), and `TUNE_fullrank` (`0.3061–0.3414`), ALL `6` fits remain at uniform chance with negative/null `P` causal utility OOD (`A0 - CI-B` `TUNE_orig` CLL `+0.006 to +0.093 nat` worse than Zero-`P`!) despite reaching full numerical rank `8/8` (`eff_rank_2 = 2.11–2.42`).

## 2. All `21` Deliverable Files (`experiments/fpi-00-rule-diversity-0b2bid-v01/`)

1. `RULE-DIVERSITY-EXECUTION-CONTRACT.md`
2. `PREDECESSOR-CUSTODY-RECONCILIATION.json`
3. `QUERY-PRESERVATION-CAUSAL-ATLAS.md`
4. `NESTED-RULE-DIVERSITY-MANIFEST.json`
5. `STRUCTURAL-OPERATION-DIVERSITY-ATLAS.md`
6. `MATCHED-TRAINING-SCHEDULE-LOCK.json`
7. `NOVELTY-AND-EXPOSURE-AUDIT.json`
8. `REFERENCE-PRIOR-AND-SOLVER-ATLAS.md`
9. `DEVELOPMENTAL-TRAINING-TRAJECTORIES.jsonl`
10. `MILESTONE-CHECKPOINT-INTEGRITY.json`
11. `SEEN-AND-UNSEEN-OPERATION-ATLAS.md`
12. `CURRICULUM-ORDERING-CONTRAST.md`
13. `ACQUIRED-P-CAUSAL-DIVERSITY-ATLAS.md`
14. `DEVELOPMENTAL-RETENTION-REPORT.md`
15. `RULE-DIVERSITY-GEOMETRY-ATLAS.md`
16. `RULE-DIVERSITY-MATCHED-RESULTS.json`
17. `RESOURCE-LEDGER.jsonl`
18. `NEGATIVE-DATA-LEDGER.md`
19. `RULE-DIVERSITY-DISPOSITION.json`
20. `PROPOSED-NEXT-EXPEDITION.md` (`DESIGN_ONLY`, `HOLD`)
21. `SCIENTIST-HANDOFF.md`
