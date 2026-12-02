# QUALIFICATION-READINESS-REPORT · `OWNER:GO | CLAUDIA-GF`

**Date:** `2026-12-01`  
**Posture:** Strictly Non-Promoted Exploratory & Development Readiness Assessment  
**Hard Flags:** `CANONICAL_PROMOTION_AUTHORIZED = false` | `PROTECTED_EVALUATION_CONTACT_AUTHORIZED = false` | `OPERATIONAL_AUTHORITY_AUTHORIZED = false` | `FPI_EXECUTION_AUTHORIZED = false` | Zero Composite Scalarization.

---

## 1. Dual Disposition Summary (No Single Composite Score)

| Architecture (`gf` / `BANK`) | Qualification Status (`gf_curriculum` + `BANK-v4/v5` DEV Gate) | Exploration Status (Mechanistic Role) | Pareto Role / Notes |
|---|---|---|---|
| **`e1_tp_to_rgcn`** | `DEV_QUALIFIED_PRIMARY_CANDIDATE` *(pending protected eval authorization)* | `ADVANCE_PRIMARY_PARETO_WINNER` | Highest `gf` `DEV_IN root_all` (`0.9922`), `1.0000` `DEPTH`/`SIZE`, `1.0000` `BANK-v4/v5` grounding, `16.18x` CUDA encode-once reuse |
| **`e4_coupled_recurrent`** | `DEV_QUALIFIED_CO_CANDIDATE` | `ADVANCE_PARETO_MAX_V5_POLICY` | `1.0000` `DEPTH`/`SIZE`, highest `BANK-v5` `act_in_opt` (`0.9451`) & `v5_ask_set` (`0.8658`), `2.30 MiB` state |
| **`rgcn_v3`** | `DEV_QUALIFIED_STANDALONE_RGCN` | `ADVANCE_STANDALONE_RGCN_CHAMPION` | `955K`/`722K` params, `1.0000` `DEPTH`/`SIZE`, `0.9721` V4 `mode_acc`, `0.9592` V4 `next_state` |
| **`tp_v3`** | `DEV_QUALIFIED_STANDALONE_TP` | `ADVANCE_PARETO_CONSTANT_STATE` | Constant `928.1 KiB` runtime state across `N=8..64`, `1.0000` `DEPTH`/`SIZE`, zero `R=6..8` drift |
| `e2_rgcn_to_tp` / `e3_parallel_fusion` | `DEV_STRONG_ALT` | `KEEP_ABLATION_REF` | Show why TP->RGCN ordering beats RGCN->TP bottleneck & late-step parallel drift |
| `tp_v2` | `DEV_NEAR_COMPLETE_DRIFT_D6` | `SUPERSEDED_BY_TPV3` | Replaced by `tp_v3` (`d=6` & `R=6..8` fixed); used in `BANK` baseline grid |
| `rgcn_v1` / `rgcn_v2` | `FAILED_EXTRAP_GATES` | `MECHANISTIC_FAILURE_LOCALIZED` | Fixed depth `L=3` (`rgcn_v1`) and leaky sigmoid `N=24..48` collapse (`rgcn_v2`, fixed in `rgcn_v3`) |
| `tp_v0` / `tp_v0_wide` / `tp_v1` | `QUALIFICATION_INSUFFICIENT` | `NEGATIVE_CONTROLS_RETIRED` | Falsified raw width (`tp_v0_wide`) and isolated 1-hop vs multi-hop step (`tp_v1`) |
| `rgcn_v0` / `recurrent_graph_v0` / `recurrent_cond_v0` | `QUALIFICATION_INSUFFICIENT` | `RETIRED_COST_AND_STABILITY` | `recurrent_cond_v0` `15.17x` CPU candidate explosion + `1.0x` reuse |
| `typed_mlp` / `ruler_baseline` | `QUALIFICATION_INSUFFICIENT` | `BASELINE_PRESERVED` | Establish lower-bound and soft cross-attention routing ceilings |

