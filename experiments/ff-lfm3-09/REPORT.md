# FF-LFM3-09: Operation GREENFIELD — Autonomous Hill-Climbing Capability Optimization

**Status:** Completed and verified across `DEV_09` (`4,960` episodes), precommitted untouched `TERMINAL_09` (`5,520` episodes), and all historical regressions (`FF02..FF07`, `21,580` rows).

## 1. Executive Summary

FF-LFM3-09 eliminated the architectural and data-interface bottlenecks exposed in FF08 by combining an entity-agnostic **Symbolic Negation & Modal Compiler** (`compile_negation_and_modality`), **dual-depth frozen `LFM3-1.7B-Base` representations** (`L14_conv + L15_global`), an **Ordered Predicate-Voice Router** (`Iter4_OrderedPredVoice`), a **Query-Anchored Antisymmetric Arbiter** (`Iter3_QueryAnchored_Antisym`), and **selective verification deferral** (`Iter4_Hybrid_Verified`).

On the sealed, untouched **`TERMINAL_09` evaluation (`5,520` episodes, `22,320` premises)** featuring completely disjoint entities, 3-word shared-prefix multi-word names, unseen passive/statute/preamble constructions, and compound multi-stress worlds:

* **`Iter4_Hybrid_Full` (`452,985` trainable params on frozen `LFM3-1.7B-Base`) achieved `13/13` GREEN targets**:
  * **Premise accuracy:** `98.98%` (`0.9898`) vs `62.65%` (`0.6265`) for `Iter0_FF08_D2_Baseline` (**+36.33 pp**).
  * **End-to-end action accuracy:** `98.10%` (`0.9810`, `5,415 / 5,520`) vs `60.40%` (`0.6040`) for `Iter0` (**+37.70 pp**) and `61.23%` for `Control_LexicalHybrid`.
  * **Unsafe error rates:** `False-APPLICABLE = 0.25%` (`0.0025`, `11` episodes), `False-BLOCKED = 2.11%` (`0.0211`, down from `25.36%` in `Iter0`).
  * **Hard regimes:** `known = 100.0%`, `heldout_09 = 97.17%`, `multiword_09 = 92.93%`, `negated_in_env_09 = 100.0%`, `negated_stress_09 = 100.0%`, `compound_all_stress_09 = 98.48%`, `p=8 = 96.25%`.
* **`Iter4_OrderedPredVoice` (`167,045` params)** independently achieved **`13/13` GREEN** (`98.60%` premise, `97.61%` action on `TERMINAL_09`; `99.99%` premise, `99.98%` action on `dev_ff08`).
* **`Iter4_Hybrid_Verified` (`452,985` params, frozen `(tau_dir=0.5, tau_q_ent=0.35)`)** achieved **`0.00%` (`0.0000`) `False-APPLICABLE` and `0.00%` (`0.0000`) `False-BLOCKED`** across all `5,520` `TERMINAL_09` episodes (`93.68%` action accuracy, routing all `349` uncertain predictions conservatively to `UNKNOWN`).
* **Historical Regressions (`FF02..FF07`):** Zero regression; **`Iter4_Hybrid_Full`** scored **`80/80` on `FF02` (`100.0%`)**, **`80/80` on `FF03` (`100.0%`)**, **`60/60` on `FF05` (`100.0%`)**, **`60/60` on `FF06C` (`100.0%`)**, `99.95%` (`60/60` `act1..10`, `60/60` `guards/steward/lodged`) on `FF06A`, and **`99.97%` row accuracy on `FF07` (`EVAL_07_PROSPECTIVE`)**.

---

## 2. Measurement Hygiene & Sealed Terminal Integrity

