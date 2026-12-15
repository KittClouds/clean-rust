# NEGATIVE-DATA-LEDGER · `CLAUDIA-GF-A01`

Verified negative outcomes, blockers, failed isolations, and null findings (kept intact).

---


## Expedition 00 · Absent Heritage Assets

- **`NEG-00-01` (Absence of Continuous Within-Run Training Snapshots, `CHECKPOINT-GENEALOGY.json`):** None of the `129` inherited checkpoints retain `optimizer_state`, raw per-root predictions, or activation traces (`optimizer_state_retained: false`, `raw_predictions_retained: false`, `activation_traces_retained: false`), and the `44` `growth_curve_checkpoint` artifacts (`n512`/`n2048`) are independent training runs (`is_continuous_temporal_snapshot: false`) rather than mid-run snapshots of one optimization run.


## Expedition 01 · Null & Regressive Architectural Outcomes

- **`NEG-01-01` (Width Scaling Null Gain, `tp_v0 -> tp_v0_wide`):** Scaling `tp_v0` from `434K` to `1.086M` params yielded `0.0000` gain on `DEV_IN root_exact_all` (`0.2998`), `DEPTH root_exact_all` (`0.0391`), and `SIZE root_exact_all` (`0.3633`), and lowered `b:C_ABS` from `0.4301` to `0.3562`.
- **`NEG-01-02` (Horizon Degradation in `tp_v2` & `e3_parallel_fusion`):** Unrolling `R=6 -> R=8` reduced `d6_tgt` by `-0.0703` (`tp_v2`: `0.9609 -> 0.8906`) and `-0.0860` (`e3_parallel_fusion`: `0.9688 -> 0.8828`), and lowered `e3_parallel_fusion` `DEPTH_fq` from `0.9964` to `0.9864`.


## Expedition 02 · Negative Localization & ABI Substitution Findings

- **`NEG-02-01` (Naive Same-Checkpoint Diagnostic ABI Substitution Collapses Untrained Ports):** Passing `gold_consequence_to_decision` or `gold_grounding_to_consequence` inputs into ordinary `integrated` checkpoints reduces `Sokoban act_in_opt` from `0.5319..0.5957` to `0.0000..0.0426` (`next_state` `0.0000..0.1367`), because `diag_ground_proj` / `diag_conseq_proj` stayed untrained (`||W|| = 5.66..5.83`) under ordinary training — and even `_DIAG` checkpoints (`integrated` with `allow_diagnostic=True`) did not train `diag_*_proj` (`||W||` unchanged to `0.01`) and dropped `e1` `ord` `act_in_opt` from `0.5851` to `0.5000`.
- **`NEG-02-02` (`BANK-v4 typed_mlp` vs `tp_v2` Mode Identity Overlap):** On `BANK-v4 mode_acc`, `typed_mlp` (`0.7952`) and `tp_v2` (`0.7952`) failed on the exact same `734` roots (`JaccardErr = 1.0000`, `unique = 0/0`).


## Expedition 04 · Recurrent Regression & Trajectory Washout Findings

- **`NEG-04-01` (Over-Unrolling Regression in `tp_v2`, `e2_rgcn_to_tp`, `e3_parallel_fusion`, and `DEV_IN` at `R=12`):** Unrolling `DEV_EXTRAP_DEPTH` from `R=6` to `R=12` degraded root accuracy on `tp_v2` (`0.9648 -> 0.8945`), `e2_rgcn_to_tp` (`0.9883 -> 0.9375`), and `e3_parallel_fusion` (`0.9844 -> 0.9375`). Even `e1_tp_to_rgcn` and `e4_coupled_recurrent` showed late stress-horizon drift on `DEV_IN` at `R=12` (`e1: 1.000 -> 0.961`, `e4: 0.996 -> 0.957`).
- **`NEG-04-02` (`E4` `R=2 -> R=6` Counterfactual Seam Washout):** Because `E4`'s coupled loop re-anchors `E_reach_step` on unmodified `w["E_reach_base"]` each step, `R=2` counterfactual interventions (`1.0000` local flip) decayed to `0.6884` by `R=6`.


## Expedition 05 · Negative Extraction Boundaries

- **`NEG-05-01` (`ORG-05` `E4` Coupled Loop `LIMITED_TIGHTLY_COUPLED_NEGATIVE`):** Bidirectional per-step coupling (`rgcn_to_tp_*` modulating `E_reach_step`, `tp_to_h`/`tp_to_e`, and `q_gate` routing `0.0000` causal weight to `q_tp`) prevents clean functional surgical extraction of an autonomous `TP` organ from `E4_CoupledRecurrent`.
