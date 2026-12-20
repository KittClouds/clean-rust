# FF-LFM3-00: Frozen Representation Exploration Log

Informal engineering sandbox exploring frozen `LiquidAI/LFM3-1.7B-Base` (`experiments/ff-lfm3-00/`) using the highest-leverage mutations from `FF-UB-01` through `FF-UB-53`. No Kammi Ledger contact, no sealed releases, and no edits to existing laboratory work.

---

## 1. Substrate & Extraction Setup (`extractor.py`, `common.py`)

- **Checkpoint:** `LiquidAI/LFM3-1.7B-Base` (`bfloat16`, `1,728,801,536` backbone parameters, `hidden_size=2048`, `num_hidden_layers=24`, `sliding_window=256`, `conv_L_cache=7`, `use_sandwich_norm=true`).
- **Layer schedule:** 13 `conv` layers (`L1, L2, L4, L6, L8, L10, L12, L14, L16, L18, L20, L22, L24`), 5 `sliding_attention` layers (`L5, L9, L13, L17, L21`), and 6 `full_attention` global layers (`L3, L7, L11, L15, L19, L23`).
- **Environment & compatibility shims:**
  - `transformers 5.17.0` vs LFM3 `5.12.1` config required a non-invasive in-memory config shim (`load_lfm3_config` in `extractor.py`) to set `_rope_type_labels`, ignore `partial_rotary_factor` during RoPE validation, remove scalar `rope_theta` injected at top level of nested `rope_parameters`, and restore `"conv"` entries in `layer_types` (which `PreTrainedConfig.validate_layer_type` remaps to `"linear_attention"` for custom code).
  - Triton JIT compilation (`tcc.exe`) fails inside the Windows sandbox (`WinError 623`), so `common.py` forces `is_triton_available() -> False` before loading the model, routing `Lfm3ShortConv` cleanly through native PyTorch/CUDA `nn.Conv1d` (`self._conv`).
- **Zero-padding exact-length extraction:** Inputs are grouped by exact token length (batch size 8 in `00A/00B/distance`, 16 in `00C/00D`) with `use_cache=False` and `attention_mask=None`.
  - Hook vs `output_hidden_states=True` max diff across all 7 captured checkpoints (`L06_conv, L07_global, L14_conv, L15_global, L22_conv, L23_global, final_norm`): **`0.0`** on all 7 checkpoints.
  - `batch=1` vs exact-length grouped batching in `bfloat16` (where `final_norm` activation magnitudes reach `23.875`) shows expected 1–2 `bfloat16`-ULP matmul drift (`cos = 0.9997–0.9999`, `max_abs = 0.0020` at `L06_conv` up to `0.1875`–`0.3438` at `final_norm`) with `~2.9x` faster extraction (`2.406s` vs `7.002s` for 64 prompts).
- **Hardware & memory:** RTX 3080 (12 GB), `7.65–7.80s` model load, peak CUDA allocation `3.29–3.73 GiB`.

---

## 2. Experiments 00A & 00B: Causal Order, Surface Selection, Role Binding & Diagnostic Probes

### Dataset & Baselines
- **Splits:** `TRAIN` = `180` independent families × 3 balanced core states (`SUPPORTED`, `CONTRADICTED`, `UNKNOWN`) = `540` cases (`NAMES_TRAIN`). `EVAL` = `60` disjoint families × 3 states = `180` `base` cases plus paired views (`swap_query`: 60, `reversed_premise_trap`: 60, `paraphrase`: 180, `unseen_names`: 180 from disjoint `NOVEL_NAMES`, `distractors`: 180, `negated_question`: 180, `negated_question_ub07`: 180). `SUPPORTED` completeness is balanced `50/50` (`90/180` TRAIN, `30/60` EVAL) so completeness cannot shortcut `SUPPORTED`.
- **Unique extracted texts:** `6,012` (out of `7,680` prompt entries); `42–124` tokens; `83.25s` extraction (`3.35 GiB` peak VRAM).
- **Linear probe budget:** `6,147` parameters (`3 × 2048 + 3`), CPU `float64` LBFGS (`C=1.0`), TRAIN-only z-score scaling.
- **Baselines (`EVAL`):**
  - `lexical_heuristic` (bag-of-words co-occurrence + completeness keyword): `base=66.7%`, `paraphrase=66.7%`, `unseen_names=66.7%`, `distractors=66.7%`, **`swap_query=0.0%`**, **`reversed_premise_trap=0.0%`**.
  - `tfidf_linear` (hashed 2,048-d word 1–2 + char 3–5): `base=56.7%`, `swap_query=45.0%`, `reversed_premise_trap=46.7%`, `paraphrase=33.3%`, `unseen_names=33.3%`, `distractors=33.3%`, `negated=31.1%` (`56.7%` with `UB-07`).

