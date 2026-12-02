# FF-LFM3-03: Query-Conditioned Sufficiency Report

**Backbone & Setup:** Frozen `LiquidAI/LFM3-1.7B-Base` (no weight updates), `UB-09` item-conditioned input filtering only (no `UB-12`), single-forward `E-first` prompt, dual-depth linear observer `[L14_conv@final ; L15_global@qspan]` (`4,096` dims, `12,291` parameters, CPU FP64 LBFGS `C=1.0`, `seed=20261117`).
**Runtime & Extraction (`run_03.py`):** `2,855` unique extracted prompts across `4,180` total rows in `35.78s` (`3.33 GB` peak CUDA VRAM). `3/3` unit tests pass (`tests.py`).

---

## 1. Stage 03A: Root-Cause Error Anatomy on FF-LFM3-02 (`A1`, `UB-09` only)

Running [step03a_error_anatomy.py](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-03/step03a_error_anatomy.py) reproduced [FF-LFM3-02](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-02/REPORT.md) with `0.0` accuracy delta (`dual_L14f_L15q`: `49/80` complete families; `single_L14f`: `43/80`; `single_L15q`: `27/80`) and isolated the failure mechanism cleanly:

| Condition (`80` total each) | `eval_active_swap_query` (`A1`) | `eval_unseen_passive_rev_ledger` (`A1`) |
| --- | --- | --- |
| `extra_holds=False` (`41` cases: `27` CONTRADICTED, `14` UNKNOWN) | `41/41` (`100.0%`) | `41/41` (`100.0%`) |
| `extra_holds=True` (`39` cases: `13` CONTRADICTED, `26` UNKNOWN) | `20/39` (`19` errors: `17` `UNK->SUP`, `2` `UNK->CONT`) | `29/39` (`10` errors: `10` `UNK->CONT`) |

- Every single failure on both views (`19/19` on `swap_query`, `10/10` on `rev_ledger`) occurs exclusively on `UNKNOWN` cases with `extra_holds=True` (`26` cases where `UB-09` retains `3` `HOLDS` sentences: `A holds B`, `A holds e2`, and `e4 holds B`). When `extra_holds=False`, `A1` scores `100%` (`41/41`) on both views.
- **Paired family bootstrap on FF-LFM3-02 (`A1`):**
  - `dual_L14f_L15q` (`49/80`) vs `single_L14f` (`43/80`): `diff = +0.075`, 95% CI `[-0.025, 0.175]` (`+only=12`, `-only=6`) — dual beats `single_L14f` cleanly against `single_L15q` (`49/80` vs `27/80`, `diff = +0.275`, CI `[0.1375, 0.4125]`), while `L14f_vs_dual` is not statistically separated at `n=80`.

---

## 2. Stage 03B / 03C: Three Matched Teaching Arms (`540` rows each, `270` active / `270` passive)

All three arms use the exact same `180` `FF02_TRAIN` entity families, the same frozen representation, and the same `C=1.0` linear readout, evaluated on `80` completely disjoint `FF03_EVAL` families (`FRESH03_EVAL_NAMES`) including the unseen passive construction `"Y is entrusted to X."` + `"Certified custody manifests list: ..."`, negated queries (`UB-07`), reversed-fact traps, and query swaps.

### Primary Dual-Depth Observer (`dual_L14f_L15q`, `12,291` params)

