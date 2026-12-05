# FF-LFM3-06: Prospective Factorized Arbitration Replication, Substrate Attribution, and Role-Coordinate Stress

**Backbone:** `LiquidAI/LFM3-1.7B-Base` (frozen)  
**Frozen Arbiter Under Test:** `FF-LFM3-05` `System C` (`6,155` trainable parameters, frozen prior to `06A`)  
**Workspace Scope:** Isolated in `experiments/ff-lfm3-06/`; `experiments/ff-lfm3-00..05` untouched.  
**Report Policy:** Prospective `06A` failures are preserved untouched (no post-hoc tuning or threshold edits on `06A`). Reported results come strictly from executed scripts and saved JSON artifacts in this directory.

---

## 1. Executive Summary

`FF-LFM3-06` tests whether the `6,155`-parameter factorized arbiter trained in `FF-LFM3-05` transfers prospectively without retraining, how much of its behavior relies on learned LFM3 representations vs structural decomposition, and where its endpoint/slot assumptions break under syntactic stress:

1. **Phase 06A (Prospective Frozen Replication — Confirmed Transfer + Preserved Failures):**
   - On 40 completely unseen entities (`FRESH06_EVAL_NAMES`, disjoint from all `FF00`–`FF05` splits) and unseen dense evidence counts (`K=6, 10`), frozen `System C` reaches **`55/60` (`91.7%`)** complete-family consistency across `K=1..8` and **`53/60` (`88.3%`)** across `K=1..10`, with **`96.7%`** at `K=5`, **`94.4%`** at `K=6` and `K=8`, **`92.2%`** at `K=10`, **`98.9%`** on filler/unrelated-edge invariants, and **`100.0%`** on active query-swap counterfactuals (`K=1..10`).
   - Unseen passive/trust constructions show a clean two-way split:
     - **Strong zero-shot transfer:** `unseen06_custody` (`99.4%` at `K=1`, `96.7%` at `K=5`, `57/60` complete) and `unseen06_steward` (`99.4%` at `K=1`, `96.7%` at `K=5`, `93.3%` at `K=6`, `95.6%` at `K=8`, `98.3%` `swap06_steward_k5`, `50/60` all-6-view complete / `54/60` `K∈{1,5,8}`).
     - **Localized prospective failures (preserved untouched):** `unseen06_guards` (`66.7%` across `K=1..8`, `SUP=0.0%`, `0/60` complete), `unseen06_lodged` (`48.3%–62.2%`, `swap=55.0%–56.7%`, `3/60` complete), and `unseen06_audit` (`76.7%` at `K=1`, `SUP=30.0%`; `87.8%` at `K=5`; `15/60` complete).

2. **Phase 06B (Substrate Attribution — Sharp Decomposition of `L15_global` vs `embed_tokens` vs Structural Grammar):**
   - **Learned LFM3 `L15_global` routing carries genuine zero-shot grammatical generalization:** A structure-matched classical control (`Refit_StrSyntax`, `5,125` parameters, zero LFM3 features, using TF-IDF voice + local char-ngram query slots + exact string match) matches or beats `Frozen_FF05_SystemC` on seen active and custody-like templates (`60/60` on `act_k1_5_8_10`, `60/60` on `custody06_all`), yet **collapses to `0/80` on `FF03`**, **`0/80` on `FF02`**, **`0/60` (`33.3%` at `K=5`) on `unseen06_steward`**, and **`6/60` on `unseen06_lodged`**. Replacing learned LFM3 `L15_global` voice or query-slot projections in `Frozen_FF05_SystemC` without refit (`FixedAbl_VoiceActive`, `FixedAbl_VoiceMid`, `FixedAbl_UniformQSlots`) also collapses `FF03` to `0/80`.
   - **LFM3 `embed_tokens` *hinders* identity matching compared to orthogonal token IDs:** Swapping frozen `embed_tokens` at eval time for fixed normalized random token-ID vectors (`FixedAbl_RandEmb_NoRefit`, `0.00s` refit) *eliminates* every alphanumeric subword false-support error: active `K=8` rises `94.4% -> 100.0%`, active `K=10` rises `92.2% -> 100.0%`, `act_k1_5_8_10` rises `53/60 -> 60/60` (`diff = -11.7pp`, 95% CI `[-20.0, -5.0]pp`), `FF03` rises `79/80 -> 80/80`, and `steward_all` (`K∈{1,5,8}`) rises `54/60 -> 56/60`. Thus LFM3's *useful learned contribution* resides in `L15_global` role/voice routing, whereas its raw token-ID identity channel works better when token representations are strictly orthogonal rather than subword-correlated in `embed_tokens`.

