# FF-LFM3-02: Canonicalization, Teaching Symmetry, and Cross-Depth Accessibility

Isolated experiment in `experiments/ff-lfm3-02/` testing whether `FF-LFM3-01`'s passive-grammar failure came from information destruction (`UB-12`) or active-only teaching shortcuts, and whether dual-depth `[L14_final ; L15_qspan]` beats matched-width single-depth controls.

---

## 1. Step 1 Collision Audit (`step1_collision_audit.py` + `FF-LFM3-02` Splits)

- **FF-LFM3-01 inputs (`3,060` rows, `collision_audit.json`):**
  - `role_only` (`UB-12` without `UB-09`): `1,939` unique prompts, **`0` target collisions**, **`0` completeness collisions**.
  - `item_only` (`UB-09` without `UB-12`): `2,514` unique prompts, **`0` target collisions**, **`0` completeness collisions**; `0.0%` exact `01-EVAL` overlap with `01-TRAIN`.
  - `composed` (`UB-09 + UB-12`): **`98` unique prompts** (`00-TRAIN`: `20`, `01-TRAIN`: `34`), **`0` target collisions**, **`0` completeness collisions**. Under `composed`, `100.0%` (`240/240`) of `01-EVAL fresh_base` and `100.0%` (`80/80`) of `fresh_rev_trap` matched `01-TRAIN` verbatim, whereas `0.0%` of `fresh_unseen_grammar` (`Style 1`) matched.
- **FF-LFM3-02 splits (`results_02.json`):**
  - `TRAIN_ACTIVE` (`540` rows, `180` families): `540` unique (`ub09_only`) vs `34` unique (`ub09_ub12`).
  - `TRAIN_BALANCED` (`540` rows, same `180` families, orthogonal 50/50 active/passive): `540` unique (`ub09_only`) vs `66` unique (`ub09_ub12`).
  - `EVAL_02` (`1,520` rows across `80` disjoint families, opaque names): `1,280` unique (`ub09_only`) vs `126` unique (`ub09_ub12`), **`0` target collisions** in both modes.
- **Extraction throughput vs. caching (`RTX 3080`, `bfloat16`, batch=8 exact-length):**
  - `ub09_only`: `40.30s` total for `2,804` unique texts (`14.37 ms / unique text`, median `62` tokens, `3.33 GiB` peak VRAM).
  - `ub09_ub12`: `3.48s` total for `164` unique texts (**`21.20 ms / unique text`**, median `70` tokens, `3.31 GiB` peak VRAM). `ub09_ub12` is slower per unique forward (`EntityN` adds subword tokens); its wall-clock speedup is purely deduplication caching over repeated canonical strings.

---

## 2. 2×2 Factorial Results: `dual_L14f_L15q` (`4,096`-d, `12,291` params)

| Condition | `act` | `tPas` | `unCust` | `unLedg` | `swap` | `actRev` | `custRev` | `ledgRev` | `knownPol` | `UNK` P / R / F1 | `fam_unseen` (/80) | `fam_rev` (/80) | `fam_full` (/80) | `FF00` reg (swap) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`A0` (`UB-09`, active)** | 100.0% | 77.5% | 71.2% | 83.3% | 92.5% | 93.8% | 82.5% | 65.0% | 76.0% | 0.83 / 0.90 / 0.86 | 12/80 | 47/80 | 0/80 | 88.7% (60/60) |
| **`A1` (`UB-09`, balanced)** | 99.6% | 97.9% | **99.2%** | **98.8%** | 76.2% | 85.0% | **100.0%** | **87.5%** | 99.0% | **0.99 / 0.92 / 0.95** | **75/80** | **57/80** | **49/80** | **92.8%** (59/60) |
| **`B0` (`UB-09+12`, active)** | 100.0% | 79.2% | 52.5% | 57.9% | 100.0% | 100.0% | 95.0% | 50.0% | 63.7% | 0.70 / 0.87 / 0.78 | 0/80 | 36/80 | 0/80 | 90.3% (60/60) |
| **`B1` (`UB-09+12`, balanced)** | 100.0% | 100.0% | 100.0% | **66.7%** | 100.0% | 100.0% | 88.8% | 50.0% | **99.7%** | 1.00 / **0.78** / 0.87 | **0/80** | 37/80 | **0/80** | 90.9% (60/60) |

---

