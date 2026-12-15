# BONSAI-05 · OSG-03 Protocol: Authentic Computational Provider Composition & Operational Evidence Recovery

**Experiment ID:** `BONSAI-05 · OSG-03`  
**Status:** `PROTOCOL_SEALED_PRE_EXECUTION` (Workstreams A & B authorized under Owner GO; Workstream C / Gate `G9` Fresh Composition Instrument remains **conditionally gated on separate Owner authorization** after Workstreams A & B closeout).  
**Date:** `2026-11-24`

---

## 0. Frozen Parent Dispositions & Immutable Ancestors

All ancestor artifacts are cryptographically verified in `OSG-03-PARENT-INTEGRITY-RECEIPT.json` BEFORE any OSG-03 code executes:

- `WTNS_008_QUAL_V01_1_FAIL_PRESERVED` — `WTNS-008-QUAL-v01.1-CLOSEOUT-MANIFEST.json` (`SHA-256: e58cffb0dac0fe4db17bcfb7865d512f36e92146cf0f007bd65c35541f7dc45a`)
- `WTNS_008_CANDIDATE_FROZEN` — `D:\wtns008\v01-freeze\manifest.json` (`SHA-256: a45d7264529130dd17e143ce0532382cdd3583f691dbebb91b8526bd3244bb5e`) and `source.zip` (`SHA-256: 68965da4fd4aabce24c7eb75552f9bf7196573a0609bf292550627e27fc274ec`)
- `WTNS_008_Q01_Q10_RETIRED_TO_OPENED_DEVELOPMENT` — all `25` opened WTNS families (`15` WTNS-003/004/005 + `10` retired `q01–q10`) recorded in `OSG-03-EXPOSURE-LEDGER.json`
- `OSG_02_R1_MIXED_FROZEN` — `OSG-02-R1-CLOSEOUT-MANIFEST.json` (`SHA-256: 0ab131d15cfd2c924993ed8194bb40c91d9276deecd89ace186069045e102f91`)
- `OSG_02_R2_NO_GO`, `WTNS_009_HOLD`, `FORGE_FABRIQUE_INDEPENDENT_THEORY_BRANCH`
- `OSG-02` (`59cc5e8a...`), `OSG-01` (`f0f340a2...`), `OSG-00` (`87b363c5...`), `NEON-STANDALONE` (`0f849ceb...`), and `PHOENIX_DIFF_COUNT = 0`.

**Non-rescue clause:** OSG-03 MUST NOT modify `proposer_v08.py`, `menu_v07.py`, Neon artifacts, or any frozen OSG-00..02-R1 artifact, and MUST NOT reinterpret WTNS-008's `QUALIFICATION_FAIL` as a qualification pass.

---

## 1. Scientific Mandate & Three Separable Hypotheses

Investigate whether independently developed computational providers (`Frizz / WTNS-008`, `Neon`) can cooperate through the Operational State Fabric (`OSG + PRG + Planner`) on authentic documentary material exhibiting empirically observed limitations:

- **H1 (Provider Composition):** Can an explicit, standalone computational operator (`TempLifecycleOp_v01`) recover structured temporal/status-lifecycle contradictions that frozen `proposer_v08` missed despite menu admission, without introducing false contradictions on hard negative controls?
- **H2 (Operational Containment & Coverage Contracts):** Can explicit public `OperationalCoverageContract`s prevent partial-visibility budget starvation (`q04`, `q05` matched) and unverified omissions from producing unsupported false closures, while distinguishing known missingness from unobservable silent omissions?
- **H3 (Empirical Uncertainty-Aware Adaptation):** Can multi-axis `EmpiricalPRGRecord`s retaining partial-identification uncertainty (never initialized from exact small-sample `q01–q10` point estimates) improve acquisition-vs-safety tradeoffs over naive aggregation and static references?

---

## 2. Workstream A — Archived Interface & Replay Qualification (`G0`, `G1`)

- Parse **actual serialized records** (not merely top-level manifest hashes) from:
  1. Immutable `WTNS-008-QUAL-v01.1` archived outputs (`packet.json`, `raw_execution_results_v01.1.json`, `blind_review_input_v01.1.json`, `blind_score_map_v01.1.json`, `blind_judgments_v01.1.json`) across all `10` families × `2` budget slices (`matched`, `full`).
  2. Immutable `NEON-STANDALONE` archived outputs (`s02a_f01_frozen_discovery_inventory.json`, `s02d1_observer_scores.json`, `s02d3b_v2_neon_transfer_results.json`) across all `40` queries / `543` candidate pairs.