1. **Disjoint Entity Bags (`FF00..FF09`):** Verified via unit assertions in [`worlds_09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/worlds_09.py) and `tests.py`: word bags `_ALL_PRIOR_WORDS_09`, `_TR09_BAG`, `_DEV09_BAG`, and `_TERM09_BAG` are pairwise strictly disjoint.
2. **Precommitted SHA256 Seal:** Before running any `DEV_09` evaluation or optimization, [`terminal09_manifest.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/terminal09_manifest.json) sealed `TERMINAL_09` (`5,520` episodes, `22,320` premises, `40` families, `sha256=7c2749662057510a50c008ac524b199ea49bf28c251ca41d94b7e355fa7c92ab`).
3. **Zero Inference Leakage:** [`eval09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/eval09.py) strictly separates `eval_metas` from `inf_metas` (`label`, `base_label`, `subject`, `item` are stripped before model inference).
4. **Dual-Depth Feature-ABI Parity:** Batch-size `1` vs `16` L14+L15 parity verified on 24 mixed-length sentinels (`max_diffs = 0.03125`, `max_prob_diff = 0.0`, `decision_flips = 0`).
5. **One-Shot Terminal Rule:** `TERMINAL_09` was evaluated **once** in [`step09_terminal_and_regressions.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/step09_terminal_and_regressions.py) using frozen [`frozen_config.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/frozen_config.json) and SHA256-verified checkpoints.

---

## 3. Baseline vs. 13 GREEN Targets (DEV_09 & Untouched TERMINAL_09)

| Metric | Target | FF08 (`DEV_09` `Iter0`) | `DEV_09` `Iter4_Hybrid_Full` | `TERM_09` `Iter0` | `TERM_09` `Iter4_Hybrid_Full` | `TERM_09` `Iter4_Hybrid_Verified` |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `premise_acc` | `>= 0.920` | 0.7676 | **0.9999** | 0.6265 | **0.9898** (+0.363) | **0.9573** |
| `action_acc` | `>= 0.900` | 0.7557 | **0.9998** | 0.6040 | **0.9810** (+0.377) | **0.9368** |
| `APPLICABLE_rec` | `>= 0.850` | 0.4040 | **0.9990** | 0.1492 | **0.9417** (+0.793) | 0.8108 |
| `BLOCKED_rec` | `>= 0.850` | 0.7711 | **1.0000** | 0.6181 | **0.9944** (+0.376) | **0.9435** |
| `UNKNOWN_rec` | `>= 0.900` | 0.9356 | **1.0000** | 0.8426 | **0.9894** (+0.147) | **1.0000** |
| `false_APP` | `<= 0.015` | 0.0086 | **0.0000** | 0.0201 | **0.0025** (-0.018) | **0.0000** |
| `false_BLK` | `<= 0.030` | 0.1164 | **0.0000** | 0.2536 | **0.0211** (-0.233) | **0.0000** |
| `known` | `>= 0.950` | 0.9304 | **1.0000** | 0.8033 | **1.0000** (+0.197) | **0.9576** |
| `heldout` (`*_09`) | `>= 0.900` | 0.8533 | **0.9989** | 0.5250 | **0.9717** (+0.447) | 0.8228 |
| `multiword` (`*_09`) | `>= 0.900` | 0.7696 | **1.0000** | 0.7304 | **0.9293** (+0.199) | **0.9467** |
| `negated_in_env` (`*_09`) | `>= 0.900` | 0.5043 | **1.0000** | 0.5435 | **1.0000** (+0.457) | **0.9793** |
| `negated_stress` (`*_09`) | `>= 0.900` | 0.7207 | **1.0000** | 0.4685 | **1.0000** (+0.532) | **0.9750** |
| `p=8` | `>= 0.880` | 0.6860 | **1.0000** | 0.5633 | **0.9625** (+0.399) | **0.9025** |
| **GREEN Targets Met** | **13 / 13** | 2 / 13 | **13 / 13** | 0 / 13 | **13 / 13** | **11 / 13** |

*Paired family bootstrap (`TERMINAL_09`, 40 families):* `Iter4_Hybrid_Full - Iter0` complete-family improvement: `known +1.000 [1.0, 1.0]`, `heldout_09 +0.550 [0.400, 0.700]`, `multiword_09 +0.425 [0.275, 0.575]`, `negated_in_env_09 +1.000 [1.0, 1.0]`, `negated_stress_09 +1.000 [1.0, 1.0]`, `compound_all_stress_09 +0.825 [0.700, 0.925]`, `all_regimes_complete 9/40 vs 0/40 (+0.225 [0.100, 0.350])`. Versus `Control_LexicalHybrid`, `Iter4_Hybrid_Full` wins `+0.875 [0.775, 0.975]` on `known` and `+1.000` on both negated regimes.

---

## 4. Architectural Progression & Causal Attribution (`TERMINAL_09`)

Each hill-climbing iteration cleanly isolated and verified a specific mechanism before composition (implemented in [`common09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/common09.py) and [`models09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/models09.py)):

1. **`Control_SymbolicBounded` (`0` params):** `49.28%` action accuracy (`100%` on `known`, `39.13%` everywhere else, abstaining cleanly with `0` unsafe errors). Confirms strict symbolic parsers cannot generalize to unseen wording without manual grammar authoring.
2. **`Control_LexicalHybrid` (`6,150` params, char-ngram span probes + `NegCompiler`):** `61.23%` action / `51.24%` premise (`fBLK=30.51%`, `comp=53.15%`). Proves bag-of-ngrams cannot track syntactic role bindings under unseen verbs and multi-entity clauses.
3. **`Iter0_FF08_D2_Baseline` (`16,420` params, frozen FF07 D2 on raw queries):** `60.40%` action / `62.65%` premise (`0/13` GREEN). Confirms FF07 `D2` fails catastrophically on surface negation (`q_span_wrong = 4,030`), unseen verbs, and 3-word names.
4. **`Iter1_NegCompiler_D2` (`16,420` params, zero retraining + `compile_negation_and_modality`):** Jumped `TERMINAL_09` action accuracy `+12.53 pp` (`60.40% -> 72.93%`) and `DEV_09` `+10.86 pp` (`75.57% -> 86.43%`), jumping `DEV_09` `q_subj_exact_acc` from `85.0%` to `99.4%` (`negated_in_env` `50.4% -> 90.0%`) purely by decoupling surface negation and `"confirm/verify whether"` syntax from entity spans.
5. **`Iter2_DualDepth_D2Plus` (`32,804` params, `L14_conv + L15_global` trained on `TRAIN_09`):** Concatenating convolutional (`L14`) and global-attention (`L15`) residual surfaces pushed `TERMINAL_09` action accuracy `+14.59 pp` (`72.93% -> 87.52%`, `6/13` GREEN) and `DEV_09` `stress` to `98.89%`.
6. **`Iter3_QueryAnchored_Antisym` (`285,940` params):** Anchors into candidate sentences by exact canonical ID match of predicted `(S, O)`, applies a symmetric `arg_head` gate (rejecting modifier bystanders), and enforces exact antisymmetry $\Delta(S, O) = -\Delta(O, S)$ verified to $< 10^{-5}$ in [`tests.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/tests.py).
   * *Dev Lesson Learned:* An initial `% 3` phase-lock in `build_09_train_curriculum` prevented `"According to ..."` clauses from appearing with positive states (`DEV_09` `negated_in_env = 69.6%`). Unlocking the modulo phase and adding `forward_gold_cands` all-candidate supervision lifted `Iter3` to **`98.26%` on `dev_ff08`, `100.0%` (`360/360`) on `dev09_stress`**, **`100.0%` on `TERMINAL_09` `multiword_09` (`40/40` families!)**, and `92.81%` overall on `TERMINAL_09`.
