# Stage 0B.2A Append-Only Technical Reconciliation

- **Issuing Expedition:** `FPI-00-0B2B-I-INSTRUMENT-V01` (Gate 00) · **Science Lead:** Scientist 1 (`note_5bb2702e8ad048e0`)
- **Non-Overwrite Rule:** All original Stage `0B.2A` files under [`fpi-00-acquired-functionality-0b2-v01`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/SCIENTIST-HANDOFF.md) remain **byte-identical and untouched**. Zero Stage `0B.2A` confirmation re-runs and zero Stage `0B.1` checkpoint evaluations occurred during this reconciliation.

---

## 1. Actual Authoritative Feedback Deliveries & `P` Update Census

Re-auditing all `3,024` `DEV_CONFIRM_0B2A` worlds (`2,592` @ `T=64` + `432` @ `T=96` = `207,360` total events) from [`fpi_0b2a_env.py`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/scripts/fpi_0b2a_env.py) proves why `geometry_atlas[*]['ALL']['updates'] == 193,536` (`== 3,024 * 64` numerically):

- Across all `3,024` worlds, **`13,824` delayed terminal feedback items fall at `due_step >= T`** (withheld/unflushed at episode boundary per contract).
- Therefore **`total_deliverable_fb = 207,360 - 13,824 = 193,536`**, matching `anatomy['updates']` across ALL `5` axes individually to the exact integer (`exact_match = True`):

| Axis | Worlds (`T64` / `T96`) | Events | Generator `deliverable_fb` | `missed_terminal_fb` | Reported `anatomy['updates']` | Clip Hits (`W64 s0/s1`, `W32 s0/s1`) |
|---|---:|---:|---:|---:|---:|---|
| `A0_LEX_ONLY` | `576` (`576` / `0`) | `36,864` | `34,560` | `2,304` (`288 * 8`) | `34,560` | `11` / `0` \| `37` / `35` |
| `A1_GRAPH_STRUCT` | `576` (`576` / `0`) | `36,864` | `34,560` | `2,304` (`288 * 8`) | `34,560` | `103` / `2` \| `227` / `245` |
| `A2_EXPERIENCE_DIST` | `864` (`432` / `432`) | `69,120` | `65,664` | `3,456` (`432 * 8`) | `65,664` | `80` / `1` \| `432` / `260` |
| `A3_SCHED_FACTOR` | `432` (`432` / `0`) | `27,648` | `24,192` | `3,456` (`144*(4+8+12)`) | `24,192` | `23` / `0` \| `47` / `112` |
| `A4_CORR_FACTOR` | `576` (`576` / `0`) | `36,864` | `34,560` | `2,304` (`288 * 8`) | `34,560` | `3` / `0` \| `38` / `14` |
| **Total (`ALL`)** | **`3,024`** (`2,592` / `432`) | **`207,360`** | **`193,536`** | **`13,824`** | **`193,536`** | `220` (`0.114%`) / `3` (`0.002%`) \| `781` (`0.404%`) / `666` (`0.344%`) |

*(Note: `skipped = 0` across all `4` checkpoints.)*

---

## 2. Spectral Norm (`||P||_2`) vs Frobenius Norm (`||P||_F`) Aggregation Mismatch