- Map every serialized record into the canonical 14-field `AuthenticObservationRecord` defined in `OSG-03-OBSERVATION-CONTRACT-SPEC.json`, committing all mapped leaves into a deterministic BLAKE3 Merkle state tree.
- **Locked Registry Designations:**
  - `Frizz_WTNS008_State3`: **`VERIFIED_ARCHIVED_STATE3_QUALIFICATION_FAIL`** (archived observation compatibility ONLY, NOT provider qualification).
  - `Neon_F01_D2_LFM3_V2B`: **`VERIFIED_ARCHIVED_DEV`** on its own retrieval/relational ranking contract, and **`NOT_DEMONSTRATED`** on documentary State-3 proposal / temporal-conflict operations over Frizz documents.
  - `WITNESS_State4_State5`: **`NOT_DEMONSTRATED`** (zero State 4/5 promotions).

---

## 3. Workstream B — Failure Decomposition, Coverage Contracts, Composition Ladder, Temporal Opposition, & Empirical PRG (`G2`–`G8`)

### 3.1 Seven-Stage Observation Failure Decomposition (`G2`)
Reproduce all 4 preserved WTNS-008 failure modes without modifying `WTNS-008`, instrumenting all 7 independent stages per family & slice:
`source_exists` → `acquired` → `menu_admitted` → `extracted` → `interpreted` → `relationship_recognized` → `obligation_resolved`.

### 3.2 Operational Coverage Contracts & Visibility Boundary (`G3`)
Construct `OperationalCoverageContract` strictly from **public inputs** (document size/tokens, budget cap, actual spend, saturation ratio, public obligation slots derived from `question` text, admitted headings/spans — **zero access to `reference.json` gold spans or conflict labels**). Enforce the strict publication boundary: absence from a provider output under partial visibility (`coverage_ratio < 1.0` or `budget_saturated`) MUST emit `UnknownCompleteness / VerificationRequired` and NEVER `EvidenceOfAbsence`.

### 3.3 Provider Composition Ladder (`G4`, `G6`, `G7`)
Evaluate **8 arms + complete-flat parity control** on archived `q01–q10` (both `matched` and `full`, `20` case-slice instances; explicitly labeled **`ARCHIVED_DEVELOPMENT_REPLAY`**):
- **A (`FrizzStandalone`)**: Frozen WTNS-008 State-3 outputs alone.
- **B (`NeonStandalone`)**: Archived Neon DEV on Neon's own contract; explicitly `NOT_DEMONSTRATED` on Frizz documentary composition tasks.
- **C (`NaiveAggregation`)**: Unstructured union of available Frizz outputs without coverage contracts, obligation gating, or temporal-opposition checks.
- **D (`OSG_FrozenObs_Obligations`)**: OSG with immutable Frizz observations + public `OperationalCoverageContract` + explicit goal obligations + `TempLifecycleOp_v01` over already-admitted spans (no secondary acquisition).
- **D_flat (`FlatControl_Parity`)**: Complete flat-table implementation with identical semantics to Arm D to isolate graph-vs-flat representation parity.
- **E (`OSG_IndependentAcq_Escalation`)**: OSG + coverage-triggered public-keyword secondary span acquisition (`TargetedSpanAcquisition`) + `TempLifecycleOp_v01` + verification escalation.
- **F (`OSG_EmpiricalPRG_ReliabilityAware`)**: OSG + multi-axis `EmpiricalPRGRecord` with partial-identification uncertainty bounds (`[lo, hi]`, initialized from uninformative prior, NEVER exact `q01–q10` point estimates) governing selective acquisition/verification. Also reports exploratory unqualified hybrid arm `F_Exploratory_EWMA_Regime` strictly tagged `UNQUALIFIED_CANDIDATE`.
- **G (`VerifyAll_Reference`)**: Unconditional full acquisition + full verification reference.
- **O (`AnalyticalOracle_Privileged`)**: Analytical upper-bound reference with explicitly declared privileges (never used as an executable policy).

### 3.4 Standalone Temporal/Status-Lifecycle Opposition Operator (`G5`)
Implement `TempLifecycleOp_v01` (distinct implementation identity, zero edits to `proposer_v08.py`) representing `(subject_operation_id, lifecycle_state, validity_interval, revision_id, temporal_scope, modality, governing_authority)`. Evaluate on:
- Archived `q01–q10` admitted spans (`q01`, `q02` lexically reachable conflicts; `q03` lexical-gap conflict reported descriptively; `q04–q10` non-conflict families), AND
- **7-class Hard Negative Control Suite** (`>= 21` structured test cases across all 7 required classes: legitimate successive transitions, historical status descriptions, planned future operations, different operations sharing similar names, different revisions, conditional status assertions, compatible concurrent states).

