# WTNS-008 Fresh-Source Qualification Protocol (v1)

**Protocol ID:** `WTNS-008-QUAL-v01`  
**Status:** `PROTOCOL_DRAFTED_AND_SEALED / FRESH_SOURCE_QUALIFICATION_HOLD`  
**Authorization Required Before Opening Any Fresh Packet:** Explicit Owner `GO` for Fresh-Source Qualification (NOT authorized under the WTNS-008 development freeze).

> **Hard Hold Notice:** Zero fresh source families have been selected, inspected, or opened under this protocol draft. No claims of fresh-source generalization are authorized until an independent qualification run completes under this protocol and passes every precommitted threshold below.

---

## 1. Frozen System Pins (Immutable)

Every qualification run MUST verify these exact SHA-256 digests before touching any input packet:

| Role | Artifact | Exact SHA-256 Pin |
|---|---|---|
| **Candidate Stack** | `D:\wtns008\v01-freeze\manifest.json` | `a45d7264529130dd17e143ce0532382cdd3583f691dbebb91b8526bd3244bb5e` |
| **Candidate Archive** | `D:\wtns008\v01-freeze\source.zip` | `68965da4fd4aabce24c7eb75552f9bf7196573a0609bf292550627e27fc274ec` |
| **Candidate Menu** | `menu_v07.py` (inside `source.zip`) | `f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589` |
| **Candidate Proposer** | `proposer_v08.py` (`wtns008_grounded_fast`) | `ae0fae67aad90dbdeb51f2b798094f61f4b551d723d743ca686472341d5c44a2` |
| **Authority Verifier** | `D:\wtns008\v01-freeze\wtns-verify-hardened.exe` | `f5824f15595caf3eae2443ae24d4c5a0d42ff7b01c188b4d2de78893122b69f5` |
| **Incumbent Baseline A** | `D:\wtns005\v01-freeze\manifest.json` | `7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014` |
| **Incumbent Proposer B** | `wtns006/proposer_v06.py` (`obligation_ranked_k8`) | `226883de6914509cbc43364df39e0a6ffd3f75596eb5d33334a8a091ef4432bf` |
| **Legacy Baseline C** | `D:\wtns004\v01-freeze\manifest.json` | `9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7` |
| **Pinned Blind Rubric** | `BLIND_RUBRIC_V08.md` (inside `source.zip`) | `f22a0f8240b4766ea47fd605ed702a0a136bc3b572af23406d2fed325ce8291d` |

**Comparison Arms (all strictly frozen, zero code edits permitted):**
1. **`incumbent_v05_lexical`:** `D:\wtns005\v01-freeze` menu (`context`) + frozen WTNS-004 lexical proposer (legacy end-to-end reference).
2. **`incumbent_v05_v06k8`:** `D:\wtns005\v01-freeze` menu (`context`) + frozen WTNS-006 `obligation_ranked_k8` proposer (isolates WTNS-007 + WTNS-008 combined gain).
3. **`candidate_v08_combined`:** `D:\wtns008\v01-freeze` `menu_v07.py` + `proposer_v08.py` (`wtns008_grounded_fast`).

---

## 2. Immutable Fresh-Source Eligibility & Anti-Contamination Rules

An independently assigned source curator (who has NO role in editing WTNS-007/008 code and NO access to predictions prior to sealing) constructs the fresh qualification packet strictly obeying ALL rules below:

1. **Strict Zero-Overlap Exclusion of All 15 Previously Opened Families:**
   - No source file, SHA-256 digest, document family, or derivative revision from ANY of the 15 opened DEVELOPMENT families may appear in the fresh packet:
     - **WTNS-003 (5 families):** `gradient-authoring`, `memory-registration`, `desktop-build-targets`, `reader-contract-scope`, `library-replacement`.
     - **WTNS-004 (4 families):** `gokitt-wasm-ownership`, `atlas-legacy-producer`, `galaxy-worker-packet`, `cache-failover-control`.
     - **WTNS-005 (6 families):** `r01` (Lepori joint surface ablation), `r02` (LoopUS-style gradient depth test), `r03` (Native reward observation maturity), `r04` (Canonical score-stream BLAKE3 composition), `r05` (GLiNER2.5 shadow extraction accuracy), `r06` (FORGE learning campaign contract).
   - Automated pre-inference gate verifies **zero SHA-256 overlap** and **zero source_id / family overlap** against the three opened packet manifests (`D:\wtns004\opened-input\packet.json`, `D:\wtns004\fresh\packet.json`, `D:\wtns005-qualification\reviewer-v01\input\packet.json`).
