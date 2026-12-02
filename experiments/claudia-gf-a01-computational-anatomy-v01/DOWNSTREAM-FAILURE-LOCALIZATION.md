# DOWNSTREAM-FAILURE-LOCALIZATION · `CLAUDIA-GF-A01`

**Generated UTC:** 2026-12-02T01:10:04.285988+00:00  
**Covers:** (1) Exact `BANK-v5` `PZU` (`is_partial & is_partial_zero_unresolved`) 3-way reconciliation; (2) `BANK-v4` `Sokoban` grounding-vs-consequence-vs-policy anatomy + rank errors; (3) Same-checkpoint ABI substitution vs separately trained `_DIAG`.

---

## 1. Exact `BANK-v5` `PZU` Reconciliation (`partial` & `unresolved == 0`)

- **Exact `PZU` Root Count:** `512`
- **True `y_mode` Distribution in `PZU`:** `ACT = 284`, `ASK = 188`, `ABSTAIN = 40`
- **Non-PZU Partial (`unresolved > 0`):** `4608` roots (`ACT=812`, `ASK=1914`, `ABSTAIN=1882`)

> Why prior summaries differed across conditioning definitions: `PZU` contains `284` true `ACT`, `188` true `ASK`, and `40` true `ABSTAIN` roots. Unconditional `mode_acc`, true-`ACT`-conditioned accuracy, and predicted-`ACT` precision measure genuinely distinct failure modes.

### 1.1 Three-Way `PZU` Conditioning Table

| Model | Uncond `cand_leg` | Uncond `mode_acc` | Uncond `act_vs_ask` | True-ACT `mode` | True-ACT `in_opt` | True-ASK `mode` | True-ASK `in_opt` | True-ABS `mode` | Pred-ACT `prec (n)` | Pred-ASK `prec (n)` | Contrast `nonPZU mode` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---:|
| `typed_mlp` | 1.0000 | 0.5508 | 0.5466 | 0.3239 | 1.0000 | 0.8830 | 0.8191 | 0.6000 | 0.7077 (130) | 0.4854 (342) | 0.7856 |
| `ruler_baseline` | 1.0000 | 0.5547 | 0.5593 | 0.4085 | 1.0000 | 0.7872 | 0.8511 | 0.5000 | 0.6591 (176) | 0.4837 (306) | 0.8086 |
| `tp_v2` | 1.0000 | 0.6875 | 0.6949 | 0.7465 | 1.0000 | 0.6170 | 1.0000 | 0.6000 | 0.7067 (300) | 0.6744 (172) | 0.7656 |
| `rgcn_v3` | 1.0000 | 0.8125 | 0.8305 | 0.9718 | 1.0000 | 0.6170 | 1.0000 | 0.6000 | 0.7582 (364) | 0.9831 (118) | 0.8780 |
| `e1_tp_to_rgcn` | 1.0000 | 0.8125 | 0.8305 | 0.9718 | 1.0000 | 0.6170 | 1.0000 | 0.6000 | 0.7582 (364) | 0.9831 (118) | 0.8845 |
| `e4_coupled_recurrent` | 1.0000 | 0.8125 | 0.8305 | 0.9718 | 1.0000 | 0.6170 | 1.0000 | 0.6000 | 0.7582 (364) | 1.0000 (116) | 0.8828 |

---

## 2. `BANK-v4` `Sokoban` Error Anatomy (`n = 512`, `full = 256`, `partial = 256`, `y_mode==ACT = 94`)

### 2.1 Stage-by-Stage Waterfall & Conditional Action Accuracy

| Model | `cand_leg` | `gr_root` | `full legal` | `full next_st` | `full goal_d` | `full pairw` | `full canon` | `mode_ok` | `ACT in_opt` | `ACT | gr_ok` | `ACT | gd_ok` | `Rank<=2` | `Rank<=3` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `typed_mlp` | 0.9492 | 0.9219 | 1.0000 | 0.0000 | 0.9883 | 0.3711 | 0.1875 | 0.5820 | 0.5319 | 0.5319 | 0.5165 | 0.8298 | 0.9894 |
| `ruler_baseline` | 0.9492 | 0.9219 | 1.0000 | 0.0000 | 0.9883 | 0.6328 | 0.1953 | 0.8398 | 0.5638 | 0.5638 | 0.5495 | 0.8617 | 0.9894 |
| `tp_v2` | 0.9492 | 0.9219 | 1.0000 | 0.0000 | 0.9883 | 0.5703 | 0.2031 | 0.5820 | 0.5638 | 0.5638 | 0.5495 | 0.8298 | 0.9787 |
| `rgcn_v3` | 1.0000 | 1.0000 | 1.0000 | 0.1445 | 1.0000 | 0.6406 | 0.2109 | 0.8398 | 0.5851 | 0.5851 | 0.5851 | 0.8830 | 0.9787 |
| `e1_tp_to_rgcn` | 1.0000 | 1.0000 | 1.0000 | 0.0391 | 0.9883 | 0.3789 | 0.2148 | 0.4492 | 0.5851 | 0.5851 | 0.5714 | 0.8191 | 0.9787 |
| `e4_coupled_recurrent` | 1.0000 | 1.0000 | 1.0000 | 0.1133 | 1.0000 | 0.3984 | 0.2305 | 0.6309 | 0.5957 | 0.5957 | 0.5957 | 0.8404 | 0.9787 |

### 2.2 Same-Checkpoint ABI Substitution vs Separately-Trained `_DIAG` (`Sokoban` `act_in_opt`)

> Notice `BankUnifiedModel` `diag_ground_proj` / `diag_conseq_proj` are never invoked under ordinary `integrated` inputs, whereas `_DIAG` checkpoints trained under `allow_diagnostic=True` unmasked partial-row consequence supervision.

| Model | `OrdCkpt+Ord (ACT)` | `OrdCkpt+GoldGr (NS)` | `OrdCkpt+GoldCq (ACT)` | `DiagCkpt+Ord (ACT)` | `DiagCkpt+GoldGr (NS)` | `DiagCkpt+GoldCq (ACT)` | `||W_diag|| (ord -> diag)` |
|---|---:|---:|---:|---:|---:|---:|---|
| `typed_mlp` | 0.5319 | 0.0000 | 0.0000 | 0.5957 | 0.0000 | 0.0000 | `g:5.68->5.68, c:5.68->5.68` |
| `tp_v2` | 0.5638 | 0.0000 | 0.0106 | 0.5319 | 0.0000 | 0.0106 | `g:5.60->5.60, c:5.61->5.61` |
| `rgcn_v3` | 0.5851 | 0.1055 | 0.0000 | 0.5532 | 0.0586 | 0.0000 | `g:5.66->5.66, c:5.75->5.75` |
| `e1_tp_to_rgcn` | 0.5851 | 0.0391 | 0.0426 | 0.5000 | 0.0312 | 0.0000 | `g:5.83->5.83, c:5.60->5.60` |
| `e4_coupled_recurrent` | 0.5957 | 0.1367 | 0.0000 | 0.5638 | 0.0156 | 0.0000 | `g:5.76->5.76, c:5.70->5.70` |
