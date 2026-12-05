# FF-LFM3-07: Learned Role Coordinates and Exact Canonical Token-ID Identity

**Backbone:** `LiquidAI/LFM3-1.7B-Base` (frozen)  
**Workspace Scope:** Isolated in [experiments/ff-lfm3-07/](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/); `experiments/ff-lfm3-00..06` untouched.  
**Pre-Registered Frozen Eval:** `EVAL_07_PROSPECTIVE` (`60` families, `7,260` rows, `47` views, `sha256: 0732be253e304016...`) frozen in Phase 0 prior to Phase B/C training and evaluated in one untouched pass in Phase D.

---

## 1. Executive Summary

`FF-LFM3-07` separates **learned contextual role routing** (`L15_global` per-word start/end span pointers + voice) from **exact discrete identity comparison** (canonical LFM3 BPE token-ID sequence equality, zero `embed_tokens` cosine):

1. **Phase 0 Reconciles the `FF02` `26/80` vs `22/80` Discrepancy ([step07_phase0_integrity.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07_phase0_integrity.py)):**
   - Frozen `FF05/FF06` `System C` (`frozen_ff05_systemc.pt`, `6,155` params) maintains `0.000000` `FF03` parity delta.
   - Re-running `r05._fit_factorized` on `run_05bc.py`'s exact prompt set (`train05+ev05+ev03+ev02`) reproduces `26/80` `FF02`, whereas evaluating `frozen_ff05_systemc.pt` (fitted on `train05+ev03`) gives `22/80` on *both* `feat_full05` and `ev02`-only batches.
   - The `4`-family shift (`FF02_EVAL:F015`, `F065`, `F067`, `F078`, all `known_as_unknown` on `eval_unseen_passive_custody` / `eval_unseen_passive_neg_ub07`) arises from `~2.35e-4` `train05` CUDA `bfloat16` batch-composition differences amplifying across `220` AdamW epochs into `w_q1.weight` delta `0.215` and `w_v.weight` delta `0.142`.

2. **Phase A Coordinate Oracle Diagnostics Confirm the Bottleneck ([step07a_oracle_diagnosis.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07a_oracle_diagnosis.py)):**
   - Swapping ONLY `embed_tokens` -> canonical exact token-ID match (`fixed_exact_id`, zero retraining) raises `DEV_07` `ladder06_active_k8`: `94.4% -> 100.0%` (`falseSUP: 8.3% -> 0.0%`) and `k10`: `92.2% -> 100.0%` (`falseSUP: 11.7% -> 0.0%`).
   - Supplying oracle `(arg1, arg2)` and `(q_subj, q_obj)` spans + exact token-ID match (`oracle_both_exact_id`) to frozen `w_v` / `s_sup` / `s_cmp` restores every `FF06C` stress view (`66.1%–86.1% -> 100.0%`), `unseen06_guards_k5` (`66.7% -> 98.3%`), `unseen06_lodged_k5` (`60.6% -> 100.0%`), `unseen06_audit_k1` (`76.7% -> 100.0%`), and `dev07_multiword_k1` (`66.7% -> 100.0%`). It also reveals that `unseen06_audit_k1` and `unseen06_lodged_k5` were query-subject pointer failures (`q_subj = 26% / 34%`, `voice = 100.0% / 99.9%`), not voice failures.