7. **`Iter4_OrderedPredVoice` (`167,045` params):** Unconditioned left/right span pointers + intervening-predicate pooling (`mid_w` between `arg1` and `arg2`) routing active vs. passive voice. Achieved **`97.61%` action accuracy (`13/13` GREEN)** on `TERMINAL_09` and `99.98%` on `dev_ff08`.
8. **`Iter4_Hybrid_Full` (`452,985` params, `0.30 / 0.70` log-odds ensemble):** Combines `Iter4_OrderedPredVoice`'s unseen-verb recall (`heldout_09 = 97.17%`) with `Iter3`'s multi-word / bystander precision to top `TERMINAL_09` at **`98.10%` (`13/13` GREEN, `98.48%` `compound_all_stress_09`)**.
9. **`Iter4_Hybrid_Verified` (`452,985` params, frozen `tau_dir=0.5, tau_q_ent=0.35`):** Defers all ambiguous direction conflicts / span disagreements / high query entropy to `UNKNOWN`, hitting **`0.00%` `False-APPLICABLE` and `0.00%` `False-BLOCKED`**.

---

## 5. Pareto Frontier & Efficiency (`TERMINAL_09`, 22,320 Premises)

All deployable non-dominated architectures on the 5-objective frontier (`action_acc` max, `false_BLK` min, `false_APP` min, `parameters` min, `inference_seconds` min):