| Teaching Arm (`train_counts`) | `eval03_active_base` | `eval03_active_swap_query` | `eval03_active_rev_trap` | `eval03_unseen_entrust` | `eval03_unseen_entrust_neg_ub07` | `eval03_unseen_entrust_swap_query` | `eval03_unseen_entrust_rev_trap` | Combined Swap `UNKNOWN` R / P | Known-Truth Polarity Acc | `FF03` Complete Families | `FF02` Swap Query | `FF02` Complete Families |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `A1_reference` `[180,180,180]` | `99.6%` | `75.0%` | `87.5%` | `84.2%` | `84.2%` | `83.8%` | `93.8%` | `58.8%` / `100.0%` | `92.3%` | **`26/80`** | `76.2%` | **`49/80`** |
| `UNKNOWN_balanced` `[150,150,240]` | `99.6%` | `76.2%` | `92.5%` | `85.0%` | `85.0%` | `82.5%` | `95.0%` | `58.8%` / `100.0%` | `93.3%` | **`31/80`** | `77.5%` | **`44/80`** |
| `Query_swap_paired` `[180,180,180]` | `98.8%` | **`92.5%`** | **`97.5%`** | **`92.5%`** | **`92.5%`** | **`85.0%`** | **`96.2%`** | **`81.2%`** / `100.0%` | **`96.6%`** | **`49/80`** | **`90.0%`** | **`46/80`** |

- Across all `FF03` views (`1,040` rows per arm): `overall_accuracy` rises from `87.98%` (`A1_reference`) and `88.85%` (`UNKNOWN_balanced`) to **`94.04%`** (`Query_swap_paired`); overall `UNKNOWN` F1 rises from `0.8780` (`P=0.9586, R=0.8100`) and `0.8850` (`P=0.9646, R=0.8175`) to **`0.9339`** (`P=0.9704, R=0.9000`).
- Every arm hits `100.0%` train fit accuracy (`fit_seconds`: `0.26s`–`0.44s`).

### Paired Family-Level Bootstrap CIs (`n=80` families, `10,000` resamples)

| Comparison (`dual_L14f_L15q`) | Pass Counts | Diff (`a - b`) | 95% Bootstrap CI | Discordant (`+only` / `-only`) |
| --- | --- | --- | --- | --- |
| `FF03` full: `Query_swap_paired` vs `A1_reference` | `49/80` vs `26/80` | **`+0.2875`** | **`[0.1750, 0.4000]`** | `27` / `4` |
| `FF03` full: `Query_swap_paired` vs `UNKNOWN_balanced` | `49/80` vs `31/80` | **`+0.2250`** | **`[0.1125, 0.3375]`** | `22` / `4` |
| `FF03` full: `UNKNOWN_balanced` vs `A1_reference` | `31/80` vs `26/80` | `+0.0625` | `[0.0000, 0.1250]` | `6` / `1` |
| `FF02` regression: `Query_swap_paired` vs `A1_reference` | `46/80` vs `49/80` | `-0.0375` | `[-0.1500, 0.0750]` | `10` / `13` |
| `FF02` regression: `Query_swap_paired` vs `UNKNOWN_balanced` | `46/80` vs `44/80` | `+0.0250` | `[-0.0875, 0.1375]` | `12` / `10` |

### `FF02` Regression Breakdown (`dual_L14f_L15q`, `80` families)

| Arm | `eval_active_02` | `eval_taught_passive_02` | `eval_unseen_passive_custody` | `eval_unseen_passive_ledger` | `eval_unseen_passive_neg_ub07` | `eval_active_swap_query` | `eval_active_rev_trap` | `eval_unseen_passive_rev_custody` | `eval_unseen_passive_rev_ledger` | `FF02` Overall Acc |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `A1_reference` | `99.6%` | `97.9%` | `99.2%` | `98.8%` | `99.2%` | `76.2%` | `85.0%` | `100.0%` | `87.5%` | `96.45%` |
| `UNKNOWN_balanced` | `99.6%` | `96.7%` | `100.0%` | `97.1%` | `100.0%` | `77.5%` | `88.8%` | `98.8%` | `82.5%` | `96.18%` |
| `Query_swap_paired` | `99.2%` | `94.6%` | `98.8%` | `98.3%` | `98.8%` | **`90.0%`** | **`92.5%`** | `96.2%` | **`91.2%`** | **`96.78%`** |

---

## 3. Single-Depth Controls & Symbolic / TF-IDF Baselines (`FF03`)

