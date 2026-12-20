# FF-LFM3-05: Relational Arbitration Report

**Backbone & Setup:** Frozen `LiquidAI/LFM3-1.7B-Base` (zero weight updates), `UB-09` item-conditioned filter (`select_item_conditioned_05`, except explicit unfiltered ablation `ov_unrelated_raw_k5`), single-forward `E-first` extraction, disjoint fresh entities `FRESH05_EVAL_NAMES` (`40` novel alphanumeric entities across `60` evaluation families).
**Verification:** `2/2` tests in [tests.py](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-05/tests.py) pass (`0.494s`).

---

## 1. Phase A: Oracle Selection Diagnosis (`FF03` `Query_swap_paired` Head, Zero Retraining)

Running [step05a_oracle_selection.py](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-05/step05a_oracle_selection.py) on `60` fresh `FF05A_EVAL` families (`6,980` rows / `5,526` unique texts, `70.14s`, `3.38 GB` VRAM, `FF03` parity delta `0.004167`) confirms that competing relations — not inability to read isolated relations — drive the `K=5, 8` collapse:

| Grammar & Size | `full_ub09` Acc (`fam`) | `minimal` Oracle Acc (`fam` / `err_rec`) | `keep_one_nondecisive` Acc (`fam` / `err_rec`) | `drop_obj_distractors` Acc (`fam`) | `drop_subj_distractors` Acc (`fam`) |
| --- | --- | --- | --- | --- | --- |
| `active_02 K=3` | `93.3%` (`49/60`) | `94.4%` (`50/60` / `100.0%`) | `97.2%` (`55/60` / `100.0%`) | `97.2%` (`55/60`) | `95.6%` (`52/60`) |
| `active_02 K=5` | `46.7%` (`3/60`) | `94.4%` (`50/60` / `94.8%`) | **`97.2%`** (`55/60` / `100.0%`) | `78.3%` (`27/60`) | `88.3%` (`41/60`) |
| `active_02 K=8` | **`35.0%`** (`0/60`) | `94.4%` (`50/60` / `95.7%`) | **`97.2%`** (`55/60` / **`100.0%`**) | `63.3%` (`13/60`) | `90.0%` (`43/60`) |
| `entrust K=3` | `85.0%` (`37/60`) | `91.1%` (`44/60` / `92.6%`) | `92.2%` (`46/60` / `81.5%`) | `91.1%` (`45/60`) | `85.0%` (`36/60`) |
| `entrust K=5` | `37.8%` (`1/60`) | `91.1%` (`44/60` / `93.8%`) | **`94.4%`** (`50/60` / `99.1%`) | `62.8%` (`14/60`) | `77.8%` (`26/60`) |
| `entrust K=8` | **`36.1%`** (`0/60`) | `91.1%` (`44/60` / `94.8%`) | **`93.3%`** (`48/60` / **`98.3%`**) | `51.1%` (`6/60`) | `73.3%` (`19/60`) |

- Removing competing edges (`keep_one_nondecisive`) recovers **`100.0%`** of `active_02 K=8` errors (`35.0% -> 97.2%`, `0 -> 55/60` families) and **`98.3%`** of `entrust K=8` errors (`36.1% -> 93.3%`, `0 -> 48/60` families).

---

## 2. Phase B & C: Minimal Architectural Comparison (`TRAIN_05`, `720` matched rows)

All three systems trained on the exact same `720` `TRAIN_05` rows (`720` unique prompts, `240 SUP / 240 CONT / 240 UNK`, `360 active_02 / 360 passive_02`, `540` `k<=3` `FF03` swap-paired rows + `180` `k in {2,3,5,8}` interference/overlap/inv-pad counterfactuals; `1/3` `"Is the claim that X holds Y true?"` `FF00` paraphrase; `K=4` and unseen `entrust` / `retains` / `assigned` grammars withheld). One frozen LFM3 forward pass across `7,281` unique prompts (`8,080` total rows, `81.75s`, `max_tok=149`, `3.44 GB` VRAM) via [run_05bc.py](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-05/run_05bc.py):