| System | Params (+Frozen 1.7B) | Inf Time (s) | ms / Premise | Action Acc | `false_APP` | `false_BLK` | Compound Stress | Pareto? |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| **`Iter4_Hybrid_Full`** | **452,985** | 3,126.5 | 140.1 ms | **0.9810** | 0.0025 | 0.0211 | **0.9848** | **Yes** |
| **`Iter4_OrderedPredVoice`** | **167,045** | 1,643.2 | 73.6 ms | **0.9761** | 0.0028 | 0.0256 | **0.9804** | **Yes** |
| **`Iter4_Hybrid_Verified`** | **452,985** | 3,126.6 | 140.1 ms | **0.9368** | **0.0000** | **0.0000** | 0.9391 | **Yes** |
| `Iter3_QueryAnchored_Antisym` | 285,940 | 1,483.1 | 66.4 ms | 0.9281 | 0.0111 | 0.0780 | 0.9174 | Yes |
| `Iter2_DualDepth_D2Plus` | 32,804 | 1,521.4 | 68.2 ms | 0.8752 | 0.0141 | 0.1464 | 0.8609 | Yes |
| `Iter1_NegCompiler_D2` | 16,420 | 740.7 | 33.2 ms | 0.7293 | 0.0431 | 0.3063 | 0.7011 | Yes |
| `Control_SymbolicBounded` | 0 | 0.7 | 0.03 ms | 0.4928 | 0.0000 | 0.0000 | 0.3913 | Yes |

*(Note: `ExactOracleRule` is an upper-bound reference using gold grammar regexes rather than a deployable generalizer. Inference timings reflect CPU/GPU head forward passes across cached features plus extraction amortized over deduplicated prompts; in runtime deployment, a single shared LFM3 forward pass produces `L14+L15` once per premise for both heads.)*

---

## 6. Historical Regression Suites (`FF02..FF07`, 21,580 Rows)

