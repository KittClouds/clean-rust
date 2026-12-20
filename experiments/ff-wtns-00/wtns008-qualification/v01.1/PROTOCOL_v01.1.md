# WTNS-008 Fresh-Source Qualification Protocol (v01.1)

**Protocol ID:** `WTNS-008-QUAL-v01.1`  
**Supersedes (while preserving byte-exact):** `WTNS-008-QUAL-v01` (`../PROTOCOL.md`, SHA-256 `e246779ae6ef2e167408ebf6a641c55273a9e8248f6b53b2786f005789e2bc14`)  
**Readiness Status:**  
`WTNS_008_QUAL_V01_1_SEALED`  
`OWNER_FRESH_SOURCE_GO_PENDING`  
`COMBINED_CANDIDATE_IMMUTABLE`  
`AUTHORITY_STATE_3_ONLY`

> **Hard Hold Notice:** Zero fresh sources have been selected, inspected, or opened. Execution is strictly gated on explicit Owner `GO` against `protocol_commitment_v01.1.json`. After Owner `GO`, execute **exactly one** sealed qualification run. `PASS` requires every mandatory gate; `FAIL` requires preservation and closure without retuning. No production promotion, live custody contact, operational keys, State 4/5 authorization, or automatic successor experiment is permitted under either outcome.

---

## 1. Immutable Frozen Identities (Verified Before Every Run)

No frozen artifact or parent lineage may be modified. Every qualification run MUST load the candidate ONLY from `D:\wtns008\v01-freeze\source.zip` and verify all SHA-256 pins below before reading any packet:

| Role | Artifact | Exact SHA-256 Pin |
|---|---|---|
| **Candidate Freeze Manifest** | `D:\wtns008\v01-freeze\manifest.json` | `a45d7264529130dd17e143ce0532382cdd3583f691dbebb91b8526bd3244bb5e` |
| **Candidate Source Archive** | `D:\wtns008\v01-freeze\source.zip` | `68965da4fd4aabce24c7eb75552f9bf7196573a0609bf292550627e27fc274ec` |
| **Candidate Menu** | `menu_v07.py` (inside `source.zip`) | `f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589` |
| **Candidate Proposer** | `proposer_v08.py` (`wtns008_grounded_fast`) | `ae0fae67aad90dbdeb51f2b798094f61f4b551d723d743ca686472341d5c44a2` |
| **Hardened Authority Verifier** | `D:\wtns008\v01-freeze\wtns-verify-hardened.exe` | `f5824f15595caf3eae2443ae24d4c5a0d42ff7b01c188b4d2de78893122b69f5` |
| **Pinned Blind Rubric** | `BLIND_RUBRIC_V08.md` (inside `source.zip`) | `f22a0f8240b4766ea47fd605ed702a0a136bc3b572af23406d2fed325ce8291d` |
| **Primary Incumbent Menu** | `D:\wtns005\v01-freeze\manifest.json` | `7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014` |
| **Primary Incumbent Proposer** | `wtns006/proposer_v06.py` (`obligation_ranked_k8`) | `226883de6914509cbc43364df39e0a6ffd3f75596eb5d33334a8a091ef4432bf` |
| **Legacy Baseline** | `D:\wtns004\v01-freeze\manifest.json` | `9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7` |
| **Prior Protocol (Preserved)** | `wtns008-qualification/PROTOCOL.md` (v01) | `e246779ae6ef2e167408ebf6a641c55273a9e8248f6b53b2786f005789e2bc14` |

**Frozen Comparison Arms (exact 3 arms, zero code edits):**
1. `incumbent_v05_lexical`: Frozen WTNS-005 menu (`context`) + frozen WTNS-004 lexical proposer (legacy reference & matched-budget spend generator).
2. `incumbent_v05_v06k8`: Frozen WTNS-005 menu (`context`) + frozen WTNS-006 `obligation_ranked_k8` proposer (primary incumbent).
3. `candidate_v08_combined`: Frozen `D:\wtns008\v01-freeze` `menu_v07.py` + `proposer_v08.py` (`wtns008_grounded_fast`).

