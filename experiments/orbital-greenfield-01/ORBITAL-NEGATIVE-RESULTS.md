# ORBITAL · Negative Results, Refutations, and Confounds

**Campaign:** `orbital-greenfield-01`  
**Rule:** Preserve every null result, regression, broken control, and structural boundary condition without softening or post-hoc threshold editing.

---

## 1. Historical Cone Rejection Mystery: Total Failure From Unconnected Graph Apex

- **Measured result ([`artifacts/historical_hopf_rescue.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/historical_hopf_rescue.json)):**
  - `h0` (`gemma300_q4`): `7,680` evaluated candidates (`384/query`), `7,644` rejected by the fixed `58°` aperture (`cos >= 0.5299`), leaving `36` aperture survivors — **all 36 rejected by height (`hops = u8::MAX > 5`) -> `0` hits**.
  - `h0_scale` (`gemma300_q4`): `10,752` evaluated (`384/query`), `10,748` rejected by `58°` aperture (`0.056%` of corpus vectors exceed `cos 58°`), leaving `4` aperture survivors — **all 4 height-rejected -> `0` hits**.
  - `jina_v5_nano_q4f16`: identically `0` hits (`7,643` aperture + `37` height on `h0`; `10,744` aperture + `8` height on `h0_scale`).
- **Discredited framing rejected:** Neither `3,104` survivors nor `24/28` zero-candidate queries occurred. `resolve_apex_ids(QueryVector)` always produced empty seeds, guaranteeing 100% height failure for every candidate surviving the `58°` gate.

## 2. Historical Scorer Ablation Harm: Removing Duplicated Context Alone Worsens Recall

- Removing duplicated context (`ablation_no_dup_context`) while leaving `fiber_kind_weight = 0.08` intact **drops `h0_scale` Gemma R@10 from `0.3681` to `0.1806`** (and Jina `0.4028` to `0.1875`), because uncompensated namespace bias (`Evidence`) overwhelms `anchor`-only similarity once the `(0.58 + 0.24 = 0.82)` cosine multiplier is shrunk to `0.58`. Only removing **both** duplicated context and spurious namespace bias restores exact sphere-cosine parity (`0.5833` Gemma, `0.5556` Jina).

## 3. Global Procrustes & Global Ridge Catastrophic Cross-Entity Collapse

- Evaluated solely within pre-filtered same-entity 9-role pools (`same9_h1`), `global_procrustes` and `global_ridge` look perfect on Gemma `eval_entity` (`1.0000`) and `eval_campaign` (`1.0000` / `0.9896`).
- On unconstrained **108-way full-split retrieval (`full_split_hit1`)**, where wrong entities with the right role compete cleanly:
  - `global_procrustes` collapses on Gemma to **`0.3854`** (`eval_entity`) and **`0.2292`** (`eval_campaign`), with target cosine collapsing to **`0.5500` / `0.4836`**.
  - `global_ridge` collapses to **`0.2812`** (`eval_entity`) and **`0.2500`** (`eval_campaign`).
- Fitting full `D x D` maps on small relational sets (`N = 24`) destroys uninvolved entity-identity geometry.

## 4. Naive `permuted_offset_null` Bug & 9-Way Pre-Filtered Permuted Entity Confound

- **Experimental bug caught during Pass 1:** `np.mean(Y[perm] - X, axis=0)` is invariant under permutation of `Y`, producing identical numbers to unpermuted `mean_offset` (`0.4167`).
- **Fixed fresh-refit permutation null confound:** Even after fixing `entity_permuted_null` to refit `V_k, J_k, theta` fresh on scrambled `(E_i -> E_{perm(i)})` entity pairs, `entity_permuted_null` still scores **`same9_h1 = 0.9375`** inside pre-filtered same-entity pools (because every target still carries the role signal!). Only full 108-way evaluation exposes the permutation collapse (**`full_h1 = 0.1458`**, `-82.3 pp` below true `local_hopf_auto`). Meanwhile `role_permuted_null` collapses cleanly on both (`0.0625` / `0.0521`).

## 5. `Local Orbit` Complete Failure on Unseen Phrasing Templates (`eval_template`) and Combined Unseen Entity+Template Splits

- On Gemma `eval_template` (`E00..E11` seen entities rendered with unseen phrasing template `t2`), **`local_hopf_auto` collapses from `1.0000` (`eval_entity`) to `0.0208` (`2.1%`)** (`local_procrustes_ctrl = 0.0208`, `local_ridge_ctrl = 0.0000`).
- Even worse, on `eval_template`, `global_procrustes` (`1.0000`) and `global_ridge` (`1.0000`) succeed **solely by memorizing the 12 entities shared with `train_dev`**.
- **Follow-up isolation ([`artifacts/observatory_followup.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/observatory_followup.json)):** When both **entities (`odd_ents`) AND phrasing template (`t2`)** are jointly held out (`mixed_template_unseen_t3_odd_entities`), **`local_hopf_k16`, `local_procrustes_k16`, AND `global_hopf` ALL score `0.0000` Hit@1** on both Gemma and Jina! Low-shot SVD difference subspaces (`n=12–24`) over 2 surface templates latch onto syntactic phrasing axes rather than template-invariant relational directions.