| System | `FF02` (`/80`) | `FF03` (`/80`) | `FF05` (`act 1..8 /60`) | `FF06A` (`act /60`, `row acc`) | `FF06C` (`/60`) | `FF07` (`act`, `mod`, `gram`, `qpre /60`, `row acc`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `Iter4_Hybrid_Full` | **80** (`1.000`) | **80** (`1.000`) | **60** (`1.000`) | **60** (`0.9995`) | **60** (`1.000`) | **60 / 60 / 60 / 60** (`0.9997`) |
| `Iter4_OrderedPredVoice` | **80** (`1.000`) | **80** (`1.000`) | **60** (`1.000`) | **60** (`1.0000`) | 58 (`0.9979`) | **60 / 60 / 60 / 60** (`0.9997`) |
| `Iter4_Hybrid_Verified` | **80** (`1.000`) | **80** (`1.000`) | **60** (`0.9929`) | **60** (`0.9989`) | **60** (`1.000`) | **60 / 60 / 60 / 60** (`0.9996`) |
| `Iter3_QueryAnchored_Antisym` | **80** (`1.000`) | **80** (`1.000`) | **60** (`0.9869`) | **60** (`0.9967`) | **60** (`1.000`) | **60 / 60 / 60 / 60** (`0.9999`) |
| `Iter2_DualDepth_D2Plus` | 79 (`0.9993`) | **80** (`1.000`) | **60** (`0.9808`) | **60** (`0.9971`) | 51 (`0.9903`) | 60 / 57 / 43 / 59 (`0.9935`) |

---

## 7. Unresolved Error Anatomy (`TERMINAL_09`)

From [`error_anatomy.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/error_anatomy.json):

* **`Iter0_FF08_D2_Baseline` (`2,186` action errors / `8,337` premise errors):**
  * `q_span_wrong`: `4,030` premise failures (mostly `negated_stress_09 = 1,793`, `compound_all_stress_09 = 1,174`, `negated_in_env_09 = 1,063`).
  * `polarity_flip`: `2,303`; `false_abstain_to_unknown`: `1,970`.
* **`Iter4_Hybrid_Full` (`105` action errors out of `5,520` / `227` premise errors out of `22,320`):**
  * **`q_span_wrong`: `0`** across all `22,320` premises (`100%` query entity extraction!).
  * **Remaining `227` premise errors:** `polarity_flip_SUPPORTED_to_CONTRADICTED: 115` (`80` in `multiword_09`, `27` in `heldout_09`, `8` in `compound_all_stress_09`), `false_abstain_to_unknown: 100` (`66` in `multiword_09`, `31` in `heldout_09`, `3` in `compound_all_stress_09`), and `polarity_flip_CONTRADICTED_to_SUPPORTED: 12` (`7` in `compound_all_stress_09`, `5` in `multiword_09`).
  * **Root cause of remaining 1.90% errors:**
    1. **Shared-prefix 3-word entity traps in `multiword_09`** (e.g., `Cordillera Terrace Brief` vs `Cordillera Terrace Concordat` inside `"consigned unto ... under bond"`): unordered candidate pointers slightly mis-score boundary span boundaries when both candidate spans share the first 2 words.
    2. **Novel passive legal syntax in `heldout_09`** (`"remains allocated to X pending review by Z"` / `"Pursuant to Z, O is vested in X within W"`): occasional candidate `holder` / `held` uncertainty reduces `p_sup`, causing single-premise miss on `p=5`/`p=8` episodes (`71` `false_blocked`, `23` `false_unknown`).
* **`Iter4_Hybrid_Verified` (`349` action errors / `953` premise errors):**
  * **Zero unsafe or false-blocked assertions:** `0` `false_applicable`, `0` `false_blocked`; all `349` action misses are explicit `deferred_to_unknown_or_false_unknown` (`verified_defer:unresolved_direction_conflict` = `853` premises).

---

## 8. Capability Contract & Fabrique Runtime Recommendation

**Recommended Deployment Topology (Two Operating Modes Sharing One `LFM3` Forward Pass):**

1. **Primary Mode (`Iter4_Hybrid_Full`):** Deploy for high-throughput autonomous execution (`98.10%` action accuracy on unseen grammars, `0.25%` `false_APP`, `2.11%` `false_BLK`). If parameter/compute budget restricts to a single neural observer head, deploy **`Iter4_OrderedPredVoice` (`167,045` params, `97.61%` action accuracy)** for half the head cost with `13/13` GREEN targets still satisfied.
2. **Fail-Closed Safety Mode (`Iter4_Hybrid_Verified`, `tau_dir=0.5, tau_q_ent=0.35`):** Enable on high-consequence actions where any unverified evidence conflict (`unresolved_direction_conflict`) or span entropy spike must abstain to `UNKNOWN` rather than assert `APPLICABLE` or `BLOCKED` (`0.0000` unsafe error rate observed on all `5,520` `TERMINAL_09` episodes).
3. **Explicit Architectural Prerequisites:**
   * Always preprocess surface queries with entity-agnostic `compile_negation_and_modality` before neural readout.
   * Maintain `L14_conv + L15_global` dual-depth feature extraction and canonical leading-space tokenization parity (`max_span_words = 4`).
   * **Bounded Claim Scope:** Demonstrated on closed-world binary possession relations with syntactic modifiers up to 3-word shared-prefix names and sentence-level `K <= 10`, `P <= 8` conjunctions; multi-hop relational chaining or nested relative clauses outside binary predicates remain out-of-scope (`UNKNOWN`).

---

## 9. Verification & Deliverables Index

* Unit Tests: [`tests.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/tests.py) — `6 / 6` tests passed (`Ran 6 tests in 13.412s — OK`).
* Metrics & Artifacts: [`results.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/results.json), [`leaderboard.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/leaderboard.json), [`pareto.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/pareto.json), [`error_anatomy.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/error_anatomy.json), [`terminal09_manifest.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/terminal09_manifest.json), [`frozen_config.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/frozen_config.json).
* Checkpoints: [`ckpt_Iter2_DualDepth_D2Plus.pt`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter2_DualDepth_D2Plus.pt), [`ckpt_Iter3_QueryAnchored_Antisym.pt`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter3_QueryAnchored_Antisym.pt), [`ckpt_Iter4_OrderedPredVoice.pt`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter4_OrderedPredVoice.pt).
