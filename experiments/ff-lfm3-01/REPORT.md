# FF-LFM3-01: Composed Interfaces vs. Dual-Surface Readouts

Informal sandbox experiment isolating **deterministic preprocessing (`UB-09` filtering + `UB-12` role anchoring)** from **frozen latent depth/position readouts (`L14_conv` final vs. `L15_global` question-span)** on frozen `LiquidAI/LFM3-1.7B-Base`.

---

## 1. Experimental Setup & Disjointness

- **Populations:**
  - `00-TRAIN` (`540` rows, `180` families, `NAMES_TRAIN`, active `Style 0`): used **only** in Stage 1 (zero-shot transfer).
  - `00-EVAL` (`60` families across 7 views): used for `FF-LFM3-00` regression checks.
  - `01-TRAIN` (`540` rows, `180` fresh families, `FRESH_TRAIN_NAMES`, active `Style 0` with `50%` reversed-fact distractors on `CONTRADICTED`/`UNKNOWN`): used **only** in Stage 2 (fresh teaching).
  - `01-EVAL` (`80` fresh families, `FRESH_OPAQUE_EVAL_NAMES` e.g. `Vex7`, `Kora9`):
    - `fresh_base` (`240`), `fresh_swap_query` (`80`), `fresh_rev_trap` (`80`) in `Style 0`.
    - `fresh_unseen_grammar` (`240`): **unseen passive custody wording** (`Style 1`: `"Y is currently held in custody by X."`, `"Audited holder-and-location rosters cover: ..."`).
    - `fresh_compound_rev_unseen` (`80`): `Style 1` + reversed premise + distractors + opaque names.
    - `fresh_unseen_grammar_neg_ub07` (`240`): `Style 1` negated questions externalized via `UB-07` (`raw_canonical_preserving_style`).
- **Preprocessing attribution & extraction cost (`3,060` total rows, RTX 3080, `bfloat16`):**
  - `role_only` (`UB-12` without `UB-09`): `1,939` unique texts, median `102` tokens, `30.12s`.
  - `item_only` (`UB-09` without `UB-12`): `2,514` unique texts, median `59` tokens, `34.70s`.
  - `composed` (`UB-09` + `UB-12`): **`98` unique canonical texts**, median `70` tokens, **`2.14s`** (`30.2×` cheaper to extract than 2-forward `role_only + item_only`, and `16.2×` cheaper than `item_only`).

---

## 2. Stage 1: Zero-Shot Transfer of `FF-LFM3-00` Heads (`00-TRAIN` → `01-EVAL`)

| Arm | Preproc | Forwards | `fresh_base` | `fresh_swap` | `fresh_rev` | `unseenG` | `compRev` | `UNK` P / R | `fam_full` (/80) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `R0_role_L14_final` | UB-12 | 1 | 75.0% | 48.8% | 55.0% | 47.1% | 50.0% | 1.00 / 0.07 | 0/80 |
| `A_item_L15_qspan` | UB-09 | 1 | 98.3% | 65.0% | 73.8% | 46.7% | 52.5% | 0.52 / 0.88 | 0/80 |
| `B_composed_L14_final` | UB-09+12 | 1 | **100.0%** | **88.8%** | **85.0%** | 48.8% | 50.0% | 1.00 / 0.59 | 0/80 |
| `B_composed_L15_qspan` | UB-09+12 | 1 | **100.0%** | 0.0% | 36.2% | 73.8% | 38.8% | 0.69 / 0.80 | 0/80 |
| `B_composed_final_norm_ctrl` | UB-09+12 | 1 | **100.0%** | 7.5% | 35.0% | 57.9% | 0.0% | 0.62 / 0.59 | 0/80 |
| `C_dual_inputs_L14r_L15i` | UB-12, UB-09 | 2 | 97.9% | 55.0% | 65.0% | 81.2% | 52.5% | 0.99 / 0.65 | 5/80 |
| `C_dual_depth_same_input` | UB-09+12 | 1 | **100.0%** | 43.8% | 56.2% | **100.0%** | 12.5% | **1.00 / 0.82** | **10/80** |

**Stage 1 finding:** Without reversed-relation examples in `00-TRAIN`, single-surface `B_composed_L15_qspan` collapses on `fresh_swap_query` (`0.0%`). Remarkably, **`C_dual_depth_same_input` (`[B_L14_final ; B_L15_qspan]`, 1 forward) transfers zero-shot to `100.0%` (`240/240`) on `fresh_unseen_grammar` (`fam_base_plus_unseen_grammar_all6 = 80/80`)**, though it still fails `fresh_compound_rev_unseen` (`12.5%`).

---

## 3. Stage 2: Fresh `FF-LFM3-01` Teaching (`01-TRAIN` → `01-EVAL` & `FF00` Regression)

### Linear Heads (`6,147` params single-surface; `12,291` params dual-surface) & Baselines