## 6. Model-Dependence Failure: Jina-v5-Nano Collapses Across Learned Orbital Operators

- Unlike Gemma-300M, `jina_v5_nano_q4f16` embeds the 9 roles of an entity tightly together (`mean_train_cos = 0.707–0.800` vs Gemma `0.628–0.751`) across higher effective rank (`erank_diff = 17.2–19.3` vs Gemma `14.8–16.7`).
- Consequences across all learned orbital mechanisms on Jina:
  - `local_hopf_auto`: `full_h1 = 0.2188` (`eval_entity`), `0.0833` (`eval_template`), `0.0521` (`eval_campaign`) — below `global_procrustes` (`0.2396 / 1.0000 / 0.1875`) and far below Gemma (`0.9688` / `0.9583`).
  - Shared multitask families (`engineering_positive`: `0.0000`, `opposing_evidence`: `0.0417`, `temporal_state`: `0.1250`).
  - **Bargmann Triangulation polarity inversion:** On `train_dev`, `mean(tr_im_sup) = +0.0145 < mean(tr_im_ref) = +0.0336` (`41.7%` train accuracy), flipping `sign_im = -1.0`, which causes **`8.33%` (2/24)** held-out accuracy (`mean_im_sup = +0.0861`, `mean_im_ref = -0.0056`), compared with `plain_cosine` (`75.00%`) and `matched_real_bilinear` (`83.33%`).

## 7. Multitask Shared-`J` Failure on Incompatible & Positive Non-Commuting Relations

- Forcing one shared subspace (`k=16`) and one shared skew structure `J` across incompatible oppositions (`sup`/`ref`) drops Gemma same-entity Hit@1 from **`1.0000` (separate local Hopf)** to **`0.5833`**, and across `{impl, spec, sup}` drops to **`0.6667`**. Only true inverse pairs (`early`/`late`) conserve `1.0000` with opposite angles (`+115.65°` vs `-115.01°`).

## 8. Unlearned Canonical Projective Similarity & Tree Synchronization Blindness

- **Unlearned `J_0` Projective Similarity on H0-SCALE:** Evaluating $\sqrt{(q\cdot d)^2 + ((J_0 q)\cdot d)^2}$ across the 24 answerable H0-SCALE queries achieves zero Recall@10 gain (`0.5833` Gemma, `0.5556` Jina) and **slightly lowers MRR@10** (`0.5747 -> 0.5546` Gemma, `0.5594 -> 0.5584` Jina) because `J_0` adds arbitrary orthogonal quadrature energy when no learned phase offset exists.
- **`M=16, L=10` Exact Certificate Failure:** Despite reaching `1.000` Top-10 recall inside `~69–70` union items, `per_dir_limit = 10` yields `exact_cert_rate = 0.0%` (`M=8, L=20` reaches `17.9%` Gemma / `25.0%` Jina) because Top-10 boundary thresholds `t_max / cos(pi/M)` require deeper `L` headroom above `K` to certify globally without scanning the remainder.
- **Tree Synchronization Blindness:** A 4-node spanning tree with a $\pi$-corrupted edge always reports `edge_consistency = 1.0000` while silently locking in **`1.079 rad` (Gemma) / `1.063 rad` (Jina)** phase error.