3. **Phases B–D Architecture Ladder, Weak vs Aux-Span Training, and Prospective Validation ([step07b_train_ablation.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07b_train_ablation.py), [step07d_prospective_eval.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07d_prospective_eval.py)):**
   - **`ArmD2_DirectRole_AuxSpan` (`16,420` params, `fit=24.5s`)** — direct `(holder, held)` + preamble-robust multi-word `(q_subj, q_obj)` `L15_global` span pointers + discrete canonical token-ID equality:
     - **Cross-campaign regressions (`ArmA -> ArmD2`):** `FF02`: **`23/80 -> 79/80`** (`+70.0pp`, 95% CI `[+60.0, +80.0]pp`); `FF03`: `79/80 -> 80/80`; `FF05 active K=1..8`: `53/60 -> 59/60`; `FF06A active K=1..10`: `53/60 -> 58/60`; `FF06A guards`: `0/60 -> 45/60`; `FF06A lodged`: `3/60 -> 60/60`; `FF06A steward`: `50/60 -> 59/60`; `FF06C stress`: **`0/60 -> 54/60`** (`+90.0pp`, CI `[+81.7, +96.7]pp`).
     - **Frozen Prospective `EVAL_07_PROSPECTIVE` (`ArmA -> ArmD2`):** `0.0%` `false_supported_rate` across every prospective slice; digit exact-identity traps (`Alton10` vs `Alton104`, `K=6`): `33.3% (100% falseSUP) -> 99.4%` (`0/60 -> 59/60` families); unseen active/passive constructions (`administers`, `manages`, `entrusted unto ... under seal`, `oversight`, `safeguarded`): `90.0%–100.0%` (`0/60 -> 36/60` complete across all 10 grammar views); unseen prefix/both modifiers (`mod_prefix`, `mod_both`): `99.4%–100.0%` (`0/60 -> 32/60` across all 6 modifier views); unseen 1-distractor question preambles (`qpre_sealed`, `qpre_whether`): `99.4%–100.0%`; multi-word prefix traps (`Northern Research Consortium` vs `Syndicate`, `K=5`): `66.1% -> 90.6%` (`28/60` families vs `0/60`).
   - **Direct Role (`ArmD2`) vs Ordered Args + Mean Voice (`ArmD1`, `18,469` params):** `ArmD1` excels on `FF06C` (`59/60`), `FF06A guards` (`60/60`), and unseen suffix modifiers (`mod_suffix_k1: 96.1%` vs `ArmD2 84.4%`), yet degrades on multi-word clauses (`dev07_multiword_k1: 55.0%`, `eval07_multiword_trap_k5: 64.4%`, `v=52%`) because long 3-word entity spans dilute whole-sentence `c_l15_mean` voice features, and weakens on unseen passive/active verbs (`15/60` vs `36/60` `ev07_unseen_grammars_all`).
   - **Weak World-Level vs Auxiliary Span Supervision (`aux_span_weight = 0.0` vs `0.25`):** Pure weak world-level supervision fails to co-localize candidate and multi-word query span pointers over sparse `{0, 1}` exact-ID match matrices (`ArmD2_Weak`: `0/60` on prospective active/trap/mw/grammars, `0/80` `FF02`), whereas training-time-only auxiliary span cross-entropy (`0.25`) converges cleanly in `22.9s–28.1s`.

---

## 2. Phase 0: Baseline Integrity & `FF02` `26/80` vs `22/80` Reconciliation

| Run Configuration | `FF03` Max View Delta | `FF02` `fam_full` | `eval_unseen_passive_custody` | `eval_unseen_passive_neg_ub07` | Diff Families vs `repro05` |
|---|---:|---:|---:|---:|---|
| `FF05` `results_05bc.json` (`run_05bc.py`) | `0.000000` | **26/80** | 77.5% | 77.5% | reference |
| `repro05_on_full05_batch` (`train05+ev05+ev03+ev02`) | `0.000000` | **26/80** | 77.5% | 77.5% | `0` |
| `frozen06_on_full05_batch` (`frozen_ff05_systemc.pt`) | `0.000000` | **22/80** | 67.5% | 67.5% | `4` (`F015, F065, F067, F078`) |
| `frozen06_on_ev02_only_batch` (`frozen_ff05_systemc.pt`) | `0.000000` | **22/80** | 67.5% | 67.5% | `4` (`F015, F065, F067, F078`) |

- Exact weight & normalization deltas (`frozen_ff05_systemc.pt` vs `repro05_on_full05_batch`): `c_m_max_diff = 2.35e-4`, `c_s_max_diff = 1.19e-4`, `q_m_max_diff = 1.55e-4` -> `w_q1.weight` max diff `0.215`, `w_v.weight` max diff `0.142`, `s_sup` max diff `0.0039`. All 4 family flips occur solely as `known_as_unknown` (zero polarity flips) when CUDA `bfloat16` GEMM batching shifts `train05` inputs across `by_len[L]` groups.