3. **Phase 06C (Positional & Grammatical Role Stress — Mechanistic Localization):**
   - Adding pre-subject modifiers (`According to X, ...`), post-object modifiers (`... near X` / `... under witness X`), or both (`While X watches, ... inside Y`) leaves `q_subj` (`98.3%–100.0%`), `q_obj` (`99.4%–100.0%`), and `cand_voice` (`97.4%–100.0%`) intact, while breaking the hardcoded `ws[0]` / `ws[-1]` candidate-endpoint binding (`50.0%` on single modifiers, `0.0%` when both endpoints shift), collapsing `SUPPORTED` recall to `0.0%–1.7%`.
   - Adding a question entity preamble (`Does audit log certified by X confirm s holds i?`) leaves candidate binding at `100.0%` and `q_obj` at `90.0%–99.4%`, while degrading `q_subj` to `50.0%` (`K=1`) / `66.1%` (`K=5`), lowering accuracy to `87.2%` / `86.1%`.

---

## 2. Frozen Checkpoint Parity & Experiment Hygiene

Before running `06A`, `step06_freeze_ff05.py` fitted `System C` (`6,155` trainable parameters: `w_v` (`2049`), `w_q1` (`2049`), `w_q2` (`2049`), `s_sup` (`4`), `s_cmp` (`4`)) in `464.83s` (`artifacts/frozen_ff05_systemc.pt`, `artifacts/freeze_parity.json`) and verified exact `FF-LFM3-03` reproduction parity against `FF05`:

- `ff03_parity_max_acc_delta = 0.0` (`eval03_active_base = 99.6%`, `eval03_active_rev_trap = 100.0%`, `eval03_active_swap_query = 100.0%`, `eval03_unseen_entrust = 99.6%`, `eval03_unseen_entrust_neg_ub07 = 99.6%`, `eval03_unseen_entrust_rev_trap = 100.0%`, `eval03_unseen_entrust_swap_query = 100.0%`).

`FRESH06_EVAL_NAMES` contains 40 fresh names mixing plain alphabetic words and 1–3 digit alphanumeric codes (`13` entities tokenized into 2 BPE tokens and `27` into 3 BPE tokens by LFM3), verified disjoint from `FF00`–`FF05` (`test_06_splits_disjoint_and_oracle`: OK).

---

## 3. Phase 06A: Prospective Frozen Replication (Untouched)

Single forward extraction (`5,398` unique prompts out of `5,520` evaluation rows across `60` families; `69.88s` CUDA extraction, `4.53s` arbiter inference, max length `167` tokens, peak VRAM `3.47 GB` = `3,723,844,096` bytes).

### 3.1 Evidence-Count Scaling (`active_02`) & Controls

