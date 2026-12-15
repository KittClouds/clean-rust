# DISCOVERY-LEDGER · `CLAUDIA-GF-A01`

Verified discoveries across Expeditions 00 through 05 (distinct from interpretations, strictly non-scalarized).

---


## Expedition 00 · Instrument & Structural Discoveries

- **`DISC-00-01` (`E1_TPToRGCN` `tp_core.forward()` bypass, `NC_A03`):** `E1_TPToRGCN` invokes `self.tp_core.prepare_world` and `self.tp_core.compose_rounds` directly instead of calling `tp_core.forward()`. Forward hooks attached naively to `m_e1.tp_core` do not trigger; mechanistic instrumentation must hook `reach_edge_net`, `cont_edge_net`, `gate_edge_net`, `upstream_net`, or call seam methods explicitly (`hooked_vs_unhooked_max_diff: 0.0`).
- **`DISC-00-02` (Exact CPU Reproduction Across All 14 Gate-00 Models):** Under `CUDA_VISIBLE_DEVICES="-1"` and 2 threads with `weights_only=True`, all 8 `gf_curriculum` checkpoints and all 6 `BANK-v4`/`v5` checkpoints reproduced prior CUDA metrics to `0.0` delta.
- **`DISC-00-03` (Curriculum vs `BANK` Architecture Divergence):** `BankUnifiedModel("tp_v2")` / `("e1_tp_to_rgcn")` uses shared lighter entity-action internals (`d=96, d_e=32, _tp_compose`) without `TPv3`'s `2x` logit edge parameterization or `M1_up` rules, making `gf_curriculum` `E1`/`TPv3` structurally distinct from `BANK` `E1`.


## Expedition 01 · Developmental Archaeology Discoveries

- **`DISC-01-01` (Width Without Architectural Mechanism Does Not Unlock Depth or Completeness, `tp_v0` -> `tp_v0_wide`):** Increasing capacity 2.5x (`434,039 -> 1,086,055` params) left `DEV_IN root_exact_all` identical (`0.2998 == 0.2998`), `DEPTH root_exact_all` identical (`0.0391 == 0.0391`), and `d6_tgt` identical (`0.3359 == 0.3359`).
- **`DISC-01-02` (Ordered Developmental Milestones Across Lineages):**
  - `typed_mlp` fails `B2` role binding (`in_dom=0.3828`), `perm_acc` (`0.8000`), and `B4` (`pair_exact=0.0000`, `xb_int=0.4531`).
  - `ruler_baseline` solves `B2` (`in_dom=0.9961`, `rep_ent=0.9922`) and improves `B1`, yet stalls at clause conjunction (`cand_exact=0.7121`, `root_exact_all=0.1729`) and `B4` (`pair_exact=0.2109`).
  - `tp_v1` achieves exact `B2` (`1.0000` across swaps) and unary `COMPLETE_ABSENT` (`1.0000`), yet plateaus at multi-hop `d>=2` (`0.5312..0.5547`) and `B4 fq_ch` (`0.6957`).
  - `tp_v2` unlocks `B4` (`1.0000`), `SIZE` (`1.0000`), and `d1..d5` (`1.0000`); `tp_v3` completes `DEPTH` (`1.0000`) and `R=6->8` horizon stability (`1.0000 -> 1.0000`).
  - `rgcn_v2` solves `DEPTH` (`1.0000`) and `DEV_IN` (`0.9932` root), while `rgcn_v3` repairs `DEV_EXTRAP_SIZE` collapse (`0.5430 -> 1.0000` root) via degree-invariant sparse normalization.
- **`DISC-01-03` (Horizon Sensitivity Under `R=6 -> R=8` Extrapolation):** `tp_v3`, `rgcn_v2`, `rgcn_v3`, `e1_tp_to_rgcn`, and `e4_coupled_recurrent` maintain `1.0000 -> 1.0000` on `DEV_EXTRAP_DEPTH` (`fq_acc` and `d6_tgt`), whereas `tp_v2` (`0.9609 -> 0.8906` `d6_tgt`) and `e3_parallel_fusion` (`0.9688 -> 0.8828` `d6_tgt`) degrade when unrolled from `R=6` to `R=8`.


## Expedition 02 · Functional Complementarity & Localization Discoveries