---

## 2. Direct Answers to Expedition Questions (`Q1–Q12`)

1. **Q1 · Can sustained iterative development eliminate historical `TP` weaknesses without sacrificing its strengths?**  
   **Yes.** `tp_v1` cured `B1`/`B2` undeclared-slot role swaps (`0.028 -> 1.0000`), `tp_v2` added `B3`/`B4`/`DEV_EXTRAP_SIZE` (`1.0000`), and hillclimb `tp_v3` eliminated gate leak (`0.08 -> 0`) and cycle shrinkage, reaching `1.0000` `DEV_EXTRAP_DEPTH` (`d=5..6`), `1.0000` `DEV_EXTRAP_SIZE`, and zero `R=6..8` drift (`0.9756 DEV_IN root_exact_all`).
2. **Q2 · Can sustained development eliminate `R-GCN`'s declared-completeness shortcut and OOD instability while turning recurrence from inert (`BANK-v3`) to essential?**  
   **Yes.** Across `B1–B4`, recurrence is strictly necessary (`R=1` gives `0.8785` on `rgcn_v3`; `R=4..8` locks `1.0000`). Replacing `rgcn_v2`'s leaky sigmoid reductions with sparse `ReLU`-clamped normalization and max-pool in `rgcn_v3` cured the `N=24..48` collapse (`0.5430 -> 1.0000 DEV_EXTRAP_SIZE`) while preserving `1.0000 DEV_EXTRAP_DEPTH` and `0.9873 DEV_IN root_exact_all`.
3. **Q3 · Does parameter scaling alone close the gap?**  
   **No.** `tp_v0_wide` (`1,086,055` params, parameter-matched to `tp_v2`) reproduced `tp_v0` (`434,039` params) identically (`0.2998` `DEV_IN root_exact_all`, `0.0391` `DEV_EXTRAP_DEPTH`, `0.3633` `DEV_EXTRAP_SIZE`). Architectural separation and transitive composition—not width—explain the gain.
4. **Q4 · Does combining `TP` and `R-GCN` outperform standalone models, and which coupling architecture works best?**  
   **Yes, and ordering matters.** `E1_TPToRGCN` (TP role-binding front-end -> bounded R-GCN propagation) achieves the highest curriculum `DEV_IN root_exact_all` (`0.9922`, beating `rgcn_v3` `0.9873` and `tp_v3` `0.9756`) plus `1.0000` DEPTH/SIZE, `1.0000` `BANK-v4` & `BANK-v5` exact grounding, and `16.18x` CUDA encode-once reuse. `E4_CoupledRecurrent` leads `BANK-v5` integrated decision/set policy (`0.9451 act_in_opt`, `0.8164 act_set_exact`, `0.8658 v5_ask_set_exact`). Pushing R-GCN through a fixed TP matrix (`E2_RGCNToTP`) trails (`0.9697 DEV_IN`, `0.9883 DEPTH`).
5. **Q5 · What depth behavior emerges across `R=1..8`?**  
   Early unguarded recurrent architectures (`recurrent_graph_v0`, `recurrent_cond_v0`, `tp_v2`, `e3_parallel_fusion`) peak around `R=5..6` then degrade at `R=7..8`. Bounded architectures **`tp_v3` (`R=6..8 = 1.0`)**, **`rgcn_v3` (`R=4..8 = 1.0`)**, **`e1_tp_to_rgcn` (`R=4..8 = 1.0`)**, and **`e4_coupled_recurrent` (`R=6..8 = 1.0`)** lock exact fixed points with zero late-step drift.
6. **Q6 · How do the architectures transfer to `BANK-v4` (`D1/D2`, 7 domains)?**  
   Hybrids `e1` and `e4` reach `1.0000` exact root grounding (`rgcn_v3` `0.9989`), `0.9889–0.9928 act_vs_ask`, and `0.9676–0.9719 act_argmax_in_opt`, far ahead of standalone `tp_v2` (`0.8119` grounding, `0.7933 act_in_opt`) and `typed_mlp` (`0.8114 / 0.7764`). However, **`sokoban` caps all models at `0.5319–0.5957`** due to multi-step spatial lookahead.
