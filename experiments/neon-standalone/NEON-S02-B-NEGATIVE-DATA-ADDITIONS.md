# NEON-STANDALONE · S02-A-F01 & S02-B Negative-Data Ledger Additions

**Stages:** `NEON-S02-A-F01` & `NEON-S02-B`  
**Parent Ledgers:** [NEON-NEGATIVE-DATA-LEDGER.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-NEGATIVE-DATA-LEDGER.md) (`12` S00) + [NEON-S01-NEGATIVE-DATA-ADDITIONS.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-NEGATIVE-DATA-ADDITIONS.md) (`3` S01) + [NEON-S02-A-NEGATIVE-DATA-ADDITIONS.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-NEGATIVE-DATA-ADDITIONS.md) (`5` S02-A)  
**New Entries Added:** `ND-S02B-01` through `ND-S02B-06`

---

## ND-S02B-01 · Plain-English Non-Identifier Surface Admissions Under `CharNgram` Without `OrigCov` (`S02-A-F01`)
- **Observation:** While channel-scoping `OrigCov` to `A123` eliminated `100%` of reintroduced `A2` lexical-shortening drift (`0/8` on `it3_cov_*`) and preserved `0` new explicit identity violations across all `104` frozen safety cases, `CharNgram_3_5_TFIDF` itself (having no `OrigCov` by design) surfaced `9` plain-English non-identifier distractors (`it3_cov_01..08`, `it3_sem_03`) on the `48`-doc It3 suite and `2` wrong-sense homonyms (`phx_dev_10`, `phx_dev_13`) on the `36`-doc It0 suite into the inspection pool.
- **Consequence:** `CharNgram_3_5_TFIDF` is a surface-variation discovery channel, NOT a semantic or topical-drift filter; downstream ranking (`S02-B`) and semantic discrimination (`S02-D`) must handle plain-English surface distractors inside the inspection pool.

## ND-S02B-02 · Single-Channel Fixed-Pool Rankers Fail to Reach the `1/3 H_R` Target (`77.21%`) Alone
- **Observation:** Over the identical frozen `F01_MultiEnt_B20` pool, neither single-channel `B1_CharNgram` (`75.68%`, `+6.26 pp [-0.75, +14.24]`, CI crosses zero, `9` losses vs `B0`, `32` irrelevant semantic distractors) nor `B2_BM25F_FullPool` (`74.67%`, `+5.24 pp`, `22.4%` of $H_R$) reached the `77.21%` target.
- **Consequence:** Cross-channel fusion (`B3_RRF_3Way`, `B4_MinMax_Equal`, `B5_DetLexStruct`) is strictly necessary to realize the frozen multi-channel inventory.

## ND-S02B-03 · Collapsing `L0` and `A123` into 2-Way `B3b_RRF_E_Char` Loses `-4.21 pp` vs 3-Way `B3_RRF_3Way`
- **Observation:** `B3b_RRF_E_Char` (`74.15%`, `+4.73 pp [-0.19, +11.35]`, fails target) underperformed `B3_RRF_3Way` (`78.36%`, `+8.93 pp [+2.63, +16.75]`) by `-4.21 pp`.
- **Mechanism:** Keeping `L0` and `A123` as separate RRF voters gives documents corroborated by BOTH literal `L0` and lexical alternate `A123` a double lexical vote against high-overlap single-channel distractors (`high_overlap_distractor`: `78.33%` in `B3_RRF_3Way` vs `64.50%` in `B4_MinMax_Equal`), whereas collapsing them into `E` overweight-equalizes single-channel `CharNgram` rank noise.

## ND-S02B-04 · Normalized-Score Fusion (`B4_MinMax_Equal`, `B4b_ZScore_Equal`) Elevates Semantic Distractor Intrusion
- **Observation:** Although both `B4_MinMax_Equal` (`77.58%`) and `B4b_ZScore_Equal` (`77.41%`) met the `77.21%` target, both increased irrelevant semantic distractors in top-10 from `29` (`B0_FixedPool` / `B3_RRF_3Way`) to **`32`** (`+1` `role_reversal`, `+2` `scope_difference`) and promoted `27` `partial_entity_inspectable` docs into top-10 (`17` irrelevant) vs `18` (`14` irrelevant) under `B3_RRF_3Way`.
- **Consequence:** Rank-based `B3_RRF_3Way` and tier-aware `B5_DetLexStruct` are safer calibration baselines than unweighted score normalization.

## ND-S02B-05 · Family-Level `role_reversal` Regression (+1) in `B5_DetLexStruct` (Unconcealed)
- **Observation:** While `B5_DetLexStruct` achieved the highest raw DCG@10 (`7.0778`), fewest pairwise losses (`20W/17T/3L`), and lower total irrelevant semantic distractors (`28` vs `B0_FixedPool` `29`), it increased `role_reversal` intrusions in top-10 from `5` to **`6`** (`+1` family-level regression).
- **Consequence:** Logged explicitly without concealment; deterministic lexical proximity/IDF features cannot reliably separate reversed predicate roles.

## ND-S02B-06 · Persistent `11`-Query / `22`-Inversion Semantic Wall Despite Full Candidate Visibility
- **Observation:** Even under the best deterministic ranker (`B3_RRF_3Way`, `78.36%`), `14.41 pp` of fixed-pool ranking headroom remains unrecovered, with `22` direct visible semantic inversions across `11` queries (`8` `predicate_direction`, `5` `temporal_or_operational_scope`, `4` `missing_decision_surface_information`, `3` `negation_scope`, `2` `modality`), including Rank-#1 semantic distractor takeovers on `Q16` (`DOC-114` `role_reversal`, `46.41 pp` gap), `Q05` (`DOC-088` `modality_difference`, `35.31 pp` gap), and `Q27` (`DOC-133`/`DOC-035` `scope_difference`, `50.00 pp` gap).
- **Consequence:** Establishes the exact empirical trigger and clean non-neural baseline (`78.36%`) for a separately authorized `NEON-S02-D` relational semantic discrimination study.