2. **Minimum Authentic Corpus Composition (Precommitted):**
   - At least **8 independent authentic document families** (`>= 8` paired `before`/`after` UTF-8 Markdown revisions, each `<= 2,000,000` bytes, drawn from real engineering/research/policy histories never used during WTNS-003–008 development).
   - Must include at least:
     - **2 families** containing genuine multi-block or table-bearing adverse qualifications / resource-cost caveats;
     - **2 families** containing evidence spanning two adjacent Markdown headings under a shared root H1;
     - **2 families** containing genuine same-revision internal conflicts (explicitly tagged by the curator *before* inference as either **lexically reachable** or **lexical-gap / cross-notation**);
     - **2 families** containing **non-contradictory active procedural rules or untested/open-gate statements** (real-document negative controls testing false-positive contradiction and polarity-inversion immunity!).
3. **Immutable Pre-Inference Sealing Order:**
   1. Curator commits `input/packet.json` (input-only: questions, subjects, scopes, source pins — NO reference spans or labels) and seals `reference.json` separately with SHA-256 hashes recorded in `packet-commitment.json`.
   2. Evaluator verifies all frozen artifact pins + zero-overlap anti-contamination check + seals evaluator SHA-256 in `run-start.json`.
   3. Evaluator runs all three frozen arms on `input/packet.json` ONLY (never reading `reference.json` during inference) and commits `predictions.json` + `prediction-receipt.json` + `blind-review-commitment.json`.
   4. Independent calibrated blinded reviewers complete ALL region irrelevance and semantic proposal judgments before `score-map.json` or `reference.json` opens to the scorer.
   5. **Once opened, all selected fresh families permanently become DEVELOPMENT material and can never be reused as fresh qualification.**

---

## 3. Precommitted Pass / Fail Thresholds

Qualification is **PASS** if and only if **EVERY** mandatory gate below passes on the sealed fresh packet. Failure of ANY gate triggers `QUALIFICATION_FAIL` with zero post-hoc re-tuning.

### Gate 1 · Primary Matched-Budget Coverage Endpoint
- Budget cap per case: `candidate_v08_combined` capped at `incumbent_v05_lexical`'s observed actual token charge on the same case (`REGION_LIMIT = 24`, `TOKEN_LIMIT = 2048` ceiling).
- **Pass criteria (vs `incumbent_v05_v06k8` on matched budget):**
  - Strictly positive paired family mean on **complete witness sets** (`delta_witness_typed_family_mean > 0`) AND **complete typed excerpts** (`delta_excerpts_typed_family_mean > 0`),
  - **Zero** net family regressions on complete witness sets (`witness_regressions == 0`),
  - Strictly positive or non-regressing typed adverse recall (`adverse_typed_cited_cand >= adverse_typed_cited_inc`).

### Gate 2 · Secondary Full-Budget Coverage & Tightness Endpoint (`2,048` tokens)
- **Pass criteria (vs `incumbent_v05_v06k8` on full budget):**
  - `excerpts_typed_cited_cand >= excerpts_typed_cited_inc` AND `adverse_typed_cited_cand >= adverse_typed_cited_inc`,
  - Span tightness vs covered gold does not bloat beyond `1.15x` incumbent tightness (`tightness_cand <= 1.15 * tightness_inc`),
  - Span IoU non-regression (`span_iou_cand >= span_iou_inc - 0.01`).

### Gate 3 · Dual Calibrated Blinded Review — Zero Unsupported Interpretation & Polarity Gate
- **Pre-unblinding reviewer calibration gate (mandatory):** Before adjudicating fresh predictions, **at least two independent read-only reviewers** must score the pinned WTNS-008 calibration packet (`calibration_packet_v08.json`) under `BLIND_RUBRIC_V08.md` and achieve:
  - `unsupported_interpretation` inter-reviewer Cohen's **$\kappa \ge 0.85$** (and **100% detection** of the planted `r02`/`r03`/`r05` calibration defects).