7. **Q7 · How do the architectures perform on `BANK-v5` (`D3`, 10 domains, bounded inquiry) including `partial_zero_unresolved`?**  
   `e4_coupled_recurrent` (`0.9359 mode_acc`, `0.9451 act_in_opt`, `0.8164 act_set_exact`, `0.8658 v5_ask_set_exact`) and `e1_tp_to_rgcn` (`1.0000` grounding, `0.9490 next_state`) dominate all baselines and standalone models. On the `512` `partial_zero_unresolved` roots (zero `UNRESOLVED` grounding yet `222` `ASK`), `e1`/`e4`/`rgcn_v3` hit `0.8305 act_vs_ask` (`+27–28pp` over `typed_mlp`/`ruler_baseline` near-chance `0.547–0.559`).
8. **Q8 · What does `DIAGNOSTIC_GOLD_SUBSTITUTION` prove about remaining bottlenecks?**  
   Even when gold grounding/consequence tokens are supplied under explicit diagnostic mode, `BANK-v4` Sokoban remains `0.5000–0.5957` and `BANK-v5` `partial_zero_unresolved` holds at `0.8305` (`tp_v2`/`typed_mlp` `0.6949`). Upstream grounding is solved (`1.0000` in `e1`); the remaining ceiling sits in downstream multi-step planning and branching belief-closure computation.
9. **Q9 · How do encode-once reuse, candidate scaling, and state footprint trade off (`K=1..83`, `N=8..64`)?**  
   `tp_v3` keeps constant `928.1 KiB` runtime state across `N=8..64`; `rgcn_v3` & `e1_tp_to_rgcn` grow quadratically in graph edges (`60 -> 1,595 KiB` at `N=48`) yet stay compact (`31.7–33.7 MB` VRAM at `N=64`) and deliver **`9.90x–16.18x` CUDA (`10.91x–12.23x` CPU) sequential encode-once speedup at `K=83`**, dominating `recurrent_cond_v0` (`15.17x` CPU candidate explosion, `1.00x` reuse).
10. **Q10 · Are all public-input firewall and invariance requirements satisfied?**  
    **Yes.** All winning architectures pass `id_redraw_flip_rate = 0.0`, slot/candidate/token permutation equivariance (`<= 5.4e-6`), padding invariance, zero target leakage (`0.0` diff across adversarial target scramble checks on curriculum and all 17 BANK lanes), and `0` forbidden split / pretrained backbone contact.
11. **Q11 · Which candidate(s) should advance to future qualification consideration (when separately authorized)?**  
    - **Primary Generalist Candidate:** `e1_tp_to_rgcn` (best curriculum exactness, exact `BANK-v4/v5` grounding, fastest strong hybrid, `16.18x` CUDA encode-once reuse).
    - **Specialist Pareto Co-Candidates:** `e4_coupled_recurrent` (max `BANK-v5` policy exactness), `rgcn_v3` (smallest strong standalone relational backbone), and `tp_v3` (constant-memory standalone algebra backbone).
12. **Q12 · What remains unresolved before protected transfer/confirmatory evaluation and `FPI-00`?**  
    (a) Explicit lookahead/search coupling over `E1`/`E4` encoded world state for spatial irreversibility (`Sokoban` `0.59` V4 / `0.78` V5) and graph `ACT`-vs-`ASK` belief splitting (`~0.80` V5 `graph`); (b) upgrading `BankUnifiedModel`'s TP sub-block from `TPv2` internals to `TPv3` crisp role-pair gates for direct `BANK` comparison; and (c) testing bounded fast-weight / normalization discipline from `RGCNv3` & `TPv3` inside `FPI-00` (`fpi-00-frozen-plastic-interface-v01`). **No protected transfer or confirmatory slice was contacted.**