- **`DISC-02-01` (Domain-Conditioned Non-Dominated Complementarity Across `BANK-v4` & `BANK-v5`):**
  - On `BANK-v4` `mode_acc` (`n=3,584`, `896` families), `rgcn_v3` (`0.9721`) vs `e1_tp_to_rgcn` (`0.9113`) exhibits near-orthogonal errors (`306` unique `rgcn_v3`, `88` unique `e1`, `12` both fail, `JaccardErr=0.0296`, `Yule Q=0.1723`).
  - On `BANK-v4 policy_tools`, `ruler_baseline` (`1.0000`) and `tp_v2` (`0.9946`) outperform `rgcn_v3` (`0.9457`) and `e4` (`0.9457`), reversing their `api_binding`/`planning`/`household` advantage.
  - On `BANK-v5 resource_scheduling` (`n=819`), `e4_coupled_recurrent` reaches `0.9634` `act_in_opt` vs `0.9133` (`e1`) and `0.9060` (`rgcn_v3`), whereas on `api_binding` (`n=644`), `ruler_baseline`/`tp_v2` reach `1.0000` vs `0.9596` (`e1`) and `0.9674` (`rgcn_v3`).
- **`DISC-02-02` (`BANK-v5 PZU` Exact Reconciliation, `n=512`):** `PZU` splits as `284` true `ACT`, `188` true `ASK`, and `40` true `ABSTAIN`. On `PZU`, `rgcn_v3`, `e1`, and `e4` all achieve `1.0000` `cand_leg_ok`, `0.9718` True-ACT `mode`, `1.0000` True-ACT `in_opt`, and `1.0000` True-ASK `in_opt`, yet `0.6170` True-ASK `mode` and `0.6000` True-ABSTAIN `mode`, over-predicting `ACT` (`364` predicted vs `284` true, `Pred-ACT prec=0.7582`).
- **`DISC-02-03` (`BANK-v4 Sokoban` Waterfall Bottleneck):** On `Sokoban` (`n=512`), `rgcn_v3`/`e1`/`e4` achieve `1.0000` grounding, `1.0000` 1-step `legal`, and `0.9883..1.0000` 1-step `goal_delta`, yet collapse on `full next_state` (`0.0391..0.1445`), `pairwise` (`0.3789..0.6406`), and multi-step `act_in_opt` (`0.5851..0.5957`, even conditioned on `goal_delta_ok`: `0.5714..0.5957`), while placing an optimal action inside `Rank<=2` (`0.8191..0.8830`) and `Rank<=3` (`0.9787`).


## Expedition 03 · Accessibility, Causal Seams, & Functional Geometry Discoveries

- **`DISC-03-01` (Hierarchical Localization Across Seams, `SEMANTIC-ACCESSIBILITY-ATLAS.md`):**
  - On `B3_DEPTH` (where `raw_q` linear probe scores `0.4805` ~ majority `0.4395`), `e1_tp_pair` (pre-R-GCN TP output) already encodes depth at `0.8555` linear (`0.8887` MLP), rising through `e1_rgcn_hR` to `0.9512` linear (`0.9805` MLP), and `rgcn3_hR` reaches `0.9902` linear (`0.9922` MLP).
  - Conversely, `e1_tp_pair` has lower linear separability for `status_all` (`0.5846`) and `b1_completeness` (`0.6450`) than `e1_rgcn_h0` (`0.8575`, `0.9402`) and `e1_q_readout` (`0.9994` on `status_all`), separating raw graph completeness encoding from TP transitive propagation.
- **`DISC-03-02` (Accessibility `!=` Causal Control in `E4_CoupledRecurrent`, `CAUSAL-COMPUTATIONAL-SEAM-ATLAS.md`):** Although `E4`'s TP readout stream `e4_q_tp` achieves `0.9229` linear / `0.9783` MLP `status_all` probe accuracy, swapping `q_tp` alone under controlled `B4_REVISION` counterfactual intervention yields **`0.0000` target flip to `y1`**, whereas swapping `q_rg` alone achieves **`1.0000` target flip to `y1` and `1.0000` protected query/candidate accuracy (`0.00000` drift)**.
- **`DISC-03-03` (`E1` Graded vs Complete Causal Control Across Depth of Seam):** Transplanting `E1_tp_seam` (`tp_node`/`tp_edge` before `R=6` R-GCN rounds) flips `0.5435` of target queries to `y1` (`1.0000` protected Q/cand acc, `norm_matched_random=0.0000`), because `E1`'s `EpistemicRGCNLayerV3` still receives direct graph inputs `g["nf"]`/`g["e_ep"]`; transplanting converged `E1_hR_seam` raises counterfactual flip to **`1.0000`** with **`1.0000` protected accuracy**.
- **`DISC-03-04` (Near-Orthogonal Protected Nullspace Geometry in `E1` `(h, E)`, §9.4):** Across `48` `B4` roots, `r_j = (I - J_P^+ J_P) g_j` retains `0.9406` mean (`0.9160` min) of target steering norm; under finite-step nonlinear evaluation (`alpha=10`), `nullspace_rj` achieves `1.0000` target flip and `1.0000` protected acc while halving mean max protected logit drift (`0.77798` vs `1.65672` unconstrained `g_j`).