### Selected `00A/00B` Linear Probe Accuracies (`EVAL`)

| Interface | Layer | `base` (180) | `swap_query` (60) | `rev_premise` (60) | Paired all-3 (/60) | `paraphrase` (180) | `unseen_names` (180) | `distractors` (180) | `negated` raw → `+UB07` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `Q_first_final` | `final_norm` | 88.3% | 50.0% | 45.0% | 14/60 | 47.8% | 56.7% | 38.9% | 35.0% → 88.3% |
| `Q_first_final` | `L14_conv` | 98.3% | 60.0% | 75.0% | 27/60 | 57.8% | 92.8% | 36.7% | — |
| `Q_first_espan` | `L07_global` | 99.4% | 90.0% | **95.0%** | 52/60 | 38.9% | 80.0% | 33.3% | — |
| `Q_first_espan` | `final_norm` | 97.8% | 18.3% | 20.0% | 7/60 | 35.0% | 53.3% | 43.9% | 23.9% → 97.8% |
| `E_first_final` | `final_norm` | 95.0% | 61.7% | 68.3% | 31/60 | 60.0% | 82.2% | 72.2% | 50.0% → 95.0% |
| `E_first_qspan` (`UB-02`) | `L15_global` | 98.3% | 73.3% | 86.7% | 40/60 | **78.9%** | 97.8% | 61.7% | 40.6% → 98.3% |
| `E_first_qspan` (`UB-02`) | `final_norm` | 97.8% | 83.3% | 83.3% | 44/60 | 33.3% | 71.1% | 61.1% | 36.1% → 97.8% |
| `E_first_item_cond_qspan` (`UB-09`) | `L15_global` | **100.0%** | 81.7% | 81.7% | 45/60 | **93.3%** | 99.4% | **100.0%** | — |
| `E_first_role_anchored_final` (`UB-12`) | `L14_conv` | **100.0%** | **96.7%** | 93.3% | 55/60 | 58.9% | **100.0%** | 80.6% | — |
| `E_first_role_anchored_qspan` (`UB-12+02`) | `L07_global` | **100.0%** | 93.3% | 93.3% | **56/60** | 43.9% | **100.0%** | 92.8% | — |
| `E_first_role_anchored_qspan` (`UB-12+02`) | `final_norm` | **100.0%** | 73.3% | 88.3% | 44/60 | 33.9% | **100.0%** | 75.0% | 36.7% → **100.0%** |

### `UB-14/27` Diagnostic Probes (Fit on Disjoint `TRAIN`, Evaluated on `EVAL`)
- **Relational Direction (`A holds B` vs `B holds A`, `120` held-out pairs):**
  - `E_first_qspan`: `L06_conv=99.2%`, and **`100.0%` at every layer from `L07_global` through `final_norm`**.
  - `E_first_final`: `95.8%` (`L06_conv`), `100.0%` (`L07_global, L14_conv, L15_global`), `97.5%` (`L23_global, final_norm`).
  - `E_first_role_anchored`: **`100.0%` at all 7 checkpoints**.
- **Completeness Bit (`complete` vs `partial`):** `99.4–100.0%` on `base` across all layers, and `100.0%` on `paraphrase` at `L07_global` (`E_first_qspan`).

### Key Takeaways & Counterexamples (`00A/00B`)
1. **Causal order + pooling location beat head changes (`UB-02`):** In `Q_first_espan`, observation tokens already see the question and compute role-bound truth by `L07_global` (`99.4%` base, `95.0%` reversed premise), before deeper layers overwrite observation states with next-token features (`final_norm` drops to `18.3%` `swap_query`). Conversely, `E_first` (`Observation -> Question`) keeps the question tokens cleanly focused on querying the preceding observation (`E_first_qspan` hits `98.3%` base and `78.9%` paraphrase at `L15_global`).
2. **Middle layers (`L14_conv` / `L15_global`) carry much stronger semantic invariance than `final_norm`:** Moving from `L15_global` to `final_norm` drops `E_first_qspan` `paraphrase` from `78.9%` to `33.3%`, and `E_first_item_cond_qspan` `paraphrase` from `93.3%` to `36.7%`.
3. **Diagnostic vs operational gap (`UB-14/27`):** Even where `E_first_qspan@final_norm` fails 10/60 `swap_query` cases (e.g., `EVAL:F007:swap_query:0`, predicting `CONTRADICTED` instead of `UNKNOWN` when `"Leon holds Ezra."` is queried as `"Does Ezra hold Leon?"`), the linear direction probe decodes direction at **`100.0%`**.
4. **External logic (`UB-07`):** Direct negated questions fail (`23.9%–50.0%` across interfaces), while `UB-07` compilation + probability swap brings `negated_question` up to `100.0%` (`E_first_item_cond_qspan` and `E_first_role_anchored`).