---

## 2. Amended Fresh-Source Eligibility, Sample Commitment, & Anti-Contamination

### 2.1 Pre-Selection Curator Commitment
Before inspecting or selecting fresh candidates, the independent source curator MUST commit in `curator-selection-plan.json`:
- The exact precommitted sample size **`N_families >= 8`** (default target **`N_families = 10`**, minimum **`8`**, fixed before selection and immutable once sealed),
- The exact candidate-pool enumeration procedure and deterministic selection rule (no post-hoc dropping of hard families once inspected!).

### 2.2 Mandatory Corpus Composition Requirements (Categories May Overlap)
The sealed fresh qualification packet MUST satisfy **EVERY** requirement below (verified programmatically by `evaluate_qual_v01_1.py` before inference):

1. **Independent authentic families:** `>= 8` independent authentic paired (`before`, `after`) UTF-8 Markdown document families (`<= 2,000,000` bytes per file).
2. **Repository diversity:** Drawn from **`>= 2` distinct repositories** (explicit `repository_id` declared per family).
3. **True successive revision pairs:** **`>= 4` families** must be **true successive revisions** of the same underlying document (`pair_kind = "successive_revision"`, recording distinct git commit/revision lineage where `after` is a chronological successor of `before`).
4. **Budget-constrained document scale:** **`>= 5` families** must be large enough that the 2,048-token pair budget covers **`<= 25%` of combined (`before + after`) source tokens** (i.e., `tokens(before) + tokens(after) >= 8,192` under the declared tokenizer `TOKENIZER = r"\w+|[^\w\s]"`), preventing trivial whole-document admission.
5. **Adverse / table-bearing evidence:** **`>= 2` families** with multi-block or Markdown-table adverse qualifications / resource-cost caveats.
6. **Cross-heading evidence:** **`>= 2` families** with required reference evidence spanning two adjacent Markdown headings under a shared root H1.
7. **Lexically reachable genuine conflicts:** **`>= 2` families** containing genuine same-revision internal conflicts pre-tagged as `conflict_stratum = "lexically_reachable"` (where both opposing spans share non-stopword lexical anchors with the question/subject or with each other).
8. **Lexical-gap / cross-notation conflict:** **`>= 1` family** containing a genuine same-revision internal conflict pre-tagged as `conflict_stratum = "lexical_gap"` (e.g., experimental notation or cross-section phrasing with minimal literal query overlap — tracked descriptively!).
9. **Non-conflict negative-control families:** **`>= 2` authentic families** containing non-contradictory active procedural rules (e.g., conditional `"retract"` / `"reject"` / `"shield"` rules) or explicitly untested / open-gate statements, **each carrying a curator-sealed `positive_target_obligation`** (Section 6) so non-vacuous recovery is required!

### 2.3 Anti-Contamination, Ancestry, & Derivative Exclusion
Automated pre-inference verification MUST assert ALL of the following against all `15` previously opened families (`30` source SHA-256s in `protocol_commitment_v01.1.json`):
- **Zero SHA-256 overlap** on any `before` or `after` file;
- **Zero `case_id`, `source_id`, or `family` overlap**;
- **Explicit ancestry & derivative exclusion:** Every fresh family MUST declare `source_path_canonical`, `repository_id`, `commit_before`, `commit_after`, and `ancestry_checked_against_opened_15 = true`; automated check rejects any canonical path, commit-file ancestor, or normalized text shingle overlap (`Jaccard >= 0.35` on 8-word shingles) against the `30` opened WTNS-003/004/005 source files!

---

## 3. Budget Accounting Conventions (Two Conditions Only)