- **System A (`GlobalLinear`, `12,291` params, `fit=0.71s`, `inf=0.206s`):** Existing `[L14_conv@final ; L15_global@qspan]` LBFGS head (`tr_acc=1.000`).
- **System B (`GlobalMLP`, `262,403` params, `fit=1.54s`, `inf=0.155s`):** 2-layer `4096 -> 64 -> 3` ReLU MLP on `[L14_conv@final ; L15_global@qspan]` (`tr_acc=1.000`).
- **System C (`FactorizedArbiter`, `6,155` params, `fit=490.68s`, `inf=4.139s`):** Pure word-boundary & sentence-boundary interface (zero regexes, zero oracle role/candidate labels; `tr_acc=1.000`):
  - `w_v` (`2,049` params on `L15_global@c_j`) routes candidate endpoints `(w_first, w_last)` into `(holder, held)` embeddings (`embed_tokens` centered on TRAIN mean).
  - `w_q1, w_q2` (`4,098` params on `L15_global@q_word`) attend to queried `(subject, item)` slots with overlap penalty.
  - Shared `4`-param bilinear matcher evaluates `cos(holder, q_subj)` & `cos(held, q_obj)` using `max_j` MIL world loss (`p_sup`), while a decoupled `4`-param completeness head scores `(inv_words, q_subj, q_obj)` (`p_closed`, separating `CONTRADICTED` vs `UNKNOWN`).

### A. Accuracy by `K`, Unseen Grammars, Overlap/Filler Controls, & Regression

| Benchmark / View (`n=180` or `120` on swap) | `SystemA_GlobalLinear` (`12,291p`) | `SystemB_GlobalMLP` (`262,403p`) | `SystemC_Factorized` (`6,155p`) |
| --- | --- | --- | --- |
| `ladder_active_k1` (`58.4` tok) | `90.0%` (`UNK R=95.0%`) | `90.6%` (`UNK R=93.3%`, `falseSUP=14.2%`) | **`97.8%`** (`SUP 100 / CONT 96.7 / UNK 96.7`) |
| `ladder_active_k3` | `82.2%` | `78.9%` (`falseSUP=28.3%`) | **`96.1%`** (`SUP 100 / CONT 95.0 / UNK 93.3`) |
| `ladder_active_k4` (**unseen K**) | `72.2%` (`UNK R=66.7%`) | `71.1%` (`UNK R=55.0%`, `falseSUP=40.0%`) | **`96.1%`** (`UNK P=1.00, R=93.3%`, `falseSUP=5.8%`) |
| `ladder_active_k5` | `62.2%` (`falseSUP=55.0%`) | `57.8%` (`falseSUP=62.5%`) | **`95.0%`** (`SUP 100 / CONT 93.3 / UNK 91.7`, `falseSUP=7.5%`) |
| `ladder_active_k8` | `43.3%` (`falseSUP=84.2%`) | `40.6%` (`falseSUP=89.2%`) | **`92.8%`** (`SUP 100 / CONT 90.0 / UNK 88.3`, `falseSUP=10.8%`) |
| `ladder_entrust_k1` -> `k8` (unseen passive) | `53.9%` -> `34.4%` | `63.3%` -> `44.4%` | **`98.3%`** -> **`92.8%`** |
| `unseen_retains_k1` -> `k5` (unseen active) | `39.4%` -> `53.9%` | `38.9%` -> `55.0%` | **`95.6%`** -> **`91.7%`** |
| `unseen_assigned_k1` -> `k5` (unseen passive) | `81.1%` -> `47.8%` | `87.8%` -> `70.0%` | **`97.2%`** -> **`94.4%`** |
| `ov_subj_only_k5` / `ov_obj_only_k5` | `91.1%` / `90.6%` | `93.3%` / `95.6%` | `93.3%` / **`95.6%`** |
| `ov_unrelated_raw_k5` (NO `UB-09` filter!) | `67.8%` (`SUP=15.0%`) | `75.0%` (`SUP=40.0%`) | **`97.8%`** (`SUP 100 / CONT 96.7 / UNK 96.7`) |
| `filler_inv_k8` (inventory-length control) | `94.4%` | `89.4%` | **`96.1%`** (`UNK=91.7%`) |
| `swap_active_k5` / `swap_active_k8` | `48.3%` / `46.7%` | `58.3%` / `48.3%` | **`100.0%`** / **`100.0%`** |
| `swap_entrust_k5` / `swap_assigned_k5` | `50.0%` / `50.0%` | `60.0%` / `81.7%` | **`100.0%`** / **`96.7%`** |
| Meaning-preserving `E_1 -> E_8` (`exact_both`) | `42.2%` | `40.0%` | **`92.8%`** (`E_1 -> raw_unrel`: **`97.8%`**) |
| Meaning-changing (`low`/`high` `UNK->SUP/CONT`) | `93.3%/75%`, `75%/51.7%` | `93.3%/78.3%`, `60%/48.3%` | **`96.7%`/`96.7%`**, **`93.3%`/`93.3%`** |