---

## 3. LFM3-Specific Probe: Distance-Dependent Binding Across the 256-Token Sliding Window (`exp_distance.py`)

- **Setup:** Controlled non-interfering facility filler sentences inserted between the core observation and `Question` (`5,258` unique texts, `126.65s` extraction, `3.73 GiB` peak VRAM):
  - `Near` (0 fillers): median `63` tokens (`49–79`) to `Question` (`raw`); `68` (`role_anchored`).
  - `Mid` (8 fillers): median `181` tokens (`167–197`) — inside `sliding_window=256`, far beyond `conv_L_cache=7`.
  - `Far` (21 fillers): median `374` tokens (`360–390`) — **beyond `sliding_window=256`**, requiring global attention layers (`L3, L7, L11, L15, L19, L23`).

### `E_first_qspan` (`raw`) Across Distance Buckets

| Layer | Type | 3-Way ZS `Near` | 3-Way ZS `Mid` | 3-Way ZS `Far` | Dir ZS `Near` | Dir ZS `Mid` | Dir ZS `Far` | Dir Matched `Far` |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `L06_conv` | conv | 92.2% | 57.8% | 47.8% | 99.2% | 93.3% | 90.8% | 97.5% |
| `L07_global` | global | 98.9% | 82.2% | 66.7% | 100.0% | 97.5% | 70.0% | 100.0% |
| `L14_conv` | conv | 99.4% | **99.4%** | **97.2%** | 100.0% | 99.2% | 98.3% | 100.0% |
| `L15_global` | global | 98.3% | 97.8% | **97.2%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** |
| `L22_conv` | conv | 97.8% | 83.9% | 73.9% | 100.0% | 100.0% | 96.7% | 100.0% |
| `L23_global` | global | 97.8% | 68.9% | 67.2% | 100.0% | 95.0% | 88.3% | 99.2% |
| `final_norm` | norm | 97.8% | 63.3% | 60.0% | 100.0% | 100.0% | 99.2% | 99.2% |

- **Finding:** Crossing the 256-token sliding window exposes a sharp depth-dependent split. Early layers (`L06_conv`, `L07_global`) lose zero-shot transfer at `Far` (`47.8%` / `66.7%`), and `final_norm` also degrades zero-shot (`60.0%`, even though distance-matched `Far` stays `96.1%`, indicating sequence-position/length drift at the final norm). **`L14_conv` and `L15_global` remain nearly distance-invariant across 374 tokens (`97.2%` zero-shot 3-way and `100.0%` zero-shot direction at `L15_global`).**

---

## 4. Experiments 00C & 00D: Candidate Competition & Moving-Anchor Teaching (`exp_00c_00d.py`)

- **Splits & uniqueness:** `240` `TRAIN` families (non-anchor pool `{2..8, 10..16}`) and `60` `EVAL` families per anchor `{0, 9, 80, 17, 90}` (disjoint pool `{20..35}`). `12,028` unique `(premise, question)` strings extracted in `59.93s` (`3.29 GiB` peak VRAM). Each `(CONTINUE, STOP)` pair differs strictly in the single edited slot (`tests.py` verified).

### 00C: `UB-14/27` 5-Role Linear Diagnostic Probe (`EVAL` Held-out `Entity17` + `Entity90`)
- **`P_first` (`Premise -> Question`):** `L06_conv=91.1%`, `L07_global=97.4%`, `L14_conv=100.0%`, `L15_global=99.9%`, `L22_conv=99.9%`, `L23_global=99.8%`, `final_norm=99.9%`.
- **`Q_first` (`Question -> Premise`):** `L06_conv=98.2%`, `L07_global=97.1%`, `L14_conv=100.0%`, `L15_global=100.0%`, `L22_conv=100.0%`, `L23_global=99.8%`, **`final_norm=100.0%`**.

### 00D: Matched-Budget (`1,500` AdamW updates) `FIXED_ANCHOR` vs `MOVING_ANCHOR` (`mixed` $M=12$ and $M=24$)

