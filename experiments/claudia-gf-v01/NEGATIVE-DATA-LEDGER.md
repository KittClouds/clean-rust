# NEGATIVE-DATA-LEDGER · CLAUDIA-GF

Records verified negative findings, structural failure modes, shortcuts, and falsified hypotheses recovered from historical `Claudia` (`world-state-architectures-20261003-v01`) and Stage 1 verification, plus any greenfield negatives in Stage 2+.

---

## ND-HIST-01 · Competitive Slot Attention / FiLM / Hard Action Experts Fail Variable Binding
- **Source:** `Claudia/world-state-architectures-20261003-v01/REPORT.md` (§3.1, §3.4), `RESULTS-TABLES.md` (T1, T3, T10)
- **Observed Metric Failure:** `slots8/16/32` (`cand_exact = 0.6920 / 0.6965 / 0.6866`, `root_exact_all = 0.074`), `film` (`cand_exact = 0.6921`, `root_exact_all = 0.088`), `experts` (`cand_exact = 0.8183`, `root_exact_all = 0.262`); ~0.50 accuracy on AT-type clauses (chance on SATISFIED/VIOLATED), 5–9% id-draw flip rate.
- **Root Mechanism:** Mixing typed tokens into fixed competitive slots or conditioning/splitting parameters before explicit pointer alignment destroys orthogonal identity preservation required by per-batch random orthonormal IDs (`D_ID = 64`). Slot count `K = 8 -> 16 -> 32` yields zero improvement, proving the bottleneck is binding rather than slot capacity.

