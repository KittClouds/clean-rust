# CLAUDIA-GF · Scientist Checkpoint Handoff

**Timestamp:** `2026-12-01T17:09-05:00` (`2026-12-01T22:09Z`)  
**Expedition:** `OWNER:GO | CLAUDIA-GF` (`GREENFIELD_ITERATIVE_DEVELOPMENT`)  
**Disposition Posture:** Dual non-scalarized (`Qualification status` vs `Exploration status` tracked separately; `CANONICAL_PROMOTION_AUTHORIZED = false`, `PROTECTED_EVALUATION_CONTACT_AUTHORIZED = false`, `PRETRAINED_BACKBONE_CONTACT_AUTHORIZED = false`, zero contact with `TRANSFER`/`IID_AUDIT`/`JOINT_TRANSFER`/`MECHANISM_TRANSFER`/`BANK-06`).

---

## 1. Completed Empirical Results Across All Environments

### A. Stage 1 & Stage 2 Anchors (Completed)
- **Historical Reproduction (`src/repro_historical.py`):** Historical `test_all.py` `20/20 PASS`; `336/336` `SEALED.json` hashes verified untouched; all 5 checkpoints (`tp`, `graph`, `recurrent`, `recurrent-cond`, `ruler`) reproduced with `0.0` `max_abs_diff` and exact `pred_sha256` equality under PyTorch `2.11.0+cu128`.
- **Repaired Curriculum (`gf_curriculum_v01`, `9,728` roots):** `test_curriculum.py` `4/4 PASS` (`100.00%` cycle-safe Kleene oracle agreement, `0` canonical collisions, `0` train/dev overlap, `0` target leakage).

### B. Unified `gf_curriculum_v01` Results (`DEV_IN` 1,024 / `DEV_EXTRAP_DEPTH` 256 / `DEV_EXTRAP_SIZE` 256)

| Architecture | Params | `DEV_IN fq` | `DEV_IN clause` | `DEV_IN cand` | `DEV_IN root_all` | `EXTRAP_DEPTH root_all` | `EXTRAP_SIZE root_all` | `R=6->8` Drift |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `OracleRef` | 0 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | Exact |
| `TypedMLP` | 457,105 | 0.7130 | 0.8940 | 0.6750 | 0.0693 | 0.2109 | 0.1445 | — |
| `RulerBaseline` | 293,265 | 0.9719 | 0.9078 | 0.7121 | 0.1729 | 0.2695 | 0.3867 | — |
| `tp_v0` / `tp_v0_wide` | 434K / 1.09M | 0.8694 / 0.8696 | 0.9592 / 0.9603 | 0.8671 / 0.8706 | 0.2998 / 0.2998 | 0.0391 / 0.0391 | 0.3633 / 0.3633 | Width control flat |
| `tp_v1` | 754,295 | 0.9788 | 0.9939 | 0.9796 | 0.7988 | 0.3398 | 0.5312 | Stalls `d>=2` |
| `tp_v2` | 1,081,756 | **0.9994** | 0.9981 | 0.9940 | 0.9668 | 0.9648 | **1.0000** | `0.9919 -> 0.9837` |
| **`tp_v3`** *(hillclimb)* | 1,338,908 | 0.9987 | 0.9993 | 0.9979 | 0.9756 | **1.0000** | **1.0000** | **`0.0` (`1.0000` locked)** |
| `rgcn_v0` | 3,785,489 | 0.9674 | 0.9909 | 0.9710 | 0.7812 | 0.7969 | 0.9023 | Fixed depth |
| `recurrent_graph_v0` | 1,752,593 | 0.9740 | 0.9932 | 0.9788 | 0.8193 | 0.9414 | 0.9570 | Drifts `R=7..8` |
| `recurrent_cond_v0` | 1,755,281 | 0.9398 | 0.9951 | 0.9856 | 0.5605 | 0.9414 | 0.9570 | Steep drift `R=6..8` |
| `rgcn_v1` | 1,324,532 | 0.9993 | 0.9992 | 0.9977 | 0.9814 | 0.8750 | 0.9336 | Fixed depth `L=3` |
| `rgcn_v2` | 952,582 | **0.9994** | **0.9999** | **0.9996** | **0.9932** | **1.0000** | 0.5430 | `SIZE` gate collapse |
| **`rgcn_v3`** *(hillclimb)* | 954,534 | 0.9990 | 0.9997 | 0.9991 | 0.9873 | **1.0000** | **1.0000** | **`0.0` (`R=4..8 = 1.0`)** |
| **`e1_tp_to_rgcn`** *(hybrid)* | **1,079,347** | 0.9993 | 0.9998 | 0.9995 | **0.9922** | **1.0000** | **1.0000** | **`0.0` (`R=6..8 = 1.0`)** |
| `e2_rgcn_to_tp` *(hybrid)* | 1,214,640 | 0.9989 | 0.9987 | 0.9958 | 0.9697 | 0.9883 | **1.0000** | `0.9973 -> 0.9964` |
| `e3_parallel_fusion` *(hybrid)* | 1,305,293 | **0.9996** | 0.9997 | 0.9991 | **0.9922** | 0.9844 | 0.9922 | `0.9964 -> 0.9864` |
| **`e4_coupled_recurrent`** *(hybrid)* | 1,179,133 | 0.9989 | **0.9999** | **0.9996** | 0.9873 | **1.0000** | **1.0000** | **`0.0` (`R=6..8 = 1.0`)** |