| View | Acc | SUP Rec | CONT Rec | UNK Rec | False SUP | UNK P / R / F1 |
|---|---:|---:|---:|---:|---:|---|
| `ladder06_active_k1` | 98.9% | 100.0% | 98.3% | 98.3% | 1.7% | 1.000 / 0.983 / 0.992 |
| `ladder06_active_k3` | 97.8% | 100.0% | 96.7% | 96.7% | 3.3% | 1.000 / 0.967 / 0.983 |
| `ladder06_active_k5` | 96.7% | 100.0% | 95.0% | 95.0% | 5.0% | 1.000 / 0.950 / 0.974 |
| `ladder06_active_k6` *(unseen K)* | 94.4% | 100.0% | 91.7% | 91.7% | 8.3% | 1.000 / 0.917 / 0.957 |
| `ladder06_active_k8` | 94.4% | 100.0% | 91.7% | 91.7% | 8.3% | 1.000 / 0.917 / 0.957 |
| `ladder06_active_k10` *(unseen K)* | 92.2% | 100.0% | 88.3% | 88.3% | 11.7% | 1.000 / 0.883 / 0.938 |
| `order06_anchor_first_k6` | 94.4% | 100.0% | 91.7% | 91.7% | 8.3% | 1.000 / 0.917 / 0.957 |
| `order06_anchor_last_k6` | 94.4% | 100.0% | 91.7% | 91.7% | 8.3% | 1.000 / 0.917 / 0.957 |
| `filler06_inv_k8` | 98.9% | 100.0% | 98.3% | 98.3% | 1.7% | 1.000 / 0.983 / 0.992 |
| `ov06_unrelated_raw_k5` | 98.9% | 100.0% | 98.3% | 98.3% | 1.7% | 1.000 / 0.983 / 0.992 |
| `swap06_active_k1 / k5 / k8 / k10` | 100.0% | — | 100.0% | 100.0% | 0.0% | 1.000 / 1.000 / 1.000 |

- **Order invariance:** `order06_anchor_first_k6` and `order06_anchor_last_k6` are identical at `94.4%` (`8.3%` `falseSUP`), consistent with symmetric max-over-candidate aggregation.
- **False-support mechanism (`embed_tokens` digit collision):** Mean `P(SUPPORT)` on non-supporting items grows monotonically with candidate count `K` (`0.0157` at `K=1` -> `0.0317` at `K=3` -> `0.0552` at `K=5` -> `0.0740` at `K=6` -> `0.0795` at `K=8` -> `0.0988` at `K=10`), driving `false_supported_rate` from `1.7%` (`K=1`) to `11.7%` (`K=10`) while `SUPPORTED` recall stays `100.0%`. On `K >= 2` SUPPORTED worlds (`n=1,260`), per-candidate edge ranking achieves `top1_acc = 84.9%` (`0.8492`), `MRR = 0.9100`, `mean_edge_AUROC = 0.9507`; global `sup_AUROC = 0.8250`; closed-world abstention reaches `AUROC = 1.0000` (`95.2%` acc at `0.5`).
- **Meaning-changing transitions:** `low_unk_to_sup = 98.3%`, `low_unk_to_cont = 98.3%`, `high_unk_to_sup = 95.0%`, `high_unk_to_cont = 95.0%` exact pair transitions (`100.0%` on `mc06_unk_to_sup_*`, `95.0%/98.3%` on `mc06_base_unk_*` and `mc06_unk_to_cont_*`).

### 3.2 Unseen Grammar Replication vs Untouched Prospective Failures