## 3. Single-Depth & Matched-Width (`4,096`-d) Controls on `A1` (`UB-09`, balanced)

| Readout (`A1_ub09_balanced`) | Params | `act` | `tPas` | `unCust` | `unLedg` | `custRev` | `fam_unseen` (/80) | `fam_rev` (/80) | `fam_full` (/80) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`dual_L14f_L15q`** (`[L14_final; L15_qspan]`) | 12,291 | **99.6%** | 97.9% | **99.2%** | 98.8% | **100.0%** | **75/80** | **57/80** | **49/80** |
| `single_L14f` | 6,147 | 99.2% | **99.2%** | 98.8% | 97.5% | 93.8% | 72/80 | 46/80 | 43/80 |
| `single_L15q` | 6,147 | 96.2% | 91.7% | 95.8% | **99.2%** | 97.5% | 69/80 | 46/80 | 27/80 |
| `ctrl_same_depth_L15f_L15q` (matched width) | 12,291 | 98.3% | 97.9% | 96.2% | 96.7% | 96.2% | 66/80 | 46/80 | 38/80 |
| `ctrl_same_pos_L14q_L15q` (matched width) | 12,291 | 97.9% | 92.1% | 98.3% | **99.2%** | 96.2% | 74/80 | 48/80 | 34/80 |
| `ctrl_final_norm_q` | 6,147 | 72.1% | 75.0% | 42.5% | 58.3% | 47.5% | 0/80 | 0/80 | 0/80 |

---

## 4. Symbolic & TF-IDF Baselines

- `symbolic_full_grammar`: `100.0%` across all views (`80/80` `fam_full`).
- `symbolic_train_active_only` / `symbolic_train_balanced`: `100.0%` on taught templates, **`0.0%` (`PARSE_FAILURE`) on all unseen passive views (`0/80` `fam_full`)**.
- `tfidf_A1_ub09_balanced`: `36.2%` `act`, `34.2%` `unCust`, `33.8%` `unLedg`, `0/80` `fam_full`.
- `tfidf_B1_composed_balanced`: `100.0%` `act` & `tPas`, **`33.3%` `unCust` & `unLedg`, `0.0%` `custRev`, `0/80` `fam_full`**.

---

## 5. Conclusions & Decision

1. **Outcome 2 confirmed (`UB-09` beats `UB-09 + UB-12` on unseen grammar):** Although `UB-12` causes zero label collisions, collapsing `540` training rows to `66` canonical strings still prevents `B1` from generalizing evidence sufficiency to a second held-out passive grammar: `B1` solves polarity (`99.7%` `knownPol`, `80/80` `SUPPORTED`, `80/80` `CONTRADICTED` on `unLedg`), yet scores **`0/80` `UNKNOWN` on `unLedg` and `0/40` `UNKNOWN` on `ledgRev`** (`fam_unseen = 0/80`, `fam_full = 0/80`). Removing `UB-12` (`A1`, `UB-09` only with `540/540` unique natural-token prompts) reaches **`99.2%` `unCust`, `98.8%` `unLedg`, `75/80` `fam_unseen`, `0.99 / 0.92` `UNKNOWN` P/R, and `49/80` `fam_full`**.
2. **Outcome 3 confirmed (Cross-depth + cross-position complementarity is real, not feature width):** Under `A1`, `dual_L14f_L15q` (`49/80` `fam_full`, `57/80` `fam_rev`) outperforms both `2,048`-d single-depth heads (`43/80`, `27/80`) and both `4,096`-d matched-width controls (`38/80` same-depth `L15f_L15q`, `34/80` same-position `L14q_L15q`).
3. **Decision:** Drop `UB-12` canonicalization for general multi-grammar phrasing (`UB-09` only + balanced active/passive teaching is strictly stronger on unseen wording) and retain the **single-forward dual-depth `[L14_final ; L15_qspan]`** architecture. The remaining residual in `A1` (`49/80` → `80/80`) is concentrated in `eval_active_swap_query` (`76.2%`, `19/40` `UNKNOWN` errors) and `eval_unseen_passive_rev_ledger` (`87.5%`, `10/40` `UNKNOWN` errors), where query-reversed `UNKNOWN` sufficiency lags polarity (`99.0%`).

## 6. Verification

- `python experiments/ff-lfm3-02/tests.py`: **3/3 tests passed (`0.184s`)**.