---

### C. `BANK-v4` (`D1/D2`, 7 Lanes, `3,584` DEV Roots — `allow_diagnostic=False`)

| Architecture | Params | Time / VRAM | `cand_leg` | `root_ex_gnd` | `mode_acc` | `act_vs_ask` | `act_in_opt` | `act_set_exact` | `next_state` |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|
| **`e1_tp_to_rgcn`** | 726,990 | 470.0s / 444.1 MB | **1.0000** | **1.0000** | 0.9113 | 0.9889 | **0.9719** | 0.9230 | 0.9089 |
| **`e4_coupled_recurrent`** | 758,226 | 550.7s / 526.2 MB | **1.0000** | **1.0000** | 0.9406 | **0.9928** | 0.9676 | 0.9124 | 0.9026 |
| **`rgcn_v3`** | 721,573 | 523.0s / 419.8 MB | 0.9997 | 0.9989 | **0.9721** | 0.9681 | 0.9685 | **0.9245** | **0.9592** |
| `ruler_baseline` | 529,172 | 289.2s / 180.0 MB | 0.9713 | 0.8119 | 0.9302 | 0.9390 | 0.8693 | 0.7038 | 0.5908 |
| `tp_v2` | 445,981 | 282.7s / 177.8 MB | 0.9713 | 0.8119 | 0.7952 | 0.8383 | 0.7933 | 0.5126 | 0.6835 |
| `typed_mlp` | 546,836 | 244.1s / 180.5 MB | 0.9711 | 0.8114 | 0.7952 | 0.8383 | 0.7764 | 0.4884 | 0.5517 |

*Key `BANK-v4` finding:* Hybrids hit `1.0000` root-exact grounding across all 3,584 DEV roots (vs `0.811` for `tp_v2` / baselines), with `e4` leading `act_vs_ask` (`0.9928`) and `e1` leading `act_argmax_in_opt` (`0.9719`). Across all architectures, `sokoban act_argmax_in_opt` remains `0.5319–0.5957`, isolating spatial push lookahead as the primary unclosed V4 domain bottleneck.

---

### D. `BANK-v5` (`D3`, 10 Lanes, `10,240` DEV Roots — `allow_diagnostic=False`)