Why did `DEVELOPMENTAL-GEOMETRY-ATLAS.md` report `||P||_2 > ||P||_F` (mathematically impossible for identical matrices)? Checking [`run_fpi_0b2a_experiment.py`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/scripts/run_fpi_0b2a_experiment.py#L542-L565):
- `spec_norm_end_mean` averaged end-of-episode blocks `P_{T-1}` (`3,024 * 2 = 6,048` final blocks at `t = T - 1`), e.g. `2.2316` (`W64_s0`).
- `frob_norm_mean` instead averaged `telem['P_norms_after']` over **all `193,536` step updates (`t = 0 .. T - 1`, growing from `P_0 = 0`)**, e.g. `2.0784` (`W64_s0`).

On the matched `t = T - 1` end-block population, using saved `mean_svals_16_end` (`s_1..s_{16}`), the true end-of-episode Frobenius norm strictly exceeds the spectral norm by Jensen's inequality (`sqrt(sum E[s_i]^2) <= E[||P_T||_F]`):

| Checkpoint | Reported End `||P_T||_2` (`6,048` blk) | Trajectory-Avg Step `||P_t||_F` (`193,536` upd) | True End `||P_T||_F` Lower Bound (`from mean s_i`) | Matched `||P_T||_F >= ||P_T||_2` Holds? |
|---|---:|---:|---:|---|
| `PlasticCTM_W64_s20261204` | `2.2316` | `2.0784` *(traj mean)* | `>= 2.5266` | **`True`** |
| `PlasticCTM_W64_s20261205` | `2.2241` | `1.9519` *(traj mean)* | `>= 2.4657` | **`True`** |
| `PlasticCTM_W32_s20261204` | `2.5999` | `2.2776` *(traj mean)* | `>= 2.9039` | **`True`** |
| `PlasticCTM_W32_s20261205` | `2.1997` | `2.1642` *(traj mean)* | `>= 2.5841` | **`True`** |

---

## 3. `CI-09b` Zero-State vs Acquired-State Freeze & Minor Typo Errata

- In [`fpi_0b2a_models.py`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/scripts/fpi_0b2a_models.py#L363-L407), `ctx_mask_mode="freeze_ctx*"` suppressed updates from `t = 0` while `P_blocks` started at `0.0`. Thus **`freeze_ctx0 == zero_ctx0` and `freeze_ctx1 == zero_ctx1`** were exact `t = 0` zero-state holds, **not** acquired-state mid-episode freezes (`P_t != 0`).
- **Two exact number corrections (recorded append-only):**
  1. In [`phase2_causal_interventions.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/TARGETED-CONTEXT-INFLUENCE-REPORT.md), `PlasticCTM_W64_s20261205 zero_ctx0` has exact `ctx1_mean_kl = 0.012822` (accurately reported in `TARGETED-CONTEXT-INFLUENCE-REPORT.md`; our prose summary in `NEGATIVE-DATA-LEDGER.md` & `STAGE-0B2A-DISPOSITION.json` cited `0.012798` from `0B.2A` summary text — reconciled to exact `0.012822`).
  2. In [`CAUSAL-PLASTICITY-TRANSFER-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/CAUSAL-PLASTICITY-TRANSFER-ATLAS.md#L26), `W32_s0` on `A2 vs CI-02b` was tabulated as `-0.0976` while [`phase3_geom_bootstraps.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/CAUSAL-PLASTICITY-TRANSFER-ATLAS.md#L30) gives **`-0.100522 [-0.164706, -0.040438]`** (flagged verbatim inside that report's own footnote).

---

## 4. Runtime `float32` vs `float64` Span Measurements & Row-Space Vacuity

Reconciling [`fpi_0b2a_models.py`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/scripts/fpi_0b2a_models.py#L436-L518):
- `eval_plastic_with_interventions` executed actual PyTorch `float32` runtime trajectories (`P_blocks`, `z_src`, `p_src`) and evaluated `SVD` in `float64` (`threshold > 1e-5` for ranks `rZ, rE, rP`; `> 1e-8` for orthonormal bases `Be, Bz`).
- **`E_mat` definition:** Holds target vectors `e_tgt = clip(2*tanh(w_e(onehot(y) - p_src)), E_MAX=4.0)`, NOT post-readout residual `e_res = e_tgt - Q z_t` (inductively `col(P_t) \subseteq col(P_{t-1}) + span(e_res) \subseteq span(E_{tgt,1..t})`).
- **Row-span vacuity:** In all `8/8` representative block checks, **`rank(Z) == 16`** (`full R^{16}` column dimension of `Z_mat` `[28..36, 16]`), so `out_row_span_rel <= 1.40e-15` is arithmetically automatic. Only **column span `rank(E) in {8..14} < 16`** is a strictly proper subspace (`rank(P) in {6..12} <= rank(E) < 16`), making `out_col_span_rel <= 1.42e-15` genuine algebraic verification.

---

## 5. Public-Twin Labels, Predictions, and `0.00` Forced Accuracy Explanation

Reproducing the `16`-pair Gate 00 Section 10 fixture with deterministic **`B8PublicBayesFilter` ONLY (zero neural checkpoints loaded)**:
- Steps `0..22` teach `base_lbl = pair_idx % 3` cleanly, while step `23` is unobserved with `due = 30` and step `24` evaluates unobserved divergence `y_A = (base_lbl + 1) % 3` vs `y_B = (base_lbl + 2) % 3`.
- Because `B8` (and any shared-history predictor) assigns `p(base_lbl) = 0.816816` (`[0.091592, 0.091592]` on the other two classes) identically across `twinA` and `twinB` (`max_prob_diff = 0.0`), its forced decision equals **`base_lbl`**, missing **both** `y_A` and `y_B` -> **`0.00` forced accuracy across all `32` worlds**!
- *Rule clarified:* Expected `0.50` paired Bayes accuracy applies **only** when priors place full mass over the two diverging candidate labels `{y_A, y_B}`. When a `3`-class task lets a history-following learner predict the stale `3rd` label `base_lbl`, `0.00` forced accuracy with `max_prob_diff = 0.0` shows prefix symmetry without implying chance optimal play on two balanced labels.

---

## 6. `A3`/`A4` Executed Conditions vs Design Text & `CI-09c` `216` World Count

- **`A3_SCHED_FACTOR` (`432` worlds):** Executed **`LAG{4,8,12} x SP{4,16,28}`** (`48` worlds each, matching [`STAGE-0B2A-FROZEN-TRANSFER-PROTOCOL.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2A-FROZEN-TRANSFER-PROTOCOL.md)), **not** `IMMEDIATE / DELAYED3` (misstated in the `SCIENTIST-HANDOFF.md` inventory bullet).
- **`A4_CORR_FACTOR` (`576` worlds):** Executed **`G4_BASE (144), HIGH_SWAP (144), HIGH_MISMATCH (144), MATCH_ONLY (144)`** (matching protocol), **not** `CORR_PERM_6_ONLY / SUBS_ALL12`.
- **`CI-09c` `216` worlds:** Used `wp64` within cluster `c00` (`252 - 36 A2_T96 = 216` `T=64` worlds), keeping fixed-length batching cleanly declared.

---

## 7. Failed Gate 00 Attempts, CPU Scope, and Minimum Host RAM

- Prior to `task-3007`'s clean Gate 00 pass (`118.734 CPU-s` + `1,054.969 CPU-s` Phases 1–3 = `1,173.703 / 2,400.0 CPU-s`), two development runs of `run_fpi_0b2a_gate00.py` failed during Step 4 before Phase 5 benchmarking:
  - [`task-2997.log`](file:///C:/Users/shuga/.gemini/antigravity/brain/8fb513c9-9c62-442a-b01f-5d96290af211/.system_generated/tasks/task-2997.log): `NameError: name 'RELATIONS' is not defined` (fixed by adding `RELATIONS` import).
  - [`task-3002.log`](file:///C:/Users/shuga/.gemini/antigravity/brain/8fb513c9-9c62-442a-b01f-5d96290af211/.system_generated/tasks/task-3002.log): `TypeError: Strings must be encoded before hashing` in `_mk_pair` (fixed by adding `.encode()`).
  - *Clarification:* `1,173.703 CPU-s` bills the complete passing Gate 00 + Gates 01–05 confirmation suite; failed Step-4 script invocations aborted early before writing timing files.
- **Host Available RAM Trajectory:** Minimum observed available host RAM during Stage `0B.2A` was **`6,501.85 MiB`** (at Gate 00), rising to `6,898.16 MiB` (Phase 1), `7,679.77 MiB` (Phase 2), `7,984.22 MiB` (Phase 3), and `7,984.23 MiB` (end) — well above `2,048 MiB`, with `end != minimum`.

---

## 8. Population Vocabulary Accounting (`338 / 56` vs `63 / 300`)

Auditing `fpi_0b2a_env.py` directly against [`FRESH-TRANSFER-POPULATION-MANIFEST.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FRESH-TRANSFER-POPULATION-MANIFEST.json):
- `collect_reserved_prior_words(REPO_ROOT)` (base `v02–v04` list) returns **`66`** words (close to early drafted `"63"`).
- `collect_all_prior_words_incl_0b1()` (unions base + `0A.3-T` + `0B.1` cluster lexicons & fresh words) returns **`338` prior reserved words excluded**.
- `generate_0b2a_lexicons(2, 12)` generates **`(2 + 12) * 4 = 56` fresh words** with `0` overlap against all `338`.
- Therefore **`338` excluded / `56` fresh** in the JSON manifest is authoritative ground truth; `"63 prior / 300 fresh"` in `STAGE-0B2A-EXECUTION-CONTRACT.md` & `SCIENTIST-HANDOFF.md` was a stale drafting string (resolved here without altering original Stage `0B.2A` files).