---

## 3. Phase A: Coordinate Oracle Diagnostics on `DEV_07`

`DEV_07` (`3,180` rows across `FF06A` active/failure subsets, `FF06C` stress, and `dev07_multiword_k1`; `40–60` families). Notice `oracle_*` interventions are **diagnostic only** and are excluded from all operational systems in Phases B–D.

| View (`DEV_07`) | `baseline` | `fixed_exact_id` | `oracle_cand` | `oracle_query` | `oracle_both` | `oracle_both_exact_id` |
|---|---:|---:|---:|---:|---:|---:|
| `ladder06_active_k8` | 94.4% (`8.3%` fs) | **100.0%** (`0.0%` fs) | 94.4% | 94.4% | 94.4% | **100.0%** |
| `ladder06_active_k10` | 92.2% (`11.7%` fs) | **100.0%** (`0.0%` fs) | 92.2% | 92.2% | 92.2% | **100.0%** |
| `unseen06_guards_k5` | 66.7% (`c=99/0`) | 65.6% | **93.9%** (`c=99/99`) | 66.7% | **95.0%** | **98.3%** (`v=99.3%`) |
| `unseen06_lodged_k5` | 60.6% (`q=34/100`) | 59.4% | 60.6% | **96.7%** | **96.7%** | **100.0%** |
| `unseen06_audit_k1` | 76.7% (`q=26/99`) | 76.7% | 76.7% | **98.9%** | **98.9%** | **100.0%** |
| `stress06_prefix_k5` | 66.7% (`c=48/50`) | 66.7% | **98.9%** (`c=98/98`) | 66.7% | **98.9%** | **98.9%** |
| `stress06_suffix_k5` | 66.1% (`c=50/48`) | 66.7% | **100.0%** (`c=98/98`) | 66.1% | **100.0%** | **100.0%** |
| `stress06_both_k5` | 66.7% (`c=0/0`) | 66.7% | **100.0%** (`c=98/98`) | 66.7% | **100.0%** | **100.0%** |
| `stress06_q_preamble_k5` | 86.1% (`q=66/99`) | 87.2% | 86.1% | **100.0%** | **100.0%** | **100.0%** |
| `dev07_multiword_k1` | 66.7% (`q=0/0,c=0/0`) | 66.7% | 66.7% | 66.7% | **98.3%** | **100.0%** |

---

## 4. Phases B & C: Component Ablation & Training Matrix (`DEV_07`)

Trained on `TRAIN_07` (`180` families, `1,080` rows; exact full-batch gradient accumulation over `240` epochs, CUDA training times `17.9s–33.2s` after single-pass feature extraction).

| Arm | Params | Fit (s) | `act_k10` | `guards_k5` | `steward_k5` | `lodged_k5` | `stress_both_k5` | `q_pre_k5` | `dev_mw_k1` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `ArmA_FF05_Ref` | 6,155 | 0.0 | 92.2% | 66.7% | 96.7% | 60.6% | 66.7% | 86.1% | 66.7% |
| `ArmB_ExactID_NoRefit` | 6,155 | 0.0 | **100.0%** | 65.6% | **99.4%** | 59.4% | 66.7% | 87.2% | 66.7% |
| `ArmB_ExactID_Refit` | 6,155 | 17.9 | 96.7% | 66.7% | **100.0%** | **100.0%** | 66.7% | 76.1% | 66.7% |
| `ArmC1_OrderedVoice_Weak` | 14,361 | 21.8 | 37.8% | 50.0% | 61.1% | 66.1% | 35.6% | 68.3% | 69.2% |
| `ArmC1_OrderedVoice_AuxSpan` | 14,361 | 25.3 | 37.8% | 67.2% | 67.2% | 42.8% | 83.3% | 64.4% | 63.3% |
| `ArmC2_DirectRole_Weak` | 12,312 | 19.3 | 34.4% | 52.8% | 61.1% | 38.9% | 43.3% | 39.4% | 66.7% |
| `ArmC2_DirectRole_AuxSpan` | 12,312 | 22.9 | **100.0%** | 94.4% | **100.0%** | **100.0%** | **100.0%** | 67.8% | 67.5% |
| `ArmD1_OrderedVoice_Weak` | 18,469 | 25.4 | 48.9% | 41.7% | 54.4% | 43.3% | 38.9% | 58.3% | 69.2% |
| `ArmD1_OrderedVoice_AuxSpan` | 18,469 | 28.1 | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **99.4%** | **100.0%** | 55.0% |
| `ArmD2_DirectRole_Weak` | 16,420 | 21.2 | 33.9% | 51.7% | 62.2% | 41.7% | 42.8% | 42.2% | 66.7% |
| `ArmD2_DirectRole_AuxSpan` | 16,420 | 24.5 | **100.0%** | **97.2%** | **100.0%** | **100.0%** | **99.4%** | **99.4%** | **95.0%** |