| Model / Readout (`6,147` params for single-depth) | `Query_swap_paired` `FF03` Fam (`Overall`) | `Known-Truth Pol` | Combined Swap `UNK` R | `A1_reference` `FF03` Fam (`Overall`) |
| --- | --- | --- | --- | --- |
| `dual_L14f_L15q` | **`49/80`** (`94.04%`) | **`96.56%`** | `81.25%` | **`26/80`** (`87.98%`) |
| `single_L14f` (`L14_conv@final`) | `15/80` (`85.58%`) | `92.97%` | `52.50%` | `16/80` (`80.58%`) |
| `single_L15q` (`L15_global@qspan`) | `16/80` (`84.81%`) | `78.91%` | `87.50%` | `13/80` (`85.48%`) |

- Single-depth collapse pattern is sharp: on `Query_swap_paired`, `single_L14f` retains polarity (`92.97%`) and `eval03_active_base` (`100.0%`) but fails unseen `entrust` swaps/reversals (`47.5%` / `55.0%`), whereas `single_L15q` hits `97.5%` on unseen `entrust` swaps/reversals and `87.5%` combined swap recall but drops known-truth polarity to `78.91%` (`fam_full = 16/80`). Only `dual_L14f_L15q` combines both (`49/80`).
- **Baselines (`FF03`):**
  - `symbolic_full_grammar` (knows the unseen `"Y is entrusted to X."` construction): `80/80` (`100.0%`, `0` parse failures).
  - `symbolic_train_only_02` (trained vocabulary only): `80/80` on active views (`100%`), `0/80` complete families overall (`38.46%` overall acc, `640` parse failures across all four `entrust` views).
  - `tfidf_*` (2,048-dim char 3-5-gram linear probe): `0/80` complete families for all three arms (`38.08%` for `A1`, `38.17%` for `UNKNOWN_balanced`, `38.94%` for `Query_swap_paired`; `UNKNOWN` F1 `0.00`–`0.015`).

---

## 4. Conclusions & Next Step

1. **Counterfactual query-swap pairing (`Query_swap_paired`) beats both extra `UNKNOWN` volume (`UNKNOWN_balanced`) and `A1_reference` cleanly.** Adding extra dense-distractor `UNKNOWN` examples without paired swaps improved `FF03` complete families by only `+5/80` (`26 -> 31/80`, 95% CI `[0.00, 0.125]`), leaving combined swap `UNKNOWN` recall stuck at `58.8%`. Replacing `60` standard training families with counterfactual answer-changing / answer-preserving query swaps on the exact same `540`-row budget boosted `FF03` complete families to **`49/80`** (`+28.75%` vs `A1`, CI `[0.175, 0.400]`; `+22.5%` vs `UNKNOWN_balanced`, CI `[0.1125, 0.3375]`), pushed combined swap `UNKNOWN` recall to **`81.2%`** (`100%` precision), improved known-truth polarity (`92.3% -> 96.6%`) and unseen passive transfer (`eval03_unseen_entrust` `84.2% -> 92.5%`), and did so without regressing `FF02` (`46/80` vs `49/80`, CI `[-0.15, 0.075]`; `FF02` `eval_active_swap_query` actually rose `76.2% -> 90.0%`).
2. **Remaining gap (`49/80` on `FF03`, `46/80` on `FF02`)**: On `FF03`, `Query_swap_paired` still drops on `eval03_unseen_entrust_swap_query` (`85.0%`, vs `92.5%` on `eval03_active_swap_query`), with `combined_swap_unknown_recall = 81.2%` (`40` `UNKNOWN` false negatives across `FF03`: `27` predicted `SUPPORTED`, `13` `CONTRADICTED`). Also notice `single_L15q` already scores `97.5%` on `eval03_unseen_entrust_swap_query` (`87.5%` combined swap recall) at the cost of known-truth polarity (`78.9%`), whereas `single_L14f` fails unseen `entrust` swaps (`47.5%`) — so exploring lightweight non-`UB-12` readout fusion or additional passive-diversity counterfactuals without sacrificing `knownPol` (`96.6%`) is a natural next step if pushing past `49/80` is desired.
