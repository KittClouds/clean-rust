# FF-LFM3-09 Qualification Audit: Final Evidence Record

**Campaign:** `FF-LFM3-09` (`Operation GREENFIELD`)  
**Audit Date:** `2026-11-17T19:27:43Z`  
**Machine-Readable Record:** [qualification-audit.json](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/qualification-audit.json)  
**Final Disposition:** **Verified and qualified within the declared experimental envelope**

---

## 1. Verified Scientific Findings & Two-Axis Judgment

Independent audit of [`results.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/results.json), [`leaderboard.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/leaderboard.json), [`error_anatomy.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/error_anatomy.json), [`terminal09_manifest.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/terminal09_manifest.json), and [`frozen_config.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/frozen_config.json) establishes two separate conclusions:

1. **Discovery Value (Verified Scientific Achievement):**
   * Decoupling surface negation and epistemic framing via `compile_negation_and_modality` ([`common09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/common09.py)), pairing convolutional (`L14_conv`) + global (`L15_global`) frozen `LFM3-1.7B-Base` layers, and combining intervening-predicate voice routing (`Iter4_OrderedPredVoice`) with query-anchored exact-ID antisymmetry (`Iter3_QueryAnchored_Antisym`) produced a large, reproducible gain over frozen `FF08`, symbolic, and lexical baselines on completely disjoint entities and unseen wording (`TERMINAL_09`, `5,520` episodes / `22,320` premises).
   * End-to-end action accuracy rose **+37.70 pp** (`60.40% -> 98.10%` for `Iter4_Hybrid_Full`), premise accuracy rose **+36.33 pp** (`62.65% -> 98.98%`), query span extraction errors dropped from `4,030 / 22,320` (`Iter0`) to **`0 / 22,320`**, and zero regression occurred across all prior `FF02..FF07` benchmarks (`80/80` `FF02`, `80/80` `FF03`, `60/60` `FF05`, `60/60` `FF06C`, `99.95%` `FF06A`, `99.97%` `FF07`).
2. **Deployment Qualification (Scope-Bounded Engineering Readiness):**
   * Within the closed-world single-relation benchmark (`<= 3`-word names, `K <= 10` candidate facts, `P <= 8` premises, zero unmodeled ambiguity), `Iter4_Hybrid_Full` meets **9 / 13** of the original aspirational GREEN targets and **13 / 13** of the relaxed internal `eval09.py` thresholds.
   * For operational gating, `Iter4_Hybrid_Full` (`0.25%` false-`APPLICABLE`, `2.11%` false-`BLOCKED`, `92.93%` on `multiword_09`) does not yet clear `<= 0.1%` / `<= 1.0%` autonomous safety margins unassisted, whereas `Iter4_Hybrid_Verified` eliminates all `82` unsafe/wrong conclusive assertions observed on `TERMINAL_09` (`0 / 4,320` and `0 / 3,360`) by deferring `349 / 3,360` conclusive episodes (`10.39%`) to `UNKNOWN`.
   * The evidence qualifies `FF-LFM3-09` cleanly for a **read-only developer prototype and human-reviewed triage (`Fabrique Runtime 00`)**, not unsupervised high-consequence execution outside the tested grammar family.

---

## 2. Scorecard Reconciliation: Original Aspirational vs. Internal Thresholds