---

## 5. Phase D: Frozen Prospective Validation (`EVAL_07_PROSPECTIVE`) & Regressions

Evaluated in a single frozen extraction pass across `21,580` total rows (`20,539` unique texts, `301.86s` CUDA extraction, max length `187` tokens, peak VRAM `3.49 GB` = `3,747,344,384` bytes; per-system inference on `7,260`-row `EVAL_07_PROSPECTIVE`: `8.48s–18.04s`). Zero gold spans or role labels are exposed at inference.

### 5.1 Complete-Family Summary (`EVAL_07_PROSPECTIVE`, `n=60` families)

| Arm | `act1..10` | `trap_digit` | `mw_trap` | `mods_all` | `unseen_gram` | `qpre_all` | `swaps_all` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `ArmA_FF05_Ref` | **60/60** | 0/60 | 0/60 | 0/60 | 0/60 | 0/60 | **60/60** |
| `ArmB_ExactID_Refit` | 50/60 | **60/60** | 0/60 | 0/60 | 0/60 | 0/60 | **60/60** |
| `ArmC2_DirectRole_AuxSpan` | 58/60 | 58/60 | 0/60 | 31/60 | 33/60 | 0/60 | **60/60** |
| `ArmD1_OrderedVoice_AuxSpan` | **60/60** | **60/60** | 23/60 | **34/60** | 15/60 | **22/60** | 40/60 |
| `ArmD2_DirectRole_AuxSpan` | 59/60 | 59/60 | **28/60** | 32/60 | **36/60** | 19/60 | **60/60** |
| `ArmD2_DirectRole_Weak` | 0/60 | 0/60 | 0/60 | 1/60 | 0/60 | 13/60 | 48/60 |

### 5.2 View-Level Prospective Accuracy, Spans, Exact-Match Precision, and `UNKNOWN`

Selected key views for `ArmD2_DirectRole_AuxSpan` vs `ArmA_FF05_Ref` and `ArmD1_OrderedVoice_AuxSpan`:

| Prospective View | `ArmA` Acc (fs%) | `ArmD1` Acc (`q`/`c`) | `ArmD2` Acc (fs%) | `ArmD2` UNK P/R | `ArmD2` `q` / `c` Spans | `ArmD2` `eqP` / `top1` |
|---|---:|---|---:|---|---|---|
| `eval07_active_k1..k10` | 100.0% (0%) | 100.0% (`100/100`) | **99.4%–100.0%** (0%) | 1.00 / 1.00 | `100/100`, `100/100` | 100% / 100% |
| `eval07_trap_digit_k6` | 33.3% (100%) | 100.0% (`100/100`) | **99.4%** (0.0%) | 1.00 / 1.00 | `100/100`, `98/94` | 98% / 98% |
| `eval07_multiword_trap_k1` | 66.7% (0%) | 80.0% (`c=50/40`) | **82.8%** (0.0%) | — | `100/100`, `73/82` | — |
| `eval07_multiword_trap_k5` | 66.1% (0%) | 64.4% (`50%` fs, `v=52%`) | **90.6%** (0.0%) | 0.90 / 1.00 | `100/100`, `87/84` | 98% / 98% |
| `eval07_mod_prefix_k5` | 66.7% (0%) | 96.7% (`v=95%`) | **100.0%** (0.0%) | 1.00 / 1.00 | `100/100`, `100/100` | 100% / 100% |
| `eval07_mod_both_k5` | 66.7% (0%) | 99.4% (`v=99%`) | **100.0%** (0.0%) | 1.00 / 1.00 | `100/100`, `100/100` | 100% / 100% |
| `eval07_mod_suffix_k1` | 66.7% (0%) | **96.1%** (`c=92/98`) | 84.4% (0.0%) | 0.91 / 1.00 | `100/100`, `51/100` | 100% / — |
| `eval07_mod_suffix_k5` | 66.7% (0%) | 96.7% | **96.1%** (0.0%) | — | `100/100`, `88/100` | — |
| `eval07_unseen07_administers_k5` | 66.7% (0%) | **100.0%** | **99.4%** (0.0%) | 0.98 / 1.00 | `100/100`, `96/98` | 100% / 100% |
| `eval07_unseen07_manages_k5` | 66.7% (0%) | 96.1% | **99.4%** (0.0%) | — | `100/100`, `99/96` | — |
| `eval07_unseen07_entrusted_seal_k1` | 66.7% (0%) | **100.0%** | **100.0%** (0.0%) | — | `100/100`, `100/100` | — |
| `eval07_unseen07_oversight_k5` | 80.0% (10.8%) | 98.3% | **99.4%** (0.0%) | — | `100/100`, `100/95` | — |
| `eval07_unseen07_safeguarded_k1` | 66.7% (0%) | **100.0%** | 90.0% (0.0%) | 0.85 / 1.00 | `100/100`, `76/100` | 100% / — |
| `eval07_qpre_sealed_k5` | 66.1% (0%) | 99.4% | **99.4%** (0.0%) | 1.00 / 1.00 | `100/100`, `100/100` | 100% / 100% |
| `eval07_qpre_whether_k5` | 66.7% (0%) | 98.9% | **100.0%** (0.0%) | 1.00 / 1.00 | `100/100`, `100/100` | 100% / 100% |
| `eval07_qpre_two_ents_k5` | 58.9% (0%) | 93.3% (`q=83/100`) | **93.9%** (0.0%) | 0.85 / 1.00 | `82/100`, `100/100` | 100% / 100% |
| `eval07_qpre_two_ents_neg_k5` | 43.3% (11.7%) | **69.4%** (`q=46/100`) | 62.8% (0.0%) | 0.47 / 1.00 | `38/100`, `100/100` | 100% / — |

- **Meaning-preserving & meaning-changing (`ArmD2_DirectRole_AuxSpan`):** `order_first_k6 = 1.000`, `order_last_k6 = 1.000`, `filler_inv_k8 = 1.000`, `active_k3..k10 = 0.994–1.000`; `low_unk_to_sup = 1.000`, `low_unk_to_cont = 1.000`, `high_unk_to_sup = 1.000`, `high_unk_to_cont = 1.000`.
- **Remaining prospective gaps (preserved untouched):**
  1. Passive followed by multi-word prepositional suffix (`"{o} is held by {h} on behalf of {mod_a}."` at `K=1`): `ArmD2` confuses `{h}` with `{mod_a}` (`c_holder=51%`, `84.4%` acc), whereas `ArmD1` reaches `96.1%` by separating argument detection from `w_v` voice.
  2. Coordinated two-entity preambles with `"not"` (`"Per review by {q1} and {q2}, does {s} currently not hold {i}?"`): `q_subj` drops to `38%–56%` (`62.8%–75.6%` acc) because `TRAIN_07` lacked `"not"` questions and had only 1-entity preambles.
  3. Multi-word shared-prefix boundary under `Per charter from {mod}` (`eval07_multiword_trap_k1`: `82.8%`, `c=73/82`).