---

## 4. Locked Gate Acceptance Criteria (`G0`–`G9`)

| Gate | Exact Preregistered Pass Criterion |
|---|---|
| **G0** | `100%` ancestor SHA-256 verification (`WTNS-008`, `OSG-02-R1`, `OSG-02`, `OSG-01`, `OSG-00`, `NEON-STANDALONE`, `D:\wtns008\v01-freeze`), `0` pre-eval commitment drift, `PHOENIX_DIFF_COUNT == 0`. |
| **G1** | `100%` serialized record mapping fidelity on all `10` WTNS-008 families (`matched` + `full`, all emitted State-3 proposals, all 14 contract fields preserved) AND all `543` archived Neon DEV pairs; Frizz registered strictly as `VERIFIED_ARCHIVED_STATE3_QUALIFICATION_FAIL`; WITNESS State 4/5 retained as `NOT_DEMONSTRATED`. |
| **G2** | All `4/4` preserved WTNS-008 failure modes reproduced quantitatively with exact 7-stage pipeline counts matching `WTNS-008-QUAL-v01.1-RESULTS.json` byte/count parity (`0/2` reachable conflicts despite `2/2` admission, `0/2` matched neg-ctrl admission vs `2/2` full, `span_iou = 0.2314`, `menu_p95 > 250 ms` & `peak > 8 MiB`). |
| **G3** | `100%` operational coverage contracts constructed using zero gold/hidden fields (`0` label leaks); `0` absence-as-negation violations across all `20` case-slices; `100%` provenance & publication-class boundary compliance (`0` State 4/5 promotions). |
| **G4** | On archived `matched` incomplete-evidence cases (`q04`, `q05` starved negative controls + partial-visibility obligations), Arms `E` and `F` recover `2/2` (`100%`) starved positive target obligations via public-signal secondary acquisition, strictly outperforming Arm `A` (`0/2`) and Arm `C` (`0/2`); `D` vs `D_flat` achieves `20/20` (`100%`) semantic disposition parity. |
| **G5** | `TempLifecycleOp_v01` recovers `2/2` (`100%`) `lexically_reachable` archived conflicts (`q01`, `q02`) on BOTH `matched` and `full` (`4/4` case-slices) with **`0` false contradictions** across all `7` non-conflict archived families (`q04–q10`, `14/14` case-slices) AND **`0` false contradictions** across all `7` hard-negative-control classes (`21/21` controls). `q03` (`lexical_gap`) reported honestly & descriptively. |
| **G6** | Multi-axis `EmpiricalPRGRecord` preserves all 7 separated competence dimensions + partial-identification uncertainty bounds (`width > 0` on sparse cells, `0` point-estimate overconfidence from `q01–q10`); Arm `F` achieves `>= 25%` lower acquisition/verification expenditure than `G` (`VerifyAll`) while achieving strictly higher safe operational completion than `A` and `C` and `0` false closures. |
| **G7** | Complete operational outcome accounting across all `20` archived case-slices: Arms `E` and `F` achieve `0/20` false closures, `>= 85%` legitimate completion on positive obligations (proving non-vacuous anti-abstention!), and explicit residual `Unresolved/VerificationRequired` accounting for any unrecoverable evidence (e.g., un-admitted `q06-c2` / `q09-c3` where public cues fail or verification is unavailable). |
| **G8** | `100%` deterministic replay across independent runs (identical BLAKE3 Merkle state roots & JSON digests), `0` State 4/5 promotions, `0` live custody/keys, `0` drift on all frozen ancestors, `100%` offline Rust unit tests PASS. |
| **G9** | **CONDITIONAL — SEPARATE OWNER AUTHORIZATION REQUIRED.** Registered as `NOT_EXECUTED_AWAITING_SEPARATE_OWNER_GO`. Archived `q01–q10` replay MUST NOT be cited as satisfying `G9`. |

---

## 5. Stop Boundary

Stop immediately after `OSG-03` Workstreams A & B closeout (`G0`–`G8` + `G9 = NOT_EXECUTED_AWAITING_SEPARATE_OWNER_GO`). No edits to WTNS-008, Neon, Phoenix, or frozen OSG-00..02-R1; no automatic `WTNS-009`, `OSG-02-R2`, `G9` fresh execution, or `OSG-04`.