## ND-HIST-02 · Graph / Recurrent Family Learns Fact-Presence Shortcut Instead of Declared-Completeness Algebra
- **Source:** `Claudia/LEDGER.md` (#8), `REPORT.md` (§1.4, §3.2), `RESULTS-TABLES.md` (T4)
- **Observed Metric Failure:** On synthetic `deletion-A` (delete supporting fact, keep `complete_slot`, gold = `VIOLATED`), `graph` recovers `0.070`, `recurrent` `0.028`, `recurrent-cond` `0.056` (vs `tp` `0.888`). On `TRAIN-val` AT deletions, `graph` predicted `UNKNOWN` on `886/888` cases.
- **Root Mechanism:** In `BANK-v3-expanded` training distribution, a declared location slot almost always co-occurs with an `AT` fact (bank distributional gap), allowing R-GCN node/edge presence to predict `UNKNOWN` on missing edges without checking the slot-declaration flag in `nf[:, 4..6]` / `rel[:, :, 5..6]`.

## ND-HIST-03 · Tensor-Product (`tp`) Fails Undeclared-Slot Role-Swaps and Partially Drops Deletion-B
- **Source:** `Claudia/REPORT.md` (§3.2, §4), `RESULTS-TABLES.md` (T4)
- **Observed Metric Failure:** `tp` reaches `0.862` on in-domain role swaps and `0.888` on `deletion-A`, but drops to `0.028` on `undeclared-slot` role swaps (gold `UNKNOWN`) and `0.758` on `deletion-B` (fact + slot dropped, especially `CONNECTED` `0.49` and `AT` `0.75`).
- **Root Mechanism:** `tp` treats missing slot declarations asymmetrically / weakly compared to fact presence when an entity is swapped into a role whose slot was never declared.

## ND-HIST-04 · Recurrent Graph Loop Is Inert on `BANK-v3-expanded` (1-Hop Saturation)
- **Source:** `Claudia/REPORT.md` (§1.5, §3.3), `RESULTS-TABLES.md` (T7)
- **Observed Metric Failure:** Both `recurrent` and `recurrent-cond` are flat across `R = 1..8` (`cand_exact = 1.0000` at `R = 1` through `R = 7`, `0.9998` at `R = 8` for `recurrent-cond`; `gate-clause acc = 1.000` at `R = 1`).
- **Root Mechanism:** `BANK-v3-expanded` clauses require at most 1 propagation hop (even gated edges are directly read from reified gate nodes). Multi-hop sequential propagation (`BANK-v4`/`BANK-v5` planning/Sokoban/graph distances & inquiry trees) is absent from `BANK-v3-expanded`.

## ND-HIST-05 · Graph / Recurrent Lose `TAKE:AT:1` Under Cardinality Extrapolation (`0-7 -> 8-9`)
- **Source:** `Claudia/REPORT.md` (§1.6, §3.4), `RESULTS-TABLES.md` (T5)
- **Observed Metric Failure:** Trained on stages `0-7` (`<= 13` entities, `<= 15` candidates) and tested on stages `8-9` (`<= 40` entities, `<= 83` candidates), `graph` and `recurrent` drop from `1.0000` to `0.9841` cand-exact (`0.750` root-exact-all), whereas `tp` and `recurrent-cond` score `1.0000`.
- **Root Mechanism:** Errors localize to `TAKE:positive:AT:1`, whose target atom (`AT(source, at)` vs `AT(obj, source)`) is conditional on container openness structure.

## ND-HIST-06 · `ruler` Attention Family Structural Ceiling & Joint-Energy Null Lift
- **Source:** `Claudia/REPORT.md` (§3.1, §3.4), `RESULTS-TABLES.md` (T1, T2, T6, T10)
- **Observed Metric Failure:** `ruler` stalls at `0.9581` cand-exact (`0.9013–0.9581` across seeds 0–2), `0.590` root-exact-all, `0.720` UNK F1, `0.950` policy permission accuracy (majority class). `ruler-deep` (`0.95M`) reaches `0.9650`, `ruler-30k` reaches `0.9728`, `energy` exact joint MAP adds only `+0.0041` (`0.9622`).
- **Root Mechanism:** Grounding & multi-role disambiguation errors (`OPEN/CLOSE/TRANSFER:positive:AT:1` at `0.824–0.860`), not inter-clause inconsistency. Note that `proof-ruler` (`0.9948`) shows `94.7%` (`4,003 / 4,225`) of `ruler`'s wrong clauses could be solved by composing `ruler`'s own `0.9992`-accurate `fact_queries`, confirming the gap is role-to-atom routing rather than atomic lookup.

## ND-HIST-07 · `recurrent-cond` GPU Duplicate-Index Nondeterminism & Cost Wall
- **Source:** `Claudia/REPORT.md` (§3.3), `Claudia/world-state-architectures-20261003-v01/source/archs2.py` (`L186`), `RESULTS-TABLES.md` (T8a, T8b)
- **Observed Issue:** `recurrent-cond` exhibits `0.96` max logit diff (set vs single-candidate evaluation) on GPU vs `6.7e-6` on CPU, and costs `188.7 ms` vs `14.0 ms` on CPU at 83 candidates (`2.2x` reuse speedup vs `16.5x` for `recurrent`).
- **Root Mechanism:** `mk[bi[valid], ent[valid]] = self.mark(role[valid])` in `archs2.py` writes duplicate entity indices asynchronously on CUDA when two roles bind to the same entity, plus per-candidate graph iteration destroys encode-once reuse.

---

## ND-GF-01 · Width Alone Cannot Solve Epistemic or Multi-Hop Binding (`tp_v0_wide`)
- **Source:** `tp_lineage_summary.json`, `tp_v0_wide_results.json`
- **Observed Metric Failure:** `tp_v0_wide` (`1,086,055` params, parameter-matched to `tp_v2`) matches `tp_v0` (`434,039` params) identically on `gf_curriculum_v01` (`DEV_IN root_exact_all = 0.2998`, `DEV_EXTRAP_DEPTH = 0.0391`, `DEV_EXTRAP_SIZE = 0.3633`, `B1 COMPLETE_ABSENT = 0.5371`, `B2 undeclared_slot fq = 0.4102`, `B3 d=2..4 = 0.406/0.344/0.344`).
- **Root Mechanism:** Without explicit positive-vs-negated-vs-slot-absent separation (`tp_v1`) and gated multi-hop transitive tensor composition (`tp_v2`/`tp_v3`), extra channel capacity simply over-parameterizes a single-hop flat bilinear readout.

## ND-GF-02 · Epistemic Separation Without Multi-Hop Composition Stalls at `d >= 2` (`tp_v1`)
- **Source:** `tp_v1_results.json`
- **Observed Metric Failure:** `tp_v1` hits `1.0000` across all 5 `B2` swap types and `1.0000` at `B3 d=1`, yet stalls at `B3 d=2..4 = 0.53–0.58` (`DEV_EXTRAP_DEPTH root_exact_all = 0.3398`, `B4 fq_flip_recovered = 0.6957`).
- **Root Mechanism:** Epistemic separation cures slot/fact confusion locally, but cannot chain `CONTAINS`/`CONNECTED` predicates beyond 1 hop without recurrent transitive composition (`M_r <- M_r @ M_step`).

## ND-GF-03 · Leaky Sigmoid Edge/Composition Gates Cause `N=24..48` Collapse (`rgcn_v2`)
- **Source:** `rgcn_lineage_summary.json` (`failure_localization`), `rgcn_v2_results.json`
- **Observed Metric Failure:** `rgcn_v2` achieved `0.9932 DEV_IN root_exact_all` and `1.0000 DEV_EXTRAP_DEPTH`, then collapsed on `DEV_EXTRAP_SIZE` (`N=24..48`: `0.5430 root_exact_all`, `0.125 B4 pair_exact`).
- **Root Mechanism:** Checkpoint weight inspection revealed unbounded sigmoid row-sums inside `EpistemicRGCNLayer` (`e_node_gate` growing `5.42 -> 11.86` and `W_ab` product reaching `7.70`), diluting true `REACHABLE` signals into `UNKNOWN` as entity cardinality grew. Replaced in `rgcn_v3` by `max`-pool + sparse `ReLU`-clamped normalization + softmax-bounded 2-hop composition (`DEV_EXTRAP_SIZE -> 1.0000`).

## ND-GF-04 · 1x-Logit Gate Leak & Low Frobenius Cycle Cap Drive `d=6` / `R=7..8` Drift (`tp_v2`)
- **Source:** `tp_v2_results.json`, `tp_lineage.py` (`TPv3` diagnostics)
- **Observed Metric Failure:** `tp_v2` leaked `~0.08` probability across `VIOLATED` gates (`00031_r0`, `00103_r0`) and shrank `T_reach` entries (`0.3023 -> 0.2828`) under `cap_total=3.07` over cycles, dropping `DEV_EXTRAP_DEPTH d=6` from `0.9609 (R=6)` to `0.8906 (R=8)`.
- **Root Mechanism:** Replaced in `tp_v3` with 2x-logit gates, `cap_step>=1.5` / `cap_total>=4.0` Frobenius headroom, multi-scale saturation, and FiLM feature gating (`d=6 -> 1.0000` locked across `R=6..8`).

## ND-GF-05 · Candidate-Conditioned Recurrence Remains Pareto-Dominated (`recurrent_cond_v0`)
- **Source:** `rgcn_lineage_summary.json`, `scaling_benchmark.json`
- **Observed Metric Failure:** Even after fixing `archs2.py:186` with additive accumulation (`0.0000` `repeated_entity` max diff), `recurrent_cond_v0` suffers `0.5605 DEV_IN root_exact_all`, steep `R=6..8` depth drift (`0.9765 -> 0.9259`), `15.17x` linear CPU latency growth from `K=1 -> K=83` (`23.58 -> 357.81 ms`), and `1.00x` sequential reuse speedup (vs `12.23x–16.18x` for `e1_tp_to_rgcn`).

## ND-GF-06 · Standalone `tp_v2` / Baselines Plateau on Multi-Entity `BANK-v4` & `BANK-v5` Policy
- **Source:** `bank_benchmarks_summary.json`, `v4_*_results.json`, `v5_*_results.json`
- **Observed Metric Failure:** On `BANK-v4`, `tp_v2` and `typed_mlp` stall at `0.8119 / 0.8114` `root_exact_grounding`, `0.7952 mode_acc`, `0.5000 policy_tools act_vs_ask_acc`, and `0.5126 / 0.4884 act_set_exact` (vs `1.0000` grounding / `0.9889–0.9928 act_vs_ask` / `0.9230 act_set_exact` for `e1`/`e4`). On `BANK-v5` `partial_zero_unresolved` (`512` DEV roots with `unresolved_count == 0` where multi-hop uncertainty demands `ASK`), `typed_mlp` (`0.5466`) and `ruler_baseline` (`0.5593`) sit near chance (`tp_v2` `0.6949` vs `0.8305` for `rgcn_v3`/`e1`/`e4`).

## ND-GF-07 · Spatial Lookahead Ceiling on `BANK-v4`/`BANK-v5` `Sokoban` Even Under `DIAGNOSTIC_GOLD_SUBSTITUTION`
- **Source:** `bank_benchmarks_diag_summary.json`, `v4_*_DIAG_results.json`, `v5_*_DIAG_results.json`
- **Observed Metric Failure:** Across all tested architectures (including `e1`, `e4`, and `rgcn_v3`), `sokoban act_argmax_in_opt` remains bounded at `0.5319–0.5957` on `BANK-v4` (`0.5000–0.5957` under `DIAGNOSTIC_GOLD_SUBSTITUTION`) and `0.7775–0.8022` on `BANK-v5`, while `graph` `act_vs_ask` plateaus around `~0.80` (`BANK-v5`).
- **Root Mechanism:** Even when upstream grounding and transition consequences are exact (`root_exact_grounding = 1.0000`) or substituted via `DIAGNOSTIC_GOLD_SUBSTITUTION`, fixed-depth reactive message passing lacks explicit multi-step search/branching rollout over spatial push irreversibility and long-horizon graph belief trees.