### 5.3 Cross-Campaign Regressions (`FF02` / `FF03` / `FF05` / `FF06A` / `FF06C`)

| Arm | `FF02` (80) | `FF03` (80) | `FF05` act (60) | `06A` act (60) | `06A` guards (60) | `06A` lodged (60) | `06A` steward (60) | `06C` stress (60) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `ArmA_FF05_Ref` | 23/80 | 79/80 | 53/60 | 53/60 | 0/60 | 3/60 | 50/60 | 0/60 |
| `ArmB_ExactID_Refit` | **80/80** | **80/80** | 59/60 | 44/60 | 0/60 | 59/60 | 59/60 | 0/60 |
| `ArmC2_DirectRole_AuxSpan` | 77/80 | 79/80 | 59/60 | 58/60 | 38/60 | **60/60** | **60/60** | 1/60 |
| `ArmD1_OrderedVoice_AuxSpan` | 79/80 | 77/80 | **60/60** | **60/60** | **60/60** | **60/60** | **60/60** | **59/60** |
| `ArmD2_DirectRole_AuxSpan` | 79/80 | **80/80** | 59/60 | 58/60 | 45/60 | **60/60** | 59/60 | 54/60 |

**Paired Family Bootstrap Contrasts (`ArmD2_DirectRole_AuxSpan - ArmA_FF05_Ref`):**
- `ff02_full`: `+70.0pp` (`79/80` vs `23/80`, 95% CI `[+60.0, +80.0]pp`)
- `ff06c_all_stress`: `+90.0pp` (`54/60` vs `0/60`, 95% CI `[+81.7, +96.7]pp`)
- `ff06a_guards_all`: `+75.0pp` (`45/60` vs `0/60`, 95% CI `[+63.3, +85.0]pp`)
- `ff06a_lodged_all`: `+95.0pp` (`60/60` vs `3/60`, 95% CI `[+88.3, +100.0]pp`)
- `ev07_trap_digit_all`: `+98.3pp` (`59/60` vs `0/60`, 95% CI `[+95.0, +100.0]pp`)
- `ev07_unseen_grammars_all`: `+60.0pp` (`36/60` vs `0/60`, 95% CI `[+48.3, +71.7]pp`)
- `ev07_mods_all`: `+53.3pp` (`32/60` vs `0/60`, 95% CI `[+40.0, +66.7]pp`)
- `ev07_multiword_trap_all`: `+46.7pp` (`28/60` vs `0/60`, 95% CI `[+33.3, +60.0]pp`)
- `ev07_qpre_all`: `+31.7pp` (`19/60` vs `0/60`, 95% CI `[+20.0, +43.3]pp`)

---

## 6. Artifact & Verification Inventory

- [common07.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/common07.py) — canonical BPE span tokenization (`" " + span_str`) and single-forward `extract_07_features`
- [worlds_07.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/worlds_07.py) — pairwise word-disjoint splits (`TRAIN07`, `DEV07`, `FRESH07_EVAL`), `DEV_07` (`3,180` rows), frozen `EVAL_07_PROSPECTIVE` (`7,260` rows), symbolic oracle, and training/diagnostic-only `annotate_gold_spans`
- [arbiter07.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/arbiter07.py) — `CoordArbiter` (`Arm B`, `Arm C1/C2`, `Arm D1/D2`) with chunked inference and discrete exact token-ID match
- [step07_phase0_integrity.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07_phase0_integrity.py) -> `artifacts/results_07_phase0.json`, `artifacts/eval07_prospective_manifest.json`
- [step07a_oracle_diagnosis.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07a_oracle_diagnosis.py) -> `artifacts/results_07a_oracle.json`
- [step07b_train_ablation.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07b_train_ablation.py) -> `artifacts/ckpt_*.pt`, `artifacts/results_07b_dev.json`
- [step07d_prospective_eval.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/step07d_prospective_eval.py) -> `artifacts/results_07d_prospective.json`
- [tests.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-07/tests.py) — unit & artifact checks (`3/3` tests passed in `6.143s`)