| Architecture | Params | Time / VRAM | `root_ex_gnd` | `mode_acc` | `act_vs_ask` | `act_in_opt` | `act_set_ex` | `v5_ask_opt` | `v5_ask_set` | `next_state` | `PZU ask_acc` (`512` zero-unr) |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`e4_coupled_recurrent`** | 758,226 | 609.5s / 560.5 MB | 0.9995 | **0.9359** | 0.9412 | **0.9451** | **0.8164** | 0.9829 | **0.8658** | 0.9429 | **0.8305** |
| **`e1_tp_to_rgcn`** | 726,990 | 500.3s / 480.4 MB | **1.0000** | 0.9353 | 0.9427 | 0.9335 | 0.7988 | 0.9819 | 0.8573 | **0.9490** | **0.8305** |
| **`rgcn_v3`** | 721,573 | 479.1s / 450.4 MB | 0.9867 | 0.9324 | **0.9549** | 0.9357 | 0.7775 | **0.9838** | 0.8468 | 0.9182 | **0.8305** |
| `ruler_baseline` | 529,172 | 313.4s / 214.4 MB | 0.9641 | 0.8438 | 0.9067 | 0.9232 | 0.6629 | 0.8606 | 0.5490 | 0.5966 | 0.5593 |
| `tp_v2` | 445,981 | 366.9s / 211.9 MB | 0.9711 | 0.8169 | 0.9030 | 0.9161 | 0.6675 | 0.9206 | 0.5385 | 0.6710 | 0.6949 |
| `typed_mlp` | 546,836 | 322.9s / 214.9 MB | 0.9711 | 0.8152 | 0.9022 | 0.9186 | 0.6497 | 0.8606 | 0.5566 | 0.5345 | 0.5466 |

*Key `BANK-v5` findings:*
1. **Integrated hybrids dominate both standalone lineages on V5:** `e1_tp_to_rgcn` and `e4_coupled_recurrent` outperform both `rgcn_v3` and `tp_v2` on `root_exact_grounding`, `mode_acc`, `act_set_exact`, `v5_ask_set_exact`, and `next_state_acc` (`e4` leads `act_in_opt = 0.9451`, `act_set_exact = 0.8164`, `v5_ask_set = 0.8658`; `e1` leads `root_exact_grounding = 1.0000` and `next_state = 0.9490`).
2. **Non-grounding downstream `ASK` slice (`PZU`, `512` DEV partial roots with `unresolved_count == 0`):** `typed_mlp` (`0.5466`) and `ruler_baseline` (`0.5593`) sit near chance; `tp_v2` reaches `0.6949`; `rgcn_v3`, `e1`, and `e4` reach **`0.8305`** (+27–28pp over baselines) with `1.0000` exact action/request selection (`act_opt = 1.0`, `req_opt = 1.0`), pinpointing the remaining `~17%` ambiguity to multi-hop epistemic closure.

---

## 2. Currently Active & Remaining Queue (Running Uninterrupted)

- **Active Now (`task-613` on RTX 3080):** Running `DIAGNOSTIC_GOLD_SUBSTITUTION` (`--allow_diagnostic`) on `BANK-v4` & `BANK-v5` across `typed_mlp`, `tp_v2`, `rgcn_v3`, `e1_tp_to_rgcn`, and `e4_coupled_recurrent` (`v4_typed_mlp_DIAG` finished; `v4_tp_v2_DIAG` at step `500/1500`).
- **Next Serialized GPU Run:** Full CPU+CUDA scaling & encode-once benchmark (`src/bench_scaling.py --mode run --device auto`) across all 17 models (with newly verified `0.0`-diff `TPv3` encode-once dispatch) + `BANK-v5` backbones.
- **Closeout & Library Registration:** Finalize all §16 continuity ledgers + §17 reports (`CAPABILITY-REPORT.md`, `DEVELOPMENT-REPORT.md`, `QUALIFICATION-READINESS-REPORT.md`), verify zero `__pycache__` & read-only source integrity, and register in Kammi V3 + Live Library + Scientist Notebook with live readback checks.