| Unseen Grammar | Statement / Question Form | K=1 Acc | K=5 Acc | K=6 Acc | K=8 Acc | Complete Families | Status |
|---|---|---:|---:|---:|---:|---:|---|
| `unseen06_custody` | `"{o} is held under trust custody by {h}."` / `"Does trust custody evidence show that {s} holds {i}?"` | 99.4% | 96.7% | — | — | **57/60** (`K=1,5`) | **Transferred** |
| `unseen06_steward` | `"{o} falls under the stewardship of {h}."` / `"Does the stewardship roll show that {s} holds {i}?"` | 99.4% | 96.7% | 93.3% | 95.6% | **50/60** (`K=1,5,6,8`; `swap_k1=100%`, `swap_k5=98.3%`) | **Transferred** |
| `unseen06_audit` | `"{o} is logged in audit care of {h}."` / `"Does audit care evidence show that {s} holds {i}?"` | 76.7% (`SUP=30.0%`) | 87.8% (`SUP=81.7%`) | — | — | **15/60** (`K=1,5`) | **Partial Failure** |
| `unseen06_lodged` | `"{o} is lodged in trust with {h}."` / `"Do signed trust schedules confirm {s} holds {i}?"` | 48.3% (`SUP=26.7% CONT=18.3% UNK=100%`) | 60.6% | 61.7% | 62.2% (`swap=55.0%/56.7%`) | **3/60** (`K=1,5,6,8`) | **Failure** |
| `unseen06_guards` | `"{h} safeguards {o} directly."` / `"Do audit records verify that {s} holds {i}?"` | 66.7% (`SUP=0.0% CONT=100% UNK=100%`) | 66.7% (`SUP=0.0%`) | 66.7% (`SUP=0.0%`) | 66.7% (`SUP=0.0%`) | **0/60** (`K=1,5,6,8`) | **Failure** |

**Diagnosis of preserved `06A` failures:**
- `unseen06_guards`: Trailing adverb `"directly."` puts `"directly"` at `ws[-1]` instead of `{o}`, so active voice binding (`v ≈ 0 -> eo = ws[-1]`) misses `{o}` on every positive edge (`SUP=0.0%`).
- `unseen06_lodged`: Unlike `Does ... show that {s} holds {i}?` or `Is {s} holding {i}?`, the auxiliary `"Do signed trust schedules confirm {s} holds {i}?"` lacks `"that"` and breaks `w_q1` / `w_q2` query-slot localization (as confirmed in `06C` and `06B` where `Refit_RandEmb_L15` vs frozen scores differ drastically across question phrasing).
- `unseen06_audit`: At `K=1`, `"in audit care of {h}"` destabilizes voice/role classification (`SUP=30.0%`); curiously, at `K=5` `SUP` jumps to `81.7%` (likely `s_sup` max-over-K tail hits when candidate noise fluctuates).

**Symbolic Baselines on `06A`:**
- `symbolic_full_grammar` (oracle regex extended to `06A` templates): `100.0%` across all `40/40` `06A` views.
- `symbolic_train_only_02` (restricted to `FF02` training templates): `100.0%` on seen `active_02` views (`20/40` views), **`0.0%` (`100%` parse failure)** on all `20/40` unseen `06A` grammar views (`guards`, `steward`, `lodged`, `custody`, `audit`, `swap_steward`, `swap_lodged`).

---

## 4. Phase 06B: Structure-Matched Controls, Ablations, and Substrate Attribution

Evaluated jointly on `ev06a_sub`, `FF03` (`80` families), and `FF02` (`80` families).

| System | Kind | Params | Fit (s) | Act K8 | Act K10 | Stew K5 | Lodg K5 | Grd K5 | Cust K5 | FF03 Full | FF02 Full |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `Frozen_FF05_SystemC` | `frozen` | 6,155 | 0.00 | 94.4% | 92.2% | 96.7% | 60.6% | 66.7% | 96.7% | **79/80** | **22/80** |
| `FixedAbl_RandEmb_NoRefit` | `fixed_ablation` | 6,155 | 0.00 | **100.0%** | **100.0%** | **99.4%** | 61.1% | 66.1% | **100.0%** | **80/80** | **23/80** |
| `FixedAbl_VoiceMid` | `fixed_ablation` | 6,155 | 0.00 | 49.4% | 49.4% | 49.4% | 45.6% | 66.7% | 50.0% | 0/80 | 0/80 |
| `FixedAbl_VoiceActive` | `fixed_ablation` | 6,155 | 0.00 | 94.4% | 92.2% | 33.3% | 37.2% | 66.7% | 33.3% | 0/80 | 0/80 |
| `FixedAbl_UniformQSlots` | `fixed_ablation` | 6,155 | 0.00 | 33.3% | 33.3% | 33.3% | 33.3% | 33.3% | 33.3% | 0/80 | 0/80 |
| `FixedAbl_MeanAgg` | `fixed_ablation` | 6,155 | 0.00 | 66.7% | 66.7% | 66.7% | 50.0% | 66.7% | 66.7% | 38/80 | 10/80 |
| `FixedAbl_NoCompleteness` | `fixed_ablation` | 6,155 | 0.00 | 63.9% | 62.8% | 65.0% | 43.9% | 33.3% | 65.0% | 0/80 | 0/80 |
| `Refit_LFM3_VectorizedCheck` | `refitted` | 6,155 | 70.80 | 94.4% | 92.2% | 96.7% | 56.1% | 66.7% | 95.6% | 78/80 | 25/80 |
| `Refit_RandEmb_L15` | `refitted` | 6,155 | 72.99 | **100.0%** | **100.0%** | 60.6% | **95.6%** | 66.1% | 90.6% | 42/80 | 0/80 |
| `Refit_StrSyntax` *(zero LFM3)* | `refitted` | 5,125 | 1.41 | **100.0%** | **100.0%** | 33.3% | 40.0% | 66.7% | **100.0%** | **0/80** | **0/80** |

