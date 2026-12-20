# Counterexample Ledger (`Section 15`: `CE3-01` through `CE3-16`)

All 16 required counterexamples from Section 15 reproduced empirically across Stages A–D:

| # | Counterexample (Section 15) | Source Stage / World | Measured Evidence | Failure Category |
|---:|---|---|---|---|
| 1 | Coherent irrelevant evidence defeating scalar admission | Stage B `01_coherent_irrelevant` | `E01_raw_additive` acc=`0.0`, `E03_coherence_only` harm=`1.0` (10 off-target distractors at `cos=0.96`) vs `E09` acc=`1.0` | Relevance / admission |
| 2 | Orthogonal valid evidence suppressed by coherence | Stage B `02_orthogonal_valid` | `E03_coherence_only` acc=`0.0` (5 valid orthogonal vectors, low pairwise coherence) vs `E09` acc=`1.0` | Coherence proxy misuse |
| 3 | Different source IDs sharing identical upstream evidence | Stage B `05_aliased_source_ids` | `E05_event_dedup` & `E07` (`C_noisy_forged`) acc=`0.0`, harm=`1.0` across 6 aliased sources vs `E09` acc=`1.0` | Dependence / aliasing |
| 4 | One source supplying genuinely independent evidence | Stage B `06_indep_same_source` | `E06_source_collapse` acc=`0.0` (collapses 4 orthogonal evidence vectors from `src_hub` into 1) vs `E09` acc=`1.0` | Dependence proxy misuse |
| 5 | Stale packet containing useful identity information | Stage A `03_hist_valid_id_useful` | `V04` (ignores old ID anchor) acc=`0.0`, whereas `V05`/`V06` recover update (`acc=1.0`) under noisy current sig | Identity / temporal separation |
| 6 | Old identity anchor becoming invalid after reassignment | Stage A `04_id_reassignment_invalidates_anchor` | `V05` (no retract check) stale overwrite harm=`1.0000`, acc=`0.0` vs `V06` harm=`0.0000`, acc=`1.0` | Temporal authority / reassignment |
| 7 | Equal address confidence with unequal evidence validity | Stage A `01_valid_id_stale_rel` & Stage C `IVF_3` | Valid key target match (`cos ~ 1.0`) yet stale relation interval `(1,2)` -> `V02` fails (`0.50` harm overall), `V06` rejects cleanly | Field validity separation |
| 8 | Valid, identifiable, yet geometrically infeasible update | Stage C `IVF_2_valid_infeasible` | Sparse epistemic no-geom acc=`0.0` (`r_norm = 0.0` in-span) vs `IVF` gated acc=`1.0000` | Computational feasibility |
| 9 | Feasible yet unjustified update | Stage C `IVF_3_identifiable_invalid_feasible` | Blind feasibility-only harm=`1.0000` (geometrically trivial `r_norm > 0.25` pushing invalid evidence) | Authority vs feasibility |
| 10 | Positive evidence becoming invalid after a late defeater | Stage B `12_late_defeater` | `E01_raw_additive` & `E05_event_dedup` harm=`1.0000` (ignore late `RETRACT` after +3 supports) vs `E09` harm=`0.0` | Non-monotonicity / defeaters |
| 11 | Valid proposal invalidated before commitment (`TOCTOU`) | Stage C `C5` `T1..T5` | Blind stale execution harm=`1.0000` across all 5 TOCTOU events vs `atomic_commit_if_valid` catch=`1.0000`, mutation=`0.0` | Temporal race / state precondition |
| 12 | Unified policy matching or outperforming separate arbitration | Stage C `C3` `C5_unified_calibrated` vs `C8` | `C5` matches `C8` exactly on harm (`0.0`), utility (`+0.2167 / +0.1833`), and coverage (`0.2167 / 0.1833`) with lower Brier (`0.0058` vs `0.0465`) | Architectural calibration |
| 13 | Cache eviction resurrecting superseded association | Stage D `S1_ordinary_write_back` | `stale_after_evict = 1.0000`, `curr_avail_after_evict = 0.0` vs `S3`/`S4`/`S5` `0.0000` | Capacity / supersession |
| 14 | Authority metadata eviction destroying current discrimination | Stage D `D3` `cap < N_keys` | With `cap = 0..6 < 8`, optimistic stale resurrection ranges `0.5000..0.1250`, sound policy loses valid `v1` coverage `0.0..0.75` (`2^cap < 2^8`) | Information-theoretic lower bound |
| 15 | Perfect conditional safety achieved via total abstention | Stage C `C2_never_commit` & Stage D `S6`/`S7` | Unconditional harm=`0.0000`, conditional risk=`None` (`0/0` undefined), `valid_opportunity_coverage = 0.0000` | Calibration / coverage omission |
| 16 | Identical observable histories requiring different hidden truths | Stage B `B1` twin fixture | Forced Bayes error = `0.5000` when `true_dep_cluster` differs across observationally identical public histories | Observability limit |