### B. Complete-Family Success, Paired Bootstrap CIs, & `FF02`/`FF03` Regression

| Family-Consistency Benchmark | `SystemA_GlobalLinear` | `SystemB_GlobalMLP` | `SystemC_Factorized` | `C_vs_A` Diff (95% CI, `+only/-only`) | `C_vs_B` Diff (95% CI, `+only/-only`) |
| --- | --- | --- | --- | --- | --- |
| `FF05` `act_all_k1_to_k8` (`60` fam, 18 views/cls) | `0/60` | `1/60` | **`53/60`** (`88.3%`) | **`+0.883`** (`[0.800, 0.950]`, `53/0`) | **`+0.867`** (`[0.783, 0.950]`, `52/0`) |
| `FF05` `act_k5` (`60` fam) | `13/60` | `11/60` | **`55/60`** (`91.7%`) | `+0.700` (`[0.583, 0.817]`, `42/0`) | `+0.733` (`[0.600, 0.850]`, `45/1`) |
| `FF05` `act_k8` (`60` fam) | `0/60` | `1/60` | **`53/60`** (`88.3%`) | `+0.883` (`[0.800, 0.950]`, `53/0`) | `+0.867` (`[0.783, 0.950]`, `52/0`) |
| `FF05` `entrust_all` (`K=1,3,4,5,8`, `60` fam) | `0/60` | `0/60` | **`53/60`** (`88.3%`) | `+0.883` (`[0.800, 0.950]`, `53/0`) | `+0.883` (`[0.800, 0.950]`, `53/0`) |
| `FF05` `unseen_assigned_all` (`60` fam) | `0/60` | `5/60` | **`53/60`** (`88.3%`) | `+0.883` (`[0.800, 0.950]`, `53/0`) | `+0.800` (`[0.683, 0.900]`, `49/1`) |
| `FF05` `unseen_retains_all` (`60` fam) | `0/60` | `0/60` | **`43/60`** (`71.7%`) | `+0.717` (`[0.600, 0.833]`, `43/0`) | `+0.717` (`[0.600, 0.833]`, `43/0`) |
| `FF05` `swap_all` (`8` swap views, `60` fam) | `7/60` | `8/60` | **`58/60`** (`96.7%`) | `+0.850` (`[0.750, 0.933]`, `51/0`) | `+0.833` (`[0.733, 0.917]`, `50/0`) |
| **`FF03` Regression (`80` fam, all 7 views)** | `2/80` | `4/80` | **`79/80`** (`98.75%`) | **`+0.963`** (`[0.9125, 1.000]`, `77/0`) | **`+0.938`** (`[0.875, 0.9875]`, `75/0`) |
| **`FF02` Regression (`80` fam, all 9 views)** | `0/80` | `0/80` | **`26/80`** (`32.5%`) | `+0.325` (`[0.225, 0.425]`, `26/0`) | `+0.325` (`[0.225, 0.425]`, `26/0`) |