### Why Two Scorecards Exist
1. **Original Aspirational Targets (`step=1118`, `2026-11-17T12:54:54Z`):** The `Operation GREENFIELD` directive specified 13 stretch engineering targets (including `>= 97%` overall/multiword/held-out action accuracy, `false_APP <= 0.1%`, `false_BLK <= 1.0%`, `known >= 99%`).
2. **Internal `eval09.py` Thresholds (`step=1190`, `2026-11-17T13:07:07Z`):** At `13:03:35Z` context compaction truncated the raw table from `step=1118`; [`eval09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/eval09.py) then encoded a relaxed internal `GREEN_TARGETS_13` table **before any `DEV_09` or `TERMINAL_09` run existed**. No thresholds were tuned after observing terminal results, and [`REPORT.md`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/REPORT.md) stands uncorrected historically while both scorecards are reported side by side below.

### Side-by-Side Reconciliation (`TERMINAL_09`, 5,520 Episodes)

| Metric | Original Target | Internal `eval09.py` | `Iter0` (`D2` Raw) | `Control_LexHyb` | `Control_SymBnd` | `Iter4_Voice` (`167k`) | `Iter4_Full` (`453k`) | `Iter4_Verified` (`453k`) |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `premise_acc` | `>= 0.970` | `>= 0.920` | 0.6265 | 0.5124 | 0.3369 | **0.9860** | **0.9898** | 0.9573 *(I)* |
| `action_acc` | `>= 0.970` | `>= 0.900` | 0.6040 | 0.6123 | 0.4928 | **0.9761** | **0.9810** | 0.9368 *(I)* |
| `APPLICABLE_rec` | `>= 0.950` | `>= 0.850` | 0.1492 | 0.2167 | 0.1667 | 0.9267 *(I)* | 0.9417 *(I)* | 0.8108 *(-)* |
| `BLOCKED_rec` | `>= 0.970` | `>= 0.850` | 0.6181 | 0.6500 | 0.1667 | **0.9935** | **0.9944** | 0.9435 *(I)* |
| `UNKNOWN_rec` | `>= 0.980` | `>= 0.900` | 0.8426 | 0.7944 | **1.0000** | **0.9861** | **0.9894** | **1.0000** |
| `false_APP` | `<= 0.001` | `<= 0.015` | 0.0201 | 0.0326 | **0.0000** | 0.0028 *(I)* | 0.0025 *(I)* | **0.0000** |
| `false_BLK` | `<= 0.010` | `<= 0.030` | 0.2536 | 0.3051 | **0.0000** | 0.0256 *(I)* | 0.0211 *(I)* | **0.0000** |
| `known` | `>= 0.990` | `>= 0.950` | 0.8033 | 0.8717 | **1.0000** | **1.0000** | **1.0000** | 0.9576 *(I)* |
| `heldout_09` | `>= 0.970` | `>= 0.900` | 0.5250 | 0.6000 | 0.3913 | 0.9554 *(I)* | **0.9717** | 0.8228 *(-)* |
| `multiword_09` | `>= 0.970` | `>= 0.900` | 0.7304 | 0.6261 | 0.3913 | 0.9207 *(I)* | 0.9293 *(I)* | 0.9467 *(I)* |
| `negated_in_env_09` | `>= 0.950` | `>= 0.900` | 0.5435 | 0.5196 | 0.3913 | **1.0000** | **1.0000** | **0.9793** |
| `negated_stress_09` | `>= 0.950` | `>= 0.900` | 0.4685 | 0.5250 | 0.3913 | **1.0000** | **1.0000** | **0.9750** |
| `p=8` | `>= 0.950` | `>= 0.880` | 0.5633 | 0.5742 | 0.5000 | **0.9533** | **0.9625** | 0.9025 *(I)* |
| **Orig GREEN (`/13`)** | — | — | **0 / 13** | **0 / 13** | **4 / 13** | **8 / 13** | **9 / 13** | **5 / 13** |
| **Internal (`/13`)** | — | — | **0 / 13** | **0 / 13** | **4 / 13** | **13 / 13** | **13 / 13** | **11 / 13** |

*(Bold = passes Original Aspirational Target; `(I)` = misses Original Target but passes Internal `eval09.py` threshold; `(-)` = misses both. On `DEV_09` (`dev_ff08`), `Iter4_Hybrid_Full`, `Iter4_OrderedPredVoice`, and `Iter4_Hybrid_Verified` all hit `13 / 13` under BOTH scorecards; the `4` original misses on `Iter4_Hybrid_Full` reflect true out-of-distribution generalization gaps on unseen `TERMINAL_09` shared-prefix multiword & passive legal phrasings.)*

---

## 3. Terminal Evaluation Integrity Verdict

Reconstruction from the conversation transcript and filesystem metadata confirms clean separation between development optimization and terminal evaluation:

1. **Pre-Dev Manifest Creation & Byte-Identity Across Edits:**
   * `worlds_09.py` created at `12:58:58Z` (`step=1128`); deterministic self-test (`task-1135`) ran at `13:00:34Z`.
   * [`terminal09_manifest.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/terminal09_manifest.json) was created at `13:08:28Z` (`step=1196`) before any `DEV_09` run, recording `sha256=7c2749662057510a50c008ac524b199ea49bf28c251ca41d94b7e355fa7c92ab` (`5,520` episodes, `22,320` premises, `40` families).
   * After initial `DEV_09` evaluation (`task-1262`, ending `14:48:00Z`) revealed a `% 3` phase-lock in `TRAIN_09` on `DEV_09`, [`worlds_09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/worlds_09.py) was edited at `14:51:02Z` (`step=1283`) **solely inside `build_09_train_curriculum` (lines 473–534)**; `generate_09_terminal_episodes` remained untouched, and re-running `build_terminal_manifest(generate_09_terminal_episodes(40))` during this audit reproduced the exact `sha256=7c2749662057510a50c008ac524b199ea49bf28c251ca41d94b7e355fa7c92ab`.
2. **Pre-Terminal Access Audit:**
   * Before `16:04:03Z`, `generate_09_terminal_episodes` was called only by `task-1135` (`13:00:34Z`, oracle self-check), `task-1250` (`13:30:33Z`, 40-episode dry-check on `ExactOracleRule` and `SymbolicBoundedGrounder`), and `task-1254`/`task-1258` (`13:30:52Z`/`13:31:13Z`, 138-episode `ExactOracleRule` scorecard key check). Accordingly, `TERMINAL_09` is qualified accurately as **not used for learned-model selection, training, or threshold tuning** (rather than "never accessed in any capacity"), since **zero learned models, probes, or threshold selectors touched `TERMINAL_09` prior to freezing**.
3. **Checkpoint & Config Freeze Prior to Single Terminal Pass:**
   * All neural checkpoints were written cleanly at `15:03:51Z` (`ckpt_Iter2_DualDepth_D2Plus.pt`: `6d75a8b9...`, `ckpt_Iter3_QueryAnchored_Antisym.pt`: `33f89ba1...`, `ckpt_Iter4_OrderedPredVoice.pt`: `a4bc8300...`), and [`frozen_config.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/frozen_config.json) froze `(tau_dir=0.5, tau_q_ent=0.35)` and all three checkpoint hashes at `16:02:31Z`.
   * [`step09_terminal_and_regressions.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/step09_terminal_and_regressions.py) verified all four hashes at runtime and executed **one** terminal pass (`task-1329`, `16:04:03Z..18:53:03Z`).
4. **Deterministic Replay & Recorded Uncertainties:**
   * Audit replay (`task-1387`) of full family `FF09_TERM:F000` (`138` episodes / `558` premises) from frozen `.pt` weights + `frozen_config.json` under both `batch_size=1` and `batch_size=16` reproduced **`12/12` logged `F000` failure receipts** (`Iter4_Hybrid_Full` `act_acc = 0.9783`, `Iter4_Hybrid_Verified` `fAPP = 0.0, fBLK = 0.0`, identical state, entity spans, and envelope warnings). Continuous margins differed by `<= 0.0091` across batch compositions due to `LFM3-1.7B` `bfloat16` GEMM accumulation differences (within Feature-ABI parity bound `0.03125`).
   * *Uncertainties recorded honestly:* (a) Deterministic replay covered `1/40` families (`F000`) rather than re-running the full 11.4-minute extraction pass over all `20,067` unique prompts; (b) No separate git commit separated the `13:08:28Z` seal from the `14:51:02Z` train-only `worlds_09.py` edit, though transcript step diffs and invariant SHA256 establish non-tampering.

---

## 4. Recomputed Metrics, Confusion Matrices & Denominators (`TERMINAL_09`)

* **Ground-Truth Denominators:**
  * **Premises (`N = 22,320`):** `15,600 SUPPORTED`, `2,160 CONTRADICTED`, `4,560 UNKNOWN` (`Non-SUPPORTED` denom = `6,720`).
  * **Episodes (`N = 5,520`):** `1,200 APPLICABLE`, `2,160 BLOCKED`, `2,160 UNKNOWN` (`Conclusive` = `3,360`; `Non-APPLICABLE` = `4,320`; `Non-BLOCKED` = `3,360`).

| System | Action Confusion `[APP, BLK, UNK]` rows=gold, cols=pred | Premise Confusion `[SUP, CONT, UNK]` | `false_APP` (`num/4320`) | `false_BLK` (`num/3360`) | `APP` Rec (`/1200`) | `BLK` Rec (`/2160`) | `UNK` Rec (`/2160`) |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `Iter0_FF08_D2` | `[[179,512,509],[87,1335,738],[0,340,1820]]` | `[[8224,2031,5345],[290,1199,671],[0,0,4560]]` | `87` (`2.01%`) | `852` (`25.36%`) | 14.92% | 61.81% | 84.26% |
| `Control_SymBnd` | `[[200,0,1000],[0,360,1800],[0,0,2160]]` | `[[2600,0,13000],[0,360,1800],[0,0,4560]]` | `0` (`0.00%`) | `0` (`0.00%`) | 16.67% | 16.67% | 100.00% |
| `Control_LexHyb` | `[[260,581,359],[141,1404,615],[0,444,1716]]` | `[[5819,3085,6696],[694,1066,400],[0,8,4552]]` | `141` (`3.26%`) | `1,025` (`30.51%`) | 21.67% | 65.00% | 79.44% |
| `Iter4_Voice` | `[[1112,56,32],[12,2146,2],[0,30,2130]]` | `[[15301,146,153],[14,2146,0],[0,0,4560]]` | `12` (`0.28%`) | `86` (`2.56%`) | 92.67% | 99.35% | 98.61% |
| `Iter4_Hybrid_Full` | `[[1130,48,22],[11,2148,1],[0,23,2137]]` | `[[15385,115,100],[12,2148,0],[0,0,4560]]` | `11` (`0.25%`) | `71` (`2.11%`) | 94.17% | 99.44% | 98.94% |
| `Iter4_Verified` | `[[973,0,227],[0,2038,122],[0,0,2160]]` | `[[14769,0,831],[0,2038,122],[0,0,4560]]` | `0` (`0.00%`) | `0` (`0.00%`) | 81.08% | 94.35% | 100.00% |

### Audit of `Iter4_Hybrid_Verified` Deferrals & Zero-Error Bounds
* **Premise Deferrals (`853 / 22,320`):** Verification (`unresolved_direction_conflict`) fired on `853` non-`UNKNOWN` premises (`731` gold `SUPPORTED`, `122` gold `CONTRADICTED`), eliminating all `115` `SUP->CONT` and all `12` `CONT->SUP` polarity flips while keeping the `100` prior `SUP->UNK` abstentions (`831 + 122 = 953` premise-level `UNKNOWN` errors, `0 / 4,560` on gold `UNKNOWN`).
* **Action Deferrals (`349 / 5,520 = 6.32%` of total population; `10.39%` of conclusive episodes):** Eliminated all `11` `BLK->APP`, `48` `APP->BLK`, and `23` `UNK->BLK` errors from `Iter4_Hybrid_Full`, producing `227` `APP->UNK` and `122` `BLK->UNK`.
* **Selective Conclusive Coverage & Statistical Upper Bounds:** Asserted a conclusive decision (`APPLICABLE` or `BLOCKED`) on **`3,011 / 3,360` (`89.61%`)** true conclusive episodes with **`3,011 / 3,011` (`100.00%`) precision**. However, assuming i.i.d. Bernoulli trials across these fixed-grammar test sets (`n=4,320` non-`APPLICABLE`, `n=3,360` non-`BLOCKED`) yields nominal 95% one-sided Clopper-Pearson upper bounds of **`0.069%` on `false_APP`** and **`0.089%` on `false_BLK`** (`0.085%` / `0.110%` at `97.5%`). Because these assertions share **40 underlying experimental families** rather than representing 3,011 independent real-world trials, those nominal bounds **do not extrapolate independently** or guarantee zero future errors outside the tested generator envelope.

### Paired Family Bootstrap (`40` Families) & Latency Decomposition
* **Paired Bootstrap (`Iter4_Hybrid_Full - Iter0`):** `known +1.000 [1.000, 1.000]`, `negated_in_env_09 +1.000 [1.000, 1.000]`, `negated_stress_09 +1.000 [1.000, 1.000]`, `compound_all_stress_09 +0.825 [0.700, 0.925]`, `heldout_09 +0.550 [0.400, 0.700]`, `multiword_09 +0.425 [0.275, 0.575]`, `all_regimes_complete +0.225 [0.100, 0.350]` (`9/40` vs `0/40`).
* **Latency Breakdown (`22,320` premises):**
  1. `LFM3-1.7B-Base` dual-depth feature extraction: `683.6s` across `20,067` unique prompts (`30.63 ms / premise` amortized).
  2. Research harness `run_dual_inference` (CPU NumPy z-scoring, padding, string formatting): `66.45 ms / prem` (`Iter3`), `73.62 ms / prem` (`Iter4_OrderedPredVoice`).
  3. **Pure GPU Neural Readout Forward (`task-1370`, `88 x 256 = 22,528` premises):** `1.056s` (`0.0469 ms / prem`) for `Iter3` + `1.197s` (`0.0531 ms / prem`) for `Iter4_Voice` = **`0.1000 ms / prem` combined** (`>99.8%` of reported head time was unvectorized Python/NumPy setup overhead).

---

## 5. Capability Boundaries & Component Attribution

| Layer / Mechanism | What It Actually Does (Verified Role) | Failure When Removed / Replaced |
| :--- | :--- | :--- |
| **Symbolic Compiler** (`compile_negation_and_modality`) | Entity-agnostic regex stripping of negation & `"confirm/verify whether"` into affirmative query + `NOT`/`IDENTITY` flag. | Removing it drops frozen D2 `TERMINAL_09` accuracy `-12.53 pp` (`72.93% -> 60.40%`) and injects `4,030` `q_span_wrong` failures. |
| **Pretrained `LFM3` Surface** (`L14_conv + L15_global`) | Supplies contextual syntactic representations bridging unseen verbs/passives across disjoint names. | Replacing learned features with char-ngrams (`Control_LexicalHybrid`) drops terminal accuracy to `61.23%` (`30.51%` `false_BLK`). |
| **Canonical Exact Token IDs** (`eq_grid`, `inv_hits`) | Enforces exact string/token-ID equality between candidate arguments, query spans, and completeness inventory. | Eliminates entity-embedding similarity collapse on shared-prefix / digit-suffixed names (`q_subj/obj = 100%`). |
| **Learned Arbiter Heads** (`Iter4_Voice`, `Iter3_Antisym`) | Pools intervening predicate words (`Voice`) and enforces symmetric bystander filtering + antisymmetry (`Iter3`). | `Iter4_Voice` handles unseen `heldout_09` verbs best (`95.54%` vs `76.74%`); `Iter3` aces `multiword_09` (`100%`, `40/40` families). |
| **3-Valued Applicability Engine** (`decide_applicability`) | Deterministic Kleene conjunction: `BLOCKED` if any `CONTRADICTED`, `APPLICABLE` if all `SUPPORTED`, else `UNKNOWN`. | Exact rule logic; amplifies single-premise recall misses over `P=8` (`0.986^8 = 0.893` prior to family correlations). |

**Unvalidated Outside Envelope:** Multi-hop relational chains, nested relative clauses, non-enumerated inventories (`open-world` without closure statement), entity names `> 4` words, and arbitrary natural negation patterns absent from `compile_negation_and_modality` require fresh prospective qualification.

---

## 6. Recommendation for Read-Only Developer Prototype

For a **read-only developer prototype (`Fabrique Runtime 00`)**, deploy **`Iter4_Hybrid_Full` paired with `Iter4_Hybrid_Verified` selective deferral telemetry sharing a single `LFM3-1.7B-Base` (`L14+L15`) forward pass** (or **`Iter4_OrderedPredVoice` (`167,045` params)** if strict single-head budget is required):

* **Why this wins for read-only developer triage:** Running both lightweight heads atop one shared `LFM3` pass adds only **`0.047 ms / premise`** on GPU while unlocking both high recall (**`98.10%`** overall accuracy on `TERMINAL_09`) and an explicit **`CONSENSUS` / `CHECKED`** vs. **`DEFERRED_REVIEW`** initial status (reserving `VERIFIED` for claims that pass an external evidence-validation contract):
  * **`CONSENSUS` / `CHECKED` (`89.61%` of true conclusive episodes):** `Iter4_Hybrid_Verified` concurs -> `0 / 3,011` wrong conclusive assertions observed across `40` `TERMINAL_09` families.
  * **`DEFERRED_REVIEW` (`349 / 5,520` episodes):** Verification triggers (`unresolved_direction_conflict`, etc.) -> UI displays `UNKNOWN` + `Iter4_Hybrid_Full` best-guess hint + highlighted matched evidence sentence for 1-click developer inspection.

---

## 7. Handoff Summary for Fabrique Runtime 00 & Final Disposition

1. **Frozen Read-Only Runtime Artifacts to Consume:**
   * Extractor & ABI Contract: [`common09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/common09.py) (`L14_conv` + `L15_global`, `bfloat16` CUDA, canonical leading-space tokenizer, `max_span_words=4`, deterministic `bs=1` / fixed-batch recommended for strict margin invariance).
   * Preprocessor: `compile_negation_and_modality` ([`common09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/common09.py)).
   * Frozen Weights & Thresholds: [`ckpt_Iter4_OrderedPredVoice.pt`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter4_OrderedPredVoice.pt), [`ckpt_Iter3_QueryAnchored_Antisym.pt`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter3_QueryAnchored_Antisym.pt), and [`frozen_config.json`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/frozen_config.json) (`tau_dir=0.5`, `tau_q_ent=0.35`, `0.30 / 0.70` log-odds mix).
2. **Vectorize `_pack_dual_chunk` in Production:** Replacing Python NumPy z-score/padding loops in [`models09.py`](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/models09.py) with GPU tensor packing reduces readout latency from `~140 ms/prem` down toward **`0.10 ms/prem` + `~30.6 ms/prem` LFM3 extraction**.
3. **Engineering Closeout:** Do not extrapolate observed zero-error safety on `Iter4_Hybrid_Verified` to out-of-distribution prose without expanding compiler/entity validation suites.

**Final Disposition:** **Verified and qualified within the declared experimental envelope** — FF-LFM3-09 (`Operation GREENFIELD`) is formally closed.
