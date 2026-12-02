# FF-LFM3-04: Evidence-Set Interference Report

**Substrate & Interface:** Frozen `LiquidAI/LFM3-1.7B-Base`, `UB-09` item-conditioned filter only (`select_item_conditioned`, except explicit unfiltered ablations), single-forward `E-first` prompt, dual-depth linear observer `[L14_conv@final ; L15_global@qspan]` (`4,096` dims, `12,291` parameters, CPU FP64 LBFGS `C=1.0`).
**Evaluation Scope (`FF04_EVAL`):** `60` fresh semantic families using disjoint `FRESH04_EVAL_NAMES` (`40` novel alphanumeric entities), spanning `K in {1, 2, 3, 5, 8}` `HOLDS` sentences, `active_02` and unseen `entrust` passive grammar (`"Y is entrusted to X."`), subject/object/unrelated overlap decomposition, token-length-matched non-`HOLDS` & inventory-length controls, meaning-preserving ($E_1 \subset E_K$) and meaning-changing ($\text{UNKNOWN} \to \text{SUPPORTED/CONTRADICTED}$) pairs, anchor ordering, query role swaps, and `Q_first` prompt-order probes (`6,440` diagnostic rows / `5,500` unique extracted texts in `run_04ab.py` in `80.77s`, `max_tokens=146`, `3.37 GB` peak VRAM; `7,960` rows / `6,980` unique in `run_04c.py` in `101.72s`). `3/3` unit tests pass (`tests.py`).

---

## 1. Phase A & B Diagnosis (Existing `FF03` Heads, Zero Retraining)

Both `FF03` heads reproduced `FF03` on the shared extraction (`parity_max_acc_delta = 0.0` for `A1_reference`, `0.004167` — `1/240` rows — for `Query_swap_paired`).

### A. Evidence-Set Interference Ladder (`K = 1 -> 8`, mixed overlap + reversed distractors)

| View (`mean_tokens`) | `A1_reference` Acc (`SUP / CONT / UNK`) | `A1` `UNK` P / R / F1 | `Query_swap_paired` Acc (`SUP / CONT / UNK`) | `Query_swap` `UNK` P / R / F1 | `Query_swap` Exact Paired Preservation vs `K=1` |
| --- | --- | --- | --- | --- | --- |
| `ladder_active_k1` (`58.4`) | `92.8%` (`78.3 / 100 / 100`) | `.968 / 1.00 / .984` | `92.8%` (`78.3 / 100 / 100`) | `.952 / 1.00 / .976` | reference (`92.8%`) |
| `ladder_active_k2` (`65.4`) | `89.4%` (`75.0 / 100 / 93.3`) | `.933 / .933 / .933` | `90.0%` (`71.7 / 100 / 98.3`) | `.881 / .983 / .929` | `85.0%` (`pred_pres=87.2%`) |
| `ladder_active_k3` (`72.3`) | `83.3%` (`95.0 / 95.0 / 60.0`) | `.973 / .600 / .742` | **`92.2%`** (`93.3 / 96.7 / 86.7`) | `.963 / .867 / .912` | `85.6%` (`pred_pres=86.1%`) |
| `ladder_active_k5` (`86.2`) | **`55.0%`** (`95.0 / 68.3 / 1.7`) | `1.00 / .017 / .033` | **`53.3%`** (`100 / 48.3 / 11.7`) | `1.00 / .117 / .209` | `46.1%` (`pred_pres=46.1%`) |
| `ladder_active_k8` (`107.0`) | **`37.8%`** (`100 / 13.3 / 0.0`) | `.000 / .000 / .000` | **`33.3%`** (`100 / 0.0 / 0.0`) | `.000 / .000 / .000` | `26.1%` (`pred_pres=26.1%`) |
| `ladder_entrust_k1` (`64.4`) | `76.1%` (`31.7 / 100 / 96.7`) | — | **`91.7%`** (`76.7 / 98.3 / 100`) | — | reference (`91.7%`) |
| `ladder_entrust_k3` (`84.3`) | `81.7%` (`71.7 / 100 / 73.3`) | — | **`86.1%`** (`81.7 / 76.7 / 100`) | — | `80.6%` (`pred_pres=83.3%`) |
| `ladder_entrust_k5` (`104.2`) | `52.2%` (`80.0 / 61.7 / 15.0`) | — | `38.9%` (`95.0 / 3.3 / 18.3`) | — | `32.2%` (`pred_pres=33.9%`) |
| `ladder_entrust_k8` (`134.0`) | `38.9%` (`91.7 / 25.0 / 0.0`) | — | `33.9%` (`100 / 0.0 / 1.7`) | — | `26.1%` (`pred_pres=26.7%`) |