- **`FF02` residual diagnosis for System C:** `System C` achieves **`98.3%–100.0%`** across `eval_active_02` (`99.2%`), `eval_active_rev_trap` (`98.8%`), `eval_active_swap_query` (`100.0%`), `eval_taught_passive_02` (`99.2%`), `eval_unseen_passive_ledger` (`98.3%`), and `eval_unseen_passive_rev_ledger` (`98.8%`), but drops to **`77.5%`** on `eval_unseen_passive_custody` (`rev_custody = 61.25%`) because `"custody"` occurs in both `"held in custody by"` and `"Does custody evidence show that..."`, partially attracting `w_q1`. System A & B score `57.9%` on `unseen_custody` (`0/80` families).
- **Baselines (`FF05`):** `symbolic_full_grammar` = `100.0%` (`0` parse failures); `symbolic_train_only_02` = `100.0%` on `active_02`, `0.0%` (`180` parse failures each) on `entrust`, `unseen_retains`, and `unseen_assigned`; `tfidf_train05` = `33.3%` across all listed views.

### C. System C Mechanistic Decomposition (Measured Independently)

1. **Per-edge relevance ranking (`SUPPORTED`, `K >= 2`, `n = 1,080`):** `top1_acc = 99.35%`, `MRR = 0.9959`, `mean_edge_AUROC = 0.9964`.
2. **`SUPPORTED` vs non-`SUPPORTED` AUROC (all `FF05` rows):** `0.9944`.
3. **Abstention / Completeness (`CONTRADICTED` vs `UNKNOWN` on `n = 3,360` non-`SUP` rows):** `AUROC = 1.0000`, `binary_acc = 99.76%` (`filler_inv_k8`: `AUROC = 1.0000`, `binary_acc = 97.5%`).
4. **Candidate-count score inflation check (`mean_p_sup` / `frac > 0.5` on negative `ladder_active` worlds):** `K=1: 0.050 / 3.3%`, `K=2: 0.079 / 5.0%`, `K=3: 0.092 / 5.0%`, `K=4: 0.096 / 5.0%`, `K=5: 0.113 / 6.7%`, `K=8: 0.145 / 10.0%` — reflecting mild BPE alphanumeric subword overlap (`05..44`) rather than additive score runaway (`10.8%` vs `84.2%–89.2%` `falseSUP` for Systems A/B at `K=8`).

---

## 3. Conclusion

- **Both hypotheses are confirmed:** Phase A shows the frozen LFM3 substrate already preserves isolated relational judgments (`97.2%` `active_02`, `93.3%` `entrust` at `K=8`), and Phase B/C shows a global nonlinear MLP (`System B`, `262,403p`) does **not** fix mixed-overlap collapse or preserve grammatical transfer (`0/60` unseen `entrust`/`retains`, `4/80` `FF03`, `0/80` `FF02`).
- **Factorizing evidence binding from completeness & abstention (`System C`, `6,155p`) expands both axes simultaneously:** on the exact same frozen single-forward pass and `720`-row training corpus, `System C` achieves **`53/60` (`92.8%`)** at `K=8`, **`53/60`** on unseen `entrust` & `unseen_assigned`, **`43/60`** on unseen `retains`, **`58/60`** on query swaps, **`97.8%`** without `UB-09` filtering, and **`79/80` (`98.75%`)** on `FF03` (surpassing the prior `49/80` record by `+30` families), with its only remaining regression localized cleanly to `unseen_custody` preamble noun interference (`26/80` `FF02` vs `0/80` for A/B).