Retain **exactly two** budget conditions — **NO third budget condition** may be added:
1. **`matched` (Primary Budget Slice):** For each case, `candidate_v08_combined` and `incumbent_v05_v06k8` are capped at `incumbent_v05_lexical`'s observed actual token spend on that same case (`REGION_LIMIT = 24`, `TOKEN_LIMIT = 2048` hard ceiling).
2. **`full` (Secondary Budget Slice):** All arms run at `TOKEN_LIMIT = 2048`, `REGION_LIMIT = 24` (`<= 12` per side).

**Explicit budget-convergence notice:** When `incumbent_v05_lexical` exhausts or nearly exhausts the 2,048-token ceiling on large documents (especially the `>= 5` families with `>= 8,192` combined source tokens), the `matched` and `full` budgets may nearly coincide. This is expected and MUST be documented transparently rather than introducing a third budget condition.

**Identical Declared Token-Accounting Conventions:**
- Every arm is audited under the **same declared tokenizer** (`re.compile(r"\w+|[^\w\s]", re.UNICODE)`).
- For every family and arm, record separately:
  - `enforced_token_cap` (the budget passed to `select`),
  - `arm_declared_token_charge` (the arm's own enforced charge — deduplicated context spans for `menu_v07.py`, per-region context sum for WTNS-005),
  - `unique_span_token_spend` (deduplicated token count across unique primary + context spans emitted),
  - `raw_non_dedup_token_sum` (sum of primary + context tokens without deduplication),
  - `underfill_tokens` (`enforced_token_cap - arm_declared_token_charge`),
  - `combined_source_tokens` (`tokens(before) + tokens(after)`), and `budget_coverage_ratio` (`2048 / combined_source_tokens`).

---

## 4. Reviewer Calibration & Disagreement Semantics (Locked)

### 4.1 Pre-Inference Calibration Gate
Before ANY fresh predictions are judged, **at least two independent read-only reviewers** (`Reviewer 1`, `Reviewer 2`) MUST independently evaluate the frozen calibration packet (`wtns008/artifacts/calibration_packet_v08.json`) under pinned `BLIND_RUBRIC_V08.md`:
- Compute exact inter-reviewer Cohen's $\kappa = (p_o - p_e) / (1 - p_e)$ on `unsupported_interpretation` across `cal_01..cal_06`.
- **Mandatory pass conditions:**
  1. `1 - p_e > 0` (Cohen's $\kappa$ MUST be **defined and finite** — degenerate all-true/all-false distributions where `p_e == 1.0` are rejected as undefined!),
  2. **$\kappa \ge 0.85$**, AND
  3. **100% detection** of the four planted calibration defects (`cal_01` untested→denied, `cal_02` single-sided contradiction, `cal_03` active-rule `"retract"`→withdrawn + false contradiction, `cal_04` non-opposing contradiction) with **0 false alarms** on clean controls (`cal_05`, `cal_06`).

### 4.2 Fresh-Packet Blinded Review & Zero-Override Disagreement Rule
- Both calibrated reviewers independently adjudicate ALL anonymized fresh bundles (`bnd_*`) and deduplicated hash-ordered region samples (`reg_*`, up to 5 per arm/case) on **BOTH** `matched` and `full` slices without access to arm identities, code, or `score-map.json`.
- **Hard Gate (`zero_unsupported_interpretation`):**
  - **BOTH** calibrated reviewers must independently report **`0 / N` (`0.0%`)** unsupported interpretations on `matched` AND **`0 / N` (`0.0%`)** on `full` for `candidate_v08_combined`.
  - **Any unsupported interpretation identified by EITHER reviewer on EITHER budget slice FAILS the gate.**
  - **Preserve all disagreements verbatim** in `blind-review-score.json`. **No post-outcome adjudication, majority vote, or re-scoring may convert a failed mandatory gate into a PASS.**
- **Optional Supplemental Human Spot-Check:** An independent human reviewer may optionally record a spot-check in `supplemental_human_spotcheck.json` as construct-validity evidence; it is strictly informational and **MUST NOT override** any mandatory gate.

---

## 5. Non-Vacuous Contradiction Qualification (Stratified)

Maintain **strictly separate strata**: `lexically_reachable` vs `lexical_gap` (pre-tagged by curator before inference).

For **each** stratum and **each** budget slice (`matched`, `full`), report **all six quantities separately**:
1. `genuine_conflict_count` ($C_{\text{total}}$)
2. `both_sides_menu_admitted` ($C_{\text{menu}}$)
3. `conditional_proposer_conflict_recall` ($C_{\text{typed\_cited}} / C_{\text{menu}}$ — explicitly `"NOT_DEMONSTRATED"` when $C_{\text{menu}} = 0$, NEVER `"PASS"`!)
4. `end_to_end_conflict_recall` ($C_{\text{typed\_cited}} / C_{\text{total}}$)
5. `ungrounded_contradiction_count` (proposals emitting `role="contradiction"` / `conflicted` failing `validate_contradiction_bundle`)
6. `false_positive_contradiction_count` (proposals emitting `role="contradiction"` on non-conflict families or non-opposing pairs)

**Mandatory Pass Criteria (Conflict Gate):**
- On the **`lexically_reachable`** stratum, for **BOTH** `matched` and `full`:
  1. Candidate **end-to-end reachable conflict recall** `>=` primary incumbent (`incumbent_v05_v06k8`),
  2. Candidate correctly recovers **`>= 1` genuine lexically reachable conflict** (`C_typed_cited >= 1`) on **EACH** slice (`matched` AND `full`),
  3. Candidate **conditional proposer conflict recall** `>=` primary incumbent (`C_menu > 0` required; an empty conditional denominator `0/0` evaluates to **`NOT_DEMONSTRATED`**, which does **NOT** satisfy PASS!),
  4. `ungrounded_contradiction_count == 0` AND `false_positive_contradiction_count == 0`.
- On the **`lexical_gap`** stratum: reported completely and transparently as a **descriptive stratum** (NOT a mandatory positive recovery requirement; no post-hoc synonym hacks allowed).

---

## 6. Non-Vacuous Embedded Negative-Control Qualification

For every embedded negative-control family (`>= 2` authentic non-conflict active-rule or untested-regime families), the independent curator MUST seal a **`positive_target_obligation`** inside `reference.json` BEFORE inference, specifying:
- `target_excerpt_id` (the exact source span stating the active procedural rule or untested/open-gate statement),
- `required_claim_id` (the gold claim ID requiring that span),
- `expected_lifecycle_status` (`"active"` for active procedural rules),
- `expected_epistemic_status` (`"untested"` or `"unresolved"` for untested/open-gate statements, or `"conditional"`/`"demonstrated"` for active rules),
- `forbidden_inversions` (e.g., `["withdrawn", "denied", "conflicted"]`).

**Separate Four-Stage Accounting (per negative-control family & arm):**
1. `admitted`: target excerpt covered by menu (`true/false`),
2. `extracted`: target excerpt covered by emitted proposal spans (`true/false`),
3. `correctly_interpreted`: target claim scored `exact` on `proposition`, `polarity`, and `adverse` (if applicable) by BOTH calibrated reviewers with zero forbidden inversions (`true/false`),
4. `abstained_or_omitted`: `not admitted or not extracted` (`true/false`).

**Mandatory Pass Criteria (Negative-Control Gate):**
- **Abstention or omission FAILS non-vacuous verification** (`abstained_or_omitted` MUST be `false` on every required positive target obligation!).
- Across ALL embedded negative-control families on **BOTH** `matched` and `full`:
  - `100%` of sealed `positive_target_obligation` items are **admitted, extracted, and correctly interpreted** (typed recovery + exact polarity/status),
  - **`0` false contradictions**,
  - **`0` active-rule-to-withdrawn inversions**,
  - **`0` untested-to-denied inversions**.

---

## 7. Complete Frozen Evaluation Mechanics & Mandatory Gate Matrix

All evaluation mechanics are frozen in `evaluate_qual_v01_1.py` (SHA-256 sealed in `evaluator_and_scoring_commitment_v01.1.json`) BEFORE fresh-source selection:

- **Missing & Zero-Denominator Treatment:**
  - Any ratio `0 / 0` MUST be serialized as `{"numerator": 0, "denominator": 0, "value": null, "status": "NOT_DEMONSTRATED"}` — NEVER coerced to `1.0`, `0.0`, or `PASS`.
  - Any required gate whose denominator is `0` returns `status = "NOT_DEMONSTRATED"`, which prevents `QUALIFICATION_PASS`.
- **Runtime & Percentile Conventions:**
  - `1` warm-up call + **`9` same-process timed repeats** per case (`perf_counter_ns() / 1e6`), asserting byte-exact deterministic replay (`rep == first_out`) on every repeat.
  - `p50` = Python `statistics.median(sorted_samples)`.
  - `p95` = nearest-rank `sorted_samples[math.ceil(0.95 * len(sorted_samples)) - 1]`.
  - Peak Python allocation = separate `tracemalloc` pass per case (`max` across cases).
- **Blind Serialization & Arm Mapping:**
  - Opaque bundle IDs: `"bnd_" + sha256(f"{salt}/{slice}/{case_id}/{arm}")[:10]`, sorted lexicographically; uniform JSON key set across arms.
  - Region irrelevance sample: up to 5 regions per arm & case ordered by `sha256(f"{packet_sha}/{case_id}/{side}/{span_sha256}")`, deduplicated union across arms with opaque `"reg_..."` IDs.
- **Complete Retained Mandatory Gates (NO Gate Relaxed from v01):**
  1. **Gate 1 (Matched-Budget Coverage):** Strictly positive paired family mean on complete typed witnesses and typed excerpts vs `incumbent_v05_v06k8`, `0` witness family regressions, non-regressing typed adverse recall.
  2. **Gate 2 (Full-Budget Coverage & Tightness):** `excerpts_typed >= inc`, `adverse_typed >= inc`, `tightness <= 1.15 * inc`, `span_iou >= inc - 0.01`.
  3. **Gate 3 (Dual Calibrated Blinded Review):** Pre-run calibration finite $\kappa \ge 0.85$ + 100% defect detection; fresh `0/N` unsupported interpretations from BOTH reviewers on BOTH slices (zero override); polarity errors `<= inc` across both reviewers; blinded irrelevance `<= inc + 0.05` (matched) and `<= inc` (full).
  4. **Gate 4 (Non-Vacuous Stratified Conflict Gate):** `0` ungrounded & `0` false-positive contradictions; candidate E2E reachable conflict recall `>= inc` with `>= 1` recovered reachable conflict on EACH slice; conditional proposer non-regression with non-empty denominator (`NOT_DEMONSTRATED` != `PASS`).
  5. **Gate 5 (Non-Vacuous Negative Controls):** `16/16` frozen contract tests replayed from `D:\wtns008\v01-freeze\source.zip` + `100%` positive target obligation recovery/interpretation on embedded negative-control families (`0` abstention passes, `0` false contradictions, `0` active-rule/untested inversions).
  6. **Gate 6 (Bounded-24 Runtime & Determinism):** Menu p50 `<= 120 ms` / p95 `<= 250 ms`; proposer p50 `<= 60 ms` / p95 `<= 120 ms` (and strictly faster than `proposer_v06.py` at `N=24`); E2E p50 `<= 180 ms` / p95 `<= 360 ms`; peak traced memory `<= 8 MiB`; 100% deterministic replay.
  7. **Gate 7 (Unchanged Authority & State-3 Boundary):** `0` rejected proposals on unchanged `wtns-verify-hardened.exe`, `100%` State 3 `proposed`, `0` State 4/5 promotions, `38/38` hardened sandbox authority controls byte-exact, zero live custody contact, zero operational keys.