- **Sharp boundary at `K = 3` (`max` size seen in FF03 training):**
  - At `K = 3` (`active_k3`), `Query_swap_paired` beats `A1_reference` cleanly on complete families (`47/60` vs `32/60`, diff `+0.250`, 95% bootstrap CI `[0.1333, 0.3667]`).
  - Above `K = 3`, BOTH heads collapse into predicting **`SUPPORTED` everywhere**: at `K = 5` `Query_swap_paired` predicts `SUPPORTED` on `31/60` `CONTRADICTED` (`CONT->SUP`) and `52/60` `UNKNOWN` (`UNK->SUP`); at `K = 8` it predicts **`SUPPORTED` on `180/180` (`100%`)** of active rows (`0/60` `CONTRADICTED`, `0/60` `UNKNOWN`, `0/60` complete families across the ladder for both heads).

### B. Double Dissociation: Relational Overlap vs Token Length & Filler Controls

| Control View (`mean_tokens`) | What Changes vs `ladder_active_k1` (`58.4` tok) | `Query_swap_paired` Acc (`SUP / CONT / UNK`) | `A1_reference` Acc (`SUP / CONT / UNK`) | Exact Paired Preservation vs `k1` (`Query_swap`) |
| --- | --- | --- | --- | --- |
| `ov_unrelated_ub09_k5` (`58.4`) | `4` disjoint `HOLDS`, filtered by `UB-09` | `92.8%` (`78.3 / 100 / 100`) | `92.8%` (`78.3 / 100 / 100`) | **`92.8%`** (`pred_pres = 100.0%`) |
| `ov_subj_only_k5` (`86.2`) | `K=5` `HOLDS`, ONLY `subj` repeats | **`90.0%`** (`100 / 96.7 / 73.3`) | `70.0%` (`91.7 / 100 / 18.3`) | `82.8%` |
| `ov_obj_only_k5` (`86.1`) | `K=5` `HOLDS`, ONLY `item` repeats | **`95.0%`** (`85.0 / 100 / 100`) | `71.1%` (`71.7 / 100 / 41.7`) | **`91.1%`** (`pred_pres = 94.4%`) |
| `ladder_active_k5` (`86.2`) | `K=5` `HOLDS`, **BOTH** `subj` & `item` repeat (mixed) | **`53.3%`** (`100 / 48.3 / 11.7`) | **`55.0%`** (`95.0 / 68.3 / 1.7`) | **`46.1%`** |
| `filler_nonholds_k5` (`89.9`) | `K=1` `HOLDS` + `4` non-`HOLDS` sentences kept at input | `56.7%` (`15.0 / 100 / 55.0`) | `53.9%` (`11.7 / 100 / 50.0`) | `56.7%` |
| `filler_nonholds_k8` (`110.4`) | `K=1` `HOLDS` + `7` non-`HOLDS` sentences kept at input | `50.6%` (`6.7 / 100 / 45.0`) | `47.2%` (`3.3 / 100 / 38.3`) | `50.6%` |
| `ov_unrelated_raw_k5` (`101.7`) | `K=1` + `4` disjoint `HOLDS` **without** `UB-09` | `53.9%` (`8.3 / 100 / 53.3`) | `45.6%` (`5.0 / 100 / 31.7`) | `53.9%` |
| `filler_inv_k8` (`93.6`) | Strict `UB-09`: `K=1` `HOLDS` + `10` extra bystander names in inventory | `67.2%` (`73.3 / 100 / 28.3`) | `60.6%` (`76.7 / 100 / 5.0`) | `65.0%` |