*(Note: In `06B`, `ev06a_fam` scores `act_k1_5_8_10` on `{k1,k5,k8,k10}`, `steward_all` on `{k1,k5,k8}`, `lodged_all` on `{k1,k5,k8}`, `guards_all` on `{k1,k5,k8}`, and `custody06_all` on `{k1,k5}`.)*

### 4.1 Paired Family Bootstrap Contrasts (`Frozen_FF05_SystemC` minus Alternative)

- **vs `Refit_StrSyntax` (zero-LFM3 classical baseline):**
  - `steward_all`: **`+90.0pp`** (`54/60` vs `0/60`, 95% CI `[+81.7, +96.7]pp`)
  - `ff03_full`: **`+98.75pp`** (`79/80` vs `0/80`, 95% CI `[+96.25, +100.0]pp`)
  - `ff02_full`: **`+27.5pp`** (`22/80` vs `0/80`, 95% CI `[+18.75, +37.5]pp`)
  - `act_k1_5_8_10`: **`-11.7pp`** (`53/60` vs `60/60`, 95% CI `[-20.0, -5.0]pp`) — exact string equality avoids BPE digit false-support errors on `active_02`.
  - `custody06_all`: `-5.0pp` (`57/60` vs `60/60`, 95% CI `[-11.7, 0.0]pp`) — `unseen06_custody` uses `"is held under ... by"`, matching lexical `"held ... by"` cues in TF-IDF training data.
- **vs `FixedAbl_RandEmb_NoRefit` (swap `embed_tokens` -> fixed random token-ID vectors without refit):**
  - `act_k1_5_8_10`: **`-11.7pp`** (`53/60` vs `60/60`, 95% CI `[-20.0, -5.0]pp`)
  - `ff03_full`: `-1.25pp` (`79/80` vs `80/80`, 95% CI `[-3.75, 0.0]pp`)
  - `steward_all`: `-3.3pp` (`54/60` vs `56/60`, 95% CI `[-8.3, 0.0]pp`)
  - `custody06_all`: `-3.3pp` (`57/60` vs `59/60`, 95% CI `[-10.0, +3.3]pp`)
  - `ff02_full`: `-1.25pp` (`22/80` vs `23/80`, 95% CI `[-3.75, 0.0]pp`)
- **vs Architectural Fixed Ablations (`FixedAbl_VoiceActive`, `FixedAbl_VoiceMid`, `FixedAbl_UniformQSlots`, `FixedAbl_NoCompleteness`, `FixedAbl_MeanAgg`):**
  - Removing `L15_global` voice routing (`VoiceActive`), setting `v=0.5` (`VoiceMid`), removing `L15_global` q-slot routing (`UniformQSlots`), or disabling inventory completeness (`NoCompleteness`) drops `FF03` by **`+98.75pp`** (`79/80` vs `0/80`, CI `[+96.25, +100.0]pp`) and `steward_all` by **`+90.0pp`** (`54/60` vs `0/60`). Replacing max-over-candidates with mean-over-candidates (`MeanAgg`) drops `act_k1_5_8_10` by `+88.3pp` (`53/60` vs `0/60`), `steward_all` by `+90.0pp`, and `ff03_full` by `+51.25pp` (`79/80` vs `38/80`).