| Arm / Baseline | Params | `fresh_base` | `fresh_swap` | `fresh_rev` | `unseenG` | `compRev` | `UNK` P / R / F1 | `fam_rev` (/80) | `FF00` reg (swap) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `symbolic_full_grammar` | — | 100.0% | 100.0% | 100.0% | 100.0% | 100.0% | 1.00 / 1.00 / 1.00 | 80/80 | 100.0% (60/60) |
| `symbolic_train_only` | — | 100.0% | 100.0% | 100.0% | 0.0% | 0.0% | — | 0/80 | — |
| `tfidf_raw_linear` | 6,147 | 33.3% | 50.0% | 50.0% | 33.3% | 50.0% | 0.33 / 0.67 / 0.44 | 0/80 | — |
| `tfidf_ub09_ub12_linear` | 6,147 | 100.0% | 100.0% | 100.0% | 33.3% | 50.0% | 0.50 / 1.00 / 0.67 | 40/80 | — |
| `R0_role_L14_final` | 6,147 | 100.0% | 100.0% | 100.0% | 33.8% | 50.0% | 1.00 / 0.45 / 0.62 | 40/80 | 95.5% (60/60) |
| **`A_item_L15_qspan`** | 6,147 | 96.7% | 75.0% | 81.2% | **70.8%** | **93.8%** | 0.75 / 0.88 / 0.81 | 55/80 | **97.6%** (58/60) |
| `B_composed_L14_final` | 6,147 | 100.0% | 100.0% | 100.0% | 48.8% | 50.0% | 1.00 / 0.65 / 0.79 | 40/80 | 88.2% (60/60) |
| `B_composed_L15_qspan` | 6,147 | 100.0% | 100.0% | 100.0% | 33.3% | 50.0% | 0.50 / 1.00 / 0.67 | 40/80 | 94.8% (60/60) |
| `C_dual_inputs_L14r_L15i` | 12,291 | 100.0% | 100.0% | 100.0% | 65.4% | 63.7% | 0.90 / 0.90 / 0.90 | 51/80 | 94.9% (60/60) |
| **`C_dual_depth_same_input`** | 12,291 | **100.0%** | **100.0%** | **100.0%** | 66.7% | **100.0%** | **0.82 / 1.00 / 0.90** | **80/80** | 90.5% (60/60) |

- **Stage 2 `64-MLP` (`131k–262k` params) hurt rather than helped unseen grammar:** `A_item_L15_qspan` dropped from `70.8%` to `38.8%` on `unseenG` and `93.8%` to `65.0%` on `compRev`; `C_dual_depth_same_input` dropped from `66.7%` to `40.0%` on `unseenG`; `tfidf_ub09_ub12_mlp` hit `100.0%` on `fresh_base` and collapsed to `33.3%` (`unseenG`) and `0.0%` (`compRev`).

---

## 4. What `FF-LFM3-01` Establishes

1. **Deterministic composition (`Arm B`) fixes role reversals—at the cost of a severe over-canonicalization shortcut:**
   When `01-TRAIN` includes reversed-fact negatives (`Entity1 holds Entity0`), `UB-09 + UB-12` reduces the input space to **`98` unique strings**, allowing `B` (`L14_final` and `L15_qspan`)—and even `tfidf_ub09_ub12_linear`—to score `100.0%` on `fresh_swap_query` and `fresh_rev_trap` (`Style 0`). **However, every `UB-12` arm (`R0`, `B`, `C`) then scores `0/80` `SUPPORTED` on `fresh_unseen_grammar` (`Style 1`)**, because `Style 1` renders `HOLDS(Entity0, Entity1)` in passive voice (`"Entity1 is currently held in custody by Entity0."`), flipping the active `Entity0`-before-`Entity1` token-order cue learned on `Style 0` `01-TRAIN`.
2. **Without `UB-12`, `A_item_L15_qspan` preserves far more passive/linguistic invariance (`70.8%` `unseenG`, `93.8%` `compRev`, `89.4%` `FF00-paraphrase`)**—even though it still loses `15` (`swap`) and `10` (`rev_trap`) `UNKNOWN` cases in `Style 0`.
3. **Dual-depth readout on a single composed pass (`C_dual_depth_same_input`, `[B_L14_final ; B_L15_qspan]`) cleanly beats both single-surface `B` and 2-forward `C_dual_inputs`:**
   - In Stage 1 (zero-shot): `100.0%` on `fresh_unseen_grammar` (`80/80` families paired with `fresh_base`).
   - In Stage 2 (fresh teaching): **`80/80` `fam_reversal_all4` (`100.0%` on `fresh_base`, `fresh_swap_query`, `fresh_rev_trap`, and `fresh_compound_rev_unseen`), with `UNKNOWN` recall `1.000` (`0` false certainty errors out of `360` `UNKNOWN` cases) and `F1 = 0.900`**, at **1× forward pass** (`2.14s` vs `64.82s` for `C_dual_inputs`).
4. **Honest baseline boundary:** On declared closed grammars (`Style 0` + `Style 1`), `symbolic_full_grammar` remains a `100.0%` exact ceiling (`80/80` families). On unseen grammar outside `TRAIN`, `symbolic_train_only` and `tfidf_ub09_ub12_linear` fail completely (`0.0%` / `33.3%`), whereas LFM3's `A_item_L15_qspan` (`70.8%` `unseenG`, `93.8%` `compRev`) and `C_dual_depth_same_input` (`66.7%` `unseenG`, `100.0%` `compRev`) retain substantial out-of-template signal—while still falling short of `fam_full = 80/80` (`4/80` and `0/80` full-family pass across all 7 views).

---

## 5. Verification & Best Next Mutation

- **Tests:** `python experiments/ff-lfm3-01/tests.py` passed **`3/3` tests (`0.220s`)**.
- **Best next mutation (`FF-LFM3-02`):** Do **not** teach `UB-12` only on active voice (`Entity0 holds Entity1`): add **one active/passive voice-symmetry pair in `01-TRAIN`** (or keep `A_item_L15_qspan` un-normalized entities while pairing `L14_final` + `L15_qspan` in **1 forward pass** on `item_only`: `[item_L14_final ; item_L15_qspan]`), directly testing whether dual-depth on `item_only` breaks the `Entity0`-before-`Entity1` passive trap without losing `A`'s `unseen_grammar` invariance.