1. **Why mixed `K=5` collapses while `subj_only` and `obj_only` survive (`90.0%` & `95.0%` vs `53.3%` at identical `86.2` tokens):** When only `subj` OR only `item` repeats across 5 `HOLDS` sentences, `Query_swap_paired` preserves `90–95%` accuracy. Collapse to `SUPPORTED` occurs **specifically when both `subj` and `item` participate in competing `HOLDS` sentences**, saturating a participant co-participation heuristic.
2. **Opposite failure mode under unfiltered / non-`HOLDS` length controls:** Unfiltered extra sentences (`filler_nonholds_k5/k8`, `ov_unrelated_raw_k5`) **never cause `UNK->SUP` (`0/60`)**; instead they crush `SUPPORTED` (`78.3% -> 15.0% -> 6.7%`) because `UB-09` removed all non-`HOLDS` sentences during training. Strict `UB-09` neutralizes unrelated `HOLDS` (`pred_preserved = 100%`). Meanwhile, `UB-09`-legal inventory padding (`filler_inv_k8`) preserves `SUPPORTED` (`73.3%`) and `CONTRADICTED` (`100%`) while dropping `UNKNOWN` (`100% -> 28.3%`, `43/60` `UNK->CONT`), separating completeness-list length effects from relational `HOLDS` competition.

### C. Meaning-Changing Expansions, Ordering, Query Swaps, `Q_first`, and Baselines (`FF04`)

- **Meaning-changing paired transitions ($\text{UNKNOWN} \to \text{SUPPORTED/CONTRADICTED}$):**
  - Low competition (`K=1 -> 2` / `K=1`): `Query_swap_paired` gets `80.0%` (`low_unk_to_sup`, `base_unk=100%`, `tgt=80%`) and `100.0%` (`low_unk_to_cont`); `A1_reference` gets `88.3%` and `100.0%`.
  - High competition (`K=4 -> 5` / `K=5`): exact paired transition drops to `56.7%` (`high_unk_to_sup`: `tgt=100%`, failed because `base_unk` fell under `K=4` overlap) and `53.3%` (`high_unk_to_cont`, `tgt=83.3%`); `A1_reference` drops to `18.3%` (`high_unk_to_sup`) and `18.3%` (`high_unk_to_cont`).
- **Statement ordering (`K=5`):** `order_anchor_first_k5` vs `order_anchor_last_k5`: `Query_swap_paired` scores `43.9%` vs `46.7%` (`A1`: `46.1%` vs `51.7%`) — collapse persists regardless of whether the decisive/reversed edge is first or last.
- **Query role swap & `Q_first`:** `swap_query_active` for `Query_swap_paired`: `100.0%` at `K=1`, `66.7%` at `K=3` (`30% SUP / 100% CONT / 70% UNK`; recall that at `K >= 3` `(item, subj)` is present in the distractor stream making `swap_query` `SUPPORTED`), and `swap_query_entrust`: `98.3%` (`K=1`) -> `65.0%` (`K=5`). `Q_first` out-of-format diagnostic fails (`33.9%` at `K=1`, `0% CONT`, `1.7% SUP`) because the readout relies on `E_first` geometry.
- **Baselines (`FF04`):** `symbolic_full_grammar` = `100.0%` (`0` parse failures across all views); `symbolic_train_only_02` = `100.0%` on active views, `0.0%` (`180/180` parse failures) on unseen `entrust` views; `tfidf_A1_reference` = `32.2%–35.0%` and `tfidf_Query_swap_paired` = `32.2%–35.6%`.

---

## 2. Phase C: Matched-Budget Interference-Paired Retraining (`540` rows, `12,291` params)

Because Phase A/B confirmed sharp mixed-overlap interference above `K = 3`, [run_04c.py](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-04/run_04c.py) tested a matched `540`-row (`180/180/180`, `270` active / `270` passive, `180` `FF02_TRAIN` families) `Interference_swap_paired` distribution containing multi-`K` (`1,3,5,8`) query swaps and mixed-overlap counterfactuals on the exact same frozen `[L14_conv@final ; L15_global@qspan]` linear probe:

| Arm (`540` train rows) | `ladder_active_k1` | `ladder_active_k3` | `ladder_active_k5` | `ladder_active_k8` | `ladder_entrust_k1` | `ladder_entrust_k5` | `filler_inv_k8` | `FF04` `act_k5` Fam | `FF04` `act_k1..k8` Fam | `FF03` Regression Fam | `FF02` Regression Fam |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `Query_swap_paired` | `92.8%` | `92.8%` | `52.2%` | `33.3%` | `91.7%` | `38.9%` | `67.2%` | `6/60` | `0/60` | **`49/80`** | **`46/80`** |
| `Interference_swap_paired` | **`98.3%`** | `87.8%` | **`74.4%`** | **`57.8%`** | **`67.2%`** (`SUP=5%`) | `56.1%` (`SUP=31.7%`) | **`85.6%`** | **`19/60`** | **`3/60`** | **`3/80`** | **`13/80`** |

- **What improved cleanly (`Interference_swap_paired` vs `Query_swap_paired`, paired family CIs on `60` families):**
  - `active_k5`: `19/60` vs `6/60` (`+21.7 pp`, 95% CI `[+10.0, +35.0]`; `CONT`: `45.0% -> 86.7%`, `UNK`: `11.7% -> 38.3%`).
  - `active_k1..k5` consistency: `13/60` vs `1/60` (`+20.0 pp`, CI `[+8.3, +31.7]`).
  - `active_k8`: `5/60` vs `0/60` (`+8.3 pp`, CI `[+1.7, +16.7]`; `CONT`: `0% -> 61.7%`, `UNK`: `0% -> 11.7%`, `UNK F1 = 0.209`).
  - `filler_inv_k8`: `67.2% -> 85.6%` (`UNK`: `28.3% -> 71.7%`); `low_unk_to_sup` paired change: `80.0% -> 98.3%`.
  - TF-IDF `Interference_swap_paired` control stays at chance (`31.7%–33.3%`).
- **Capacity & Transfer Trade-off (Why `04C` is NOT a clean replacement head):**
  - First, spending two-thirds of the `540`-row budget on `K >= 3` dense active/passive examples severely regressed unseen passive grammar transfer: **`FF03` dropped `49/80 -> 3/80` (`-57.5 pp`, CI `[-67.5, -46.25]`)**, **`FF02` dropped `46/80 -> 13/80` (`-41.2 pp`, CI `[-55.0, -27.5]`)**, `ladder_entrust_k1` `SUPPORTED` dropped `76.7% -> 5.0%`, and `ov_obj_only_k5` dropped `95.0% -> 77.8%` (`SUP`: `85.0% -> 48.3%`).
  - Second, even with direct `K=5, 8` counterfactual supervision in the exact `active_02` grammar, **`K=8` `UNKNOWN` recall only reached `11.7%` (`act_k8` `5/60`, `act_all_k1_to_k8` `3/60`)**.

---

## 3. Conclusion

`FF-LFM3-04` sharply maps the relational-competition boundary of the frozen `LFM3-1.7B-Base` `[L14_conv@final ; L15_global@qspan]` linear readout (`12,291` params, `UB-09` filtering):

1. **The `FF03` (`Query_swap_paired`) observer is genuinely tolerant of unilateral overlap (`90%` `subj_only`, `95%` `obj_only` at `K=5`), immune to `UB-09`-stripped unrelated `HOLDS` (`100%` invariance), and accurate up to `K <= 3` (`92.2%`, `47/60` families).**
2. **Its sharp failure boundary sits right above `K = 3` under mixed subject + object competition**, collapsing `K = 5 -> 8` (`53.3% -> 33.3%`, `100%` predicted `SUPPORTED` at `K=8`) while non-`HOLDS` filler causes the opposite failure (diluting `SUPPORTED` to `6.7%`).
3. **Matched-budget linear retraining (`Interference_swap_paired`, `540` rows) proves both partial headroom and a hard linear-capacity ceiling:** adding multi-`K` interference counterfactuals lifts `K=5` (`52.2% -> 74.4%`, `+21.7 pp` family gain) and `K=8` (`33.3% -> 57.8%`), yet still leaves `K=8` `UNKNOWN` at `11.7%` (`3/60` ladder families) while forfeiting unseen passive generalization (`FF03`: `49/80 -> 3/80`, `FF02`: `46/80 -> 13/80`). Breaking past this ceiling at `K >= 5` without losing zero-shot passive transfer now justifies testing a richer readout/surface (e.g., query-conditioned attention/gating over sentence-level representations or multi-layer readout) rather than re-slicing the same `540` training rows.