## Expedition 04 · Recurrent Trajectory & Operational Integrity Discoveries

- **`DISC-04-01` (Contrasting Early-vs-Late Settling Regimes Across `R=1..12`, `COMPUTATIONAL-TRAJECTORY-ATLAS.md`):**
  - Graph/R-GCN lineages converge early on `DEV_EXTRAP_DEPTH` (`Mean 1stCorr = 1.38` for `rgcn_v2`, `1.42` for `rgcn_v3`, `1.70` for `e1`), reaching `1.0000` by `R=4`.
  - Pure TP architectures require algebraic multi-hop composition rounds (`Mean 1stCorr = 4.65` for `tp_v2`, `4.68` for `tp_v3`), climbing from `0.0664` (`R=1`) and `0.2891` (`R=4`) to `1.0000` at `R=6` (`tp_v3`). `tp_v3` then contracts to a tight fixed point (`DEV_IN RelΔ = 0.3085 -> 0.0413 -> 0.0062` at `R=2/6/12`).
- **`DISC-04-02` (Event-Local `R=2` Shadow Persistence in `E1` vs Washout in Coupled `E4`):** Transplanting counterfactual `(h, E)` at `R=2` hits `1.0000` local target flip in both `E1` and `E4`. Unrolling `R=3..6` retains **`1.0000` counterfactual flip in `E1`**, whereas **`E4` washes out `31.16%` of the intervention (`1.0000 -> 0.6884`)** for both `(h,E)` and `(h,E)+(T,M1_up)` swaps because `E4`'s coupled loop re-anchors each step on unmodified base `w["E_reach_base"]`.
- **`DISC-04-03` (Exact Invariance Under Query Repetition, Candidate Permutation, Token Duplicate Insertion, & Branch Isolation):** Across `e1`, `e4`, `rgcn_v3`, and `tp_v3`, repeated queries, candidate permutations, duplicate `FACT` insertions, and independent branch runs keep max logit drift `<= 4e-6` (`0.00000000` branch isolation).


## Expedition 05 · Surgical Isolation & Native Extraction Discoveries

- **`DISC-05-01` (`E1_TPToRGCN` Exact Native Decomposition Into `ORG-01 -> ORG-02 -> ORG-03`, [ORGAN-ABI.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/ORGAN-ABI.md)):** `E1` partitions cleanly into three disjoint stateless callables (`4,901 + 407,489 + 666,957 = 1,079,347` params; `overlap = 0`, `missing = 0`) reproducing full unsplit `E1` across `DEV_IN` (`1024`), `DEV_EXTRAP_DEPTH` (`256`), and `DEV_EXTRAP_SIZE` (`256`) at **`0.000000` max logit diff** and **`pred_sha256` exact match**.
- **`DISC-05-02` (Tiny `0.45%` Organ Controls `63.4 pp` of `DEV_IN` Root Exactness, [NATIVE-EXTRACTION-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/NATIVE-EXTRACTION-RECEIPTS.json)):** Zero-ablating `ORG-01` (`4,901` params, `0.45%` of total) crashes `DEV_IN root_exact_all` from `0.9922 -> 0.3584` (`DEPTH` `1.0000 -> 0.7070`, `SIZE` `1.0000 -> 0.6406`), whereas random-init `ORG-01` preserves `0.9580` `DEV_IN` / `0.9688` `DEPTH` / `0.9648` `SIZE`, showing that the bilinear tensor-product role-filler frame supplies structural reachability geometry even near initialization while the `4,901` learned parameters close the remaining accuracy gap.
- **`DISC-05-03` (Honest Negative Boundary on Tightly Coupled Recurrence, `ORG-05` `E4`):** `E4`'s bidirectional coupled core fails clean surgical separation (`q_tp` `0.9783` MLP accuracy vs `0.0000` causal control; `R=2` patch `1.0000 -> 0.6884` washout by `R=6`).