| Layer | Order | Arch (params) | Arm | `Entity0` /60 | `Entity9` /60 | `Entity80` /60 | **`Entity17`** /60 (rank / decoy) | **`Entity90`** /60 (rank / decoy) | **`Entity17` $M=24$** /60 |
|---|---|---|---|---:|---:|---:|---:|---:|---:|
| `final_norm` | `Q_first` | `linear` (2,050) | `FIXED` | 42/60 | 0/60 | 0/60 | 0/60 (41.7% / 54) | 0/60 (53.3% / 58) | 0/60 |
| `final_norm` | `Q_first` | `linear` (2,050) | `MOVING` | 53/60 | 41/60 | 51/60 | **0/60** (**100.0%** / 0) | 53/60 (**100.0%** / 0) | **0/60** |
| `final_norm` | `Q_first` | `mlp` (131,202) | `FIXED` | **60/60** | 13/60 | 0/60 | 0/60 (75.0% / 37) | 0/60 (90.0% / 23) | 1/60 |
| `final_norm` | `Q_first` | `mlp` (131,202) | **`MOVING`** | **60/60** | **60/60** | **60/60** | **60/60** (**100.0%** / 0) | **60/60** (**100.0%** / 0) | **60/60** |
| `final_norm` | `P_first` | `mlp` (131,202) | `FIXED` | 60/60 | 23/60 | 17/60 | 18/60 (100.0% / 0) | 4/60 (75.0% / 0) | 14/60 |
| `final_norm` | `P_first` | `mlp` (131,202) | **`MOVING`** | 59/60 | 60/60 | 60/60 | **60/60** (100.0% / 0) | 59/60 (100.0% / 0) | **60/60** |
| `L15_global` | `Q_first` | `linear` (2,050) | `MOVING` | 58/60 | 34/60 | 37/60 | **55/60** (**100.0%** / 0) | 52/60 (**100.0%** / 0) | **49/60** |
| `L15_global` | `Q_first` | `mlp` (131,202) | **`MOVING`** | **60/60** | **60/60** | **60/60** | **60/60** (**100.0%** / 0) | **60/60** (**100.0%** / 0) | **60/60** |
| `L15_global` | `P_first` | `mlp` (131,202) | **`MOVING`** | **60/60** | **60/60** | **60/60** | **60/60** (**100.0%** / 0) | **60/60** (**100.0%** / 0) | **60/60** |

### Key Takeaways (`00C/00D`)
1. **`UB-48` reproduced on LFM3:** Training only on `Current = Entity0` (`FIXED_ANCHOR`) with `Q_first mlp` gets `60/60` on `Entity0` but collapses to `0/60` on held-out `Entity17` and `Entity90` (making `37` and `23` `Entity0` decoy errors). Balanced `MOVING_ANCHOR` teaching on the exact same `1,500`-step budget achieves **`60/60` on every single anchor (`Entity0, Entity9, Entity80, Entity17, Entity90`) and `60/60` at $M=24$**, with **`0` decoy selections and `0` historical regression**.
2. **`UB-40/50` ranking vs `STOP` threshold dissociation:** On `final_norm`, `Q_first linear MOVING_ANCHOR` scores **`100.0%` candidate ranking (`60/60`) and `0` decoy selections** on `Entity17`, yet scores **`0/60` paired** (`stop_acc = 0.0%`) because a global scalar `stop_bias` cannot cross anchor-dependent logit offsets on `"Entity17"` vs `"Entity90"` (`53/60`). Moving that exact `2,050`-param linear head down to **`L15_global`** jumps `Entity17` from `0/60` to **`55/60`** (`49/60` at $M=24$); upgrading to the 64-unit `mlp` achieves **`60/60` everywhere**.
3. **Why `Q_first` works in `00D` (unlike `00A`):** In `00C/00D` pointwise candidate scoring, the second half of the prompt is only a single candidate premise (`Premise: ...` vs `Question: ...`), so in `Q_first` the candidate premise attends back to the question at the final token, and in `P_first` the question attends back to the single premise. Both reach `60/60` at `L15_global` with `MOVING_ANCHOR mlp`.

---

## 5. Verification (`tests.py`)

`python experiments/ff-lfm3-00/tests.py`: **4/4 tests passed (`0.060s`)** — verified split disjointness across `00A/00B` and `00C/00D`, input-only signatures for `UB-07`/`UB-09`/`UB-12`, single-slot counterfactual differences in `build_menu_family`, model inspection invariants, and finite JSON artifacts.

## 6. Best Next Mutation

In `00A/00B`, `00D`, and the distance probe, **`L14_conv` and `L15_global` consistently outperformed `final_norm`** on paraphrase transfer (`93.3%` vs `36.7%`), long-range distance invariance beyond the 256-token sliding window (`97.2%` vs `60.0%`), and linear `STOP` calibration (`55/60` vs `0/60` on held-out `Entity17`).

**Next mutation to try:** Test an **L15-global multi-layer / residual-probe readout** (e.g., `L15_global` alone vs `[L15_global; L23_global]`) on **open-ended multi-sentence paraphrase + natural-language phrasing shifts** (`00B` paraphrase gap without `Entity` coordinate normalization) and **multi-hop rollout loops** built on the `00D` `L15_global MOVING_ANCHOR` selector.