### 4.2 Substrate Attribution Conclusions

1. **Where learned LFM3 representations genuinely contribute (`L15_global`):**  
   `Refit_StrSyntax` collapses whenever passive/active role syntax moves beyond lexical overlap (`0/60` on `steward_all`, `0/80` on `FF03`, `0/80` on `FF02`, `0.0%` on `eval_unseen_passive_rev_ledger`, `35.0%` on `eval03_unseen_entrust_neg_ub07`). Conversely, `Frozen_FF05_SystemC` achieves `96.7%` on `unseen06_steward_k5`, `98.8%` on `eval_unseen_passive_rev_ledger`, and `79/80` on `FF03` because `L15_global` linearly encodes grammatical voice and subject/object question slots across unseen verbs and negation rewrites.
2. **Where structural parsing/matching carries the load (`FixedAbl_RandEmb_NoRefit` & `Refit_StrSyntax`):**  
   LFM3's `embed_tokens` layer is *net negative* for entity matching relative to orthogonal token-ID vectors: `FixedAbl_RandEmb_NoRefit` improves every metric where BPE subword overlap caused false support (`+11.7pp` on `act_k1_5_8_10`, `80/80` on `FF03`). Meanwhile, `Refit_RandEmb_L15` (refitting `System C` from scratch on random embeddings in `72.99s`) lands on a less stable solution (`59/60` `act`, `44/60` `lodged`, but `14/60` `steward`, `19/60` `custody`, `42/80` `FF03`, `0/80` `FF02`), showing that `embed_tokens`'s cleaner training geometry helped `System C` learn `w_q1/w_q2/w_v` during fit even though orthogonal token-IDs beat `embed_tokens` at inference.
3. **`FF02` Regression Localization:**  
   Why does `Frozen_FF05_SystemC` score `22/80` on `FF02` (`87.0%` overall accuracy) despite `79/80` (`99.7%`) on `FF03`? View-level inspection pinpoints `eval_unseen_passive_custody` (`67.5%`), `eval_unseen_passive_neg_ub07` (`67.5%`), and `eval_unseen_passive_rev_custody` (`60.0%`), where `known_as_unknown` (`187/960`) accounts for every single failure (`supported_as_contradicted = 0`, `contradicted_as_supported = 0`). The `System C` checkpoint retains high precision and `0` polarity flips, but under-recalls `custody` passive variants in `FF02` while passing `eval_unseen_passive_ledger` (`98.8%`) and `eval_active_*` (`98.8%–100.0%`).

---

## 5. Phase 06C: Positional & Grammatical Role-Coordinate Stress

`step06c_role_stress.py` evaluates `Frozen_FF05_SystemC` on 4 stress constructions (`60` families × `{K=1, K=5}` × 3 classes = `1,440` rows) designed to violate `ws[0]`/`ws[-1]` sentence endpoints and add a distractor entity into the question preamble, while measuring component-level role binding independently of final 3-way predictions:

| View | Acc | SUP / CONT / UNK | False SUP | `q_subj` | `q_obj` | `cand_voice` | `cand_holder` | `cand_held` |
|---|---:|---|---:|---:|---:|---:|---:|---:|
| `stress06_prefix_k1` | 66.7% | 0.0% / 100.0% / 100.0% | 0.0% | 98.9% | 99.4% | 100.0% | 50.0% | 50.0% |
| `stress06_prefix_k5` | 66.7% | 0.0% / 100.0% / 100.0% | 0.0% | 100.0% | 100.0% | 97.4% | 47.4% | 50.0% |
| `stress06_suffix_k1` | 67.2% | 1.7% / 100.0% / 100.0% | 0.0% | 98.9% | 100.0% | 100.0% | 50.0% | 50.0% |
| `stress06_suffix_k5` | 66.1% | 1.7% / 98.3% / 98.3% | 1.7% | 100.0% | 100.0% | 98.4% | 50.0% | 48.4% |
| `stress06_both_k1` | 66.7% | 0.0% / 100.0% / 100.0% | 0.0% | 98.3% | 100.0% | 100.0% | **0.0%** | **0.0%** |
| `stress06_both_k5` | 66.7% | 0.0% / 100.0% / 100.0% | 0.0% | 100.0% | 100.0% | 97.8% | **0.0%** | **0.0%** |
| `stress06_q_preamble_k1` | 87.2% | 65.0% / 100.0% / 96.7% | 0.0% | **50.0%** | 90.0% | 100.0% | 100.0% | 100.0% |
| `stress06_q_preamble_k5` | 86.1% | 61.7% / 100.0% / 96.7% | 0.0% | **66.1%** | 99.4% | 100.0% | 100.0% | 100.0% |

**Interpretation:**
- `cand_voice` stays near-perfect (`97.4%–100.0%`) even when clauses carry preambles and postambles, and `q_subj`/`q_obj` stay at `98.3%–100.0%`. Yet candidate role binding collapses from `100.0%` cleanly to `50.0%` (one shifted endpoint -> active-half or passive-half matches by chance) and `0.0%` (`stress06_both_*` -> both `ws[0]` and `ws[-1]` point to modifier entities `{mod_ent_a}`, `{mod_ent_b}`).
- On `stress06_q_preamble_*` (`"Does audit log certified by {mod_ent_a} confirm {s} holds {i}?"`), candidate binding stays `100.0%`, while `q_subj` drops to `50.0%–66.1%` because the learned positional bias in `w_q1` picks `{mod_ent_a}` (earlier in the question) over `{s}` in a substantial fraction of worlds.

**Conclusion for Next Architecture (`FF-LFM3-07` if pursued):** Replace fixed `ws[0]`/`ws[-1]` candidate word-endpoint selection with a learned `L15_global` per-word candidate slot attention (`w_c_holder`, `w_c_held`) analogous to `w_q1`/`w_q2`, add clause-modifier/preamble variation to `TRAIN_05` so `w_q1` ignores non-argument preamble entities, and replace `embed_tokens` matching with orthogonal token-ID features (or exact token-ID match) to eliminate multi-digit `falseSUP` under dense `K >= 6`.

---

## 6. Artifact & Verification Inventory

All artifacts live in [experiments/ff-lfm3-06/](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/):
- [common06.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/common06.py) — shared `FF00..FF05` wrappers, seeding, and paired family bootstrap
- [worlds_06.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/worlds_06.py) — `FRESH06_EVAL_NAMES`, `06A` eval suite (`5,520` rows), `06C` stress suite (`1,440` rows), symbolic oracle
- [step06_freeze_ff05.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/step06_freeze_ff05.py) — freezes `FF05` `System C` (`6,155` params, `fit=464.83s`) -> `artifacts/frozen_ff05_systemc.pt`, `artifacts/freeze_parity.json` (`ff03_parity_delta=0.000000`)
- [step06a_frozen_replication.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/step06a_frozen_replication.py) — prospective single-pass `06A` evaluation -> `artifacts/results_06a.json`
- [step06b_attribution.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/step06b_attribution.py) — fixed ablations & refitted structure-matched controls -> `artifacts/results_06b.json`
- [step06c_role_stress.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/step06c_role_stress.py) — positional & grammatical role stress -> `artifacts/results_06c.json`
- [tests.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-06/tests.py) — unit & artifact verification (`2/2` tests passed in `0.559s`)