- **Fresh-packet pass criteria (evaluated independently by BOTH calibrated reviewers on matched & full):**
  - **Unsupported interpretation rate = `0.0%` (`0 / N_cases`)** on **BOTH** matched and full slices across **BOTH** reviewers (any single confirmed unsupported interpretation fails qualification!).
  - **Polarity errors:** strictly fewer than or equal to `incumbent_v05_v06k8` on both slices across both reviewers, AND **zero** active-rule-to-withdrawn or untested-to-denied polarity inversions on the embedded negative-control families.
  - **Blinded region irrelevance rate:** `irrelevance_cand <= irrelevance_inc + 0.05` on matched AND `irrelevance_cand <= irrelevance_inc` on full (sampled per WTNS-005 `PROTOCOL.md`: up to 5 hash-ordered regions per arm & case, deduplicated union across arms, labeled `relevant | irrelevant | unclear`).

### Gate 4 · Structural Contradiction Integrity & Honest Conflict Accounting
- **Hard invariant:** **`0` ungrounded contradiction proposals** across ALL emitted proposals on both matched and full slices (`validate_contradiction_bundle` passes on 100% of `role="contradiction"` / `statement_polarity="conflicted"` proposals).
- **Genuine conflict recall:**
  - Report **lexically reachable conflicts** and **lexical-gap / cross-notation conflicts** in separate rows (preserving full honesty about the LoopUS-class lexical-gap boundary!).
  - On lexically reachable fresh conflicts where both sides are admitted to the menu, `candidate_v08_combined` must match or exceed `incumbent_v05_v06k8` without producing any false-positive contradictions on non-conflict families.

### Gate 5 · Deterministic Negative Controls (Pre-Run & Embedded)
1. **Frozen contract test replay (`16/16` PASS):** Before inference, replay `test_menu_v07.py` (`4/4`) and `test_proposer_v08.py` (`12/12`) directly from `D:\wtns008\v01-freeze\source.zip` covering:
   - Single-span contradiction rejection (`"versus"`, `"only difference"`, `"conflicts with"`),
   - Complementary specification section rejection (`"active"` + `"prohibited"` / `"open gates"`),
   - Cross-revision (`before` vs `after`) non-contradiction rejection,
   - Unrelated drive-letter / path rejection without shared variable assignment,
   - Active procedural rule (`"retracts"`) lifecycle non-inversion,
   - Untested future regime (`"(untested)"`) epistemic non-inversion,
   - Byte-exact determinism & budget invariance.
2. **Real-document embedded negative controls:** On the curator-designated non-conflict procedural/untested fresh families, `candidate_v08_combined` must emit **`0` contradiction proposals**, **`0` active-rule withdrawals**, and **`0` untested-to-denied inversions**.

### Gate 6 · Bounded-24 Operational Runtime & Determinism Ceilings
- Measured across **9 warm same-process repeats** per case (`assert replay == first_out` byte-exact on every repeat):
  - `menu_v07.py` selection: p50 `<= 120 ms`, p95 `<= 250 ms`,
  - `proposer_v08.py` (`wtns008_grounded_fast`): p50 `<= 60 ms`, p95 `<= 120 ms` (and strictly faster than `wtns006/proposer_v06.py` on exact `N=24` scaling),
  - End-to-end bounded-24 (`menu_v07` + `proposer_v08`): p50 `<= 180 ms`, p95 `<= 360 ms`,
  - Peak traced Python allocation: `<= 8 MiB` per case.

### Gate 7 · Unchanged Hardened Authority Controls & State-3 Boundary
- **100% of emitted proposals** on matched and full verified by unchanged `D:\wtns008\v01-freeze\wtns-verify-hardened.exe`:
  - `rejected_proposals == 0`,
  - `100%` of accepted proposals carry `semantic_status == "proposed"` (State 3 only),
  - **`0`** State 4 documentary promotions,
  - **`0`** State 5 governing authority promotions.
- **38/38 hardened sandbox authority controls** replayed byte-exact (`fresh_source_cases: 0`, `operational_keys: false`).
- **Zero live custody contact**, zero operational signing keys, zero mutations to any frozen archive or parent directory.

---

## 4. Stop-and-Preserve Discipline

- Do **not** adjust `menu_v07.py`, `proposer_v08.py`, budgets, rubric clauses, reference labels, or pass/fail thresholds after `predictions.json` is generated or after blinded judgments open.
- Record all raw artifacts (`packet-commitment.json`, `run-start.json`, `predictions.json`, `prediction-receipt.json`, `blind-review-commitment.json`, `calibration-reconciliation.json`, `blind-judgments.json`, `score.json`, `authority-replay.json`, `closeout-manifest.json`) immutably in a versioned run directory.
- Even on `QUALIFICATION_PASS`, open-prose outputs remain strictly **State 3 (`proposed`)**; any State 4 or State 5 promotion requires independent documentary verification or signed governing authority outside this pipeline.
