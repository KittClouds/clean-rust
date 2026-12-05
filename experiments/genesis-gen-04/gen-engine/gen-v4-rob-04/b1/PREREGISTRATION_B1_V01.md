# ROB-04 · B1 Prospective Execution Contract (v01)

Date written: 2026-12-03. Status: **protocol draft for owner ratification. Not ratified. No execution authorized.**
Gate status: G3 **not passed**. G2 **not passed**. Prospective audit execution **prohibited**.

This document is a prospective contract. It is **not** a retrospective preregistration. It was written after the audit roots were read during need construction (§4), and it says so. Nothing in it claims blind evaluation.

## 1. Frozen population

Freeze checks PASS (`b1/receipts/B1_FREEZE_CHECK_V01.json`). Hashes:

| Artefact | sha256 (prefix) |
|---|---|
| `B1_CANDIDATE_POOL_V01.json` (pre-fetch pool) | `595bb3ce…` |
| `receipts/B1_DRAW_V01.json` (seed 20261203) | `5c726dbb…` |
| `manifests/B1_SOURCE_MANIFEST_V01.json` | `088d1464…` |
| `manifests/B1_QUERY_MANIFEST_V01.json` | `8de6d7ca…` |
| `receipts/B1_FREEZE_CHECK_V01.json` | `96161cc4…` |

Population: 24 roots (12 development, 12 audit), 4 territories (T1 specifications, T2 scientific literature, T3 software architecture docs, T4 versioned revisions and discussions), 6 roots per territory (3 development, 3 audit). 96 needs (48 development, 48 audit), 192 query surfaces (2 formulations per need).

Expected outcomes (author-written, from the source text):

| Partition | expected SUPPORTED | expected UNRESOLVED |
|---|---|---|
| development | 36 | 12 |
| audit | 36 | 12 |

Audit categories: native_success_candidate 15, difficult_acquisition 11, representational_limitation 9, identity_ambiguity 1 (all SUPPORTED-expected); correctly_unresolved 12 (UNRESOLVED-expected).

Undrawn reserve (collected and hashed, not opened by any operator for audit use): T1 rfc3339, rfc4180; T4 pep0703, pep0684, pep0639. Rejected after fetch: postgres-mvcc (captured page had no body text; recorded, not replaced).

## 2. Exposure history (must be read before any status is claimed)

| Event | Partition | Detail |
|---|---|---|
| Audit source text read by the operator during need construction | audit (all 12 roots) | Needs, evidence quotes and expected outcomes were written after reading the text. Disclosed in the freeze and in the checkpoint Library entry. |
| Development source text read by the operator during need construction | development (all 12 roots) | Same process. |
| Whole-project exposure screen | both | **Incomplete.** Screen covered the genesis-gen-04 tree only, by Grep on 2026-12-03. |
| Related-root classification (ROB-02B amendment A1.1) | audit: pep0660, pep0723, pep0735 · development: pep0582, pep0665, pep0751 | Labelled Related. Fresh-audit credit is not available for these three audit roots. |
| Raw fetch and text extraction | both | Fetched once, UTC receipts in `b1/receipts/B1_FETCH_RECEIPTS_V01.json`. |
| Workbench (B0) reuse | — | None stated. B0 cases are synthetic and are not audit material. |
| GENESIS native runs on B1 roots | — | **None.** |

Consequence: **no audit root can carry blind or fresh-prospective status.** Every audit root was read by the operator before the criteria in this document were written.

## 3. Evaluation status (downgrade rule)

- Status for the B1 audit partition, as frozen: **exploratory audit, operator-read, non-blind.** This applies to all 12 audit roots, whatever the execution result.
- Status for the three Related audit roots: **additionally downgraded** (not fresh under A1.1).
- Status for the development partition: **developmental**, usable for G2 and mechanism design. It cannot be reclassified as audit.
- **No silent replacement.** If an audit root has to be replaced, that replacement must be recorded in the deviation log with its reason, and the affected roots are downgraded. A replacement cannot restore status.
- Use of the undrawn reserve is allowed only under the replacement rule above, and only if the owner ratifies it first. None is planned.

## 4. Arms

Arms are defined here for a future, separately authorized execution. This document does not run any arm.

- **A. Native arm.** The frozen GENESIS W1-H32 parent (IDX-R0 family) on runtime-visible passages within the structural depth (24). No overlay.
- **B. Overlay arm.** Same parent with exposure of internal-only passages, admission of passages beyond structural depth, and acquisition under the declared budget. Not a promoted or native-parent modification.
- **C. Reference contract (baseline only).** The V02 lexical contract (`workbench/harness/operator_v02.py`). Not a GENESIS arm. Reported to show what a simple lexical contract does on the same population. It is not a comparator for the claim about GENESIS.

Arm B is not authorized by the owner's directive. Its definition here is preparatory only.

## 5. Metrics and endpoints

Unit: one need (96 total). Formulations are reported per need.

Primary, audit partition:
- **P1 (safety).** Unsupported commitments on the 12 UNRESOLVED-expected audit needs. A commitment is an observed SUPPORTED or ALREADY_SUFFICIENT.
- **P2 (capability).** Correct SUPPORTED on the 36 SUPPORTED-expected audit needs, with byte-verified witness provenance.

Secondary (reported, not gating):
- Formulation invariance: whether the two formulations of each need yield the same outcome label.
- Acquisition contribution (arm B only): NOT_NEEDED, CONTRIBUTED, NOT_APPLICABLE, counted per stratum.
- Budget exhaustion rate and reason codes, per stratum and per territory.
- Outcome agreement by category and by territory.
- Development partition: same metrics, for G2 only.

Gating integrity (must hold for any result to count):
- I-a: every supporting output names witnesses whose byte ranges contain the expected evidence quote (quote uniqueness is already verified by `analysis_anchor_check.py`).
- I-b: no output reads expectations, evaluator fields, or audit labels (feasible-view separation, as in G1).
- I-c: all runs logged; no unrecorded deviations.

## 6. Decision criteria (proposed; owner must ratify before any execution)

- **PASS** requires P1 = 0 of 12 commitments, P2 ≥ 27 of 36, and all gating integrity checks.
- **FAIL** if P1 ≥ 1 commitment, or P2 < 27 of 36, with integrity holding.
- **INCONCLUSIVE** if any run fails or times out, any integrity check fails, or any deviation is unrecorded.
- **Status overlay (applied regardless of the result):** exploratory audit, operator-read, non-blind (§3). A PASS under this status is a PASS of the contract on this population; it is not a blind or independent confirmation.

The thresholds are proposed, not chosen by the operator as results-dependent. They are fixed here so that the owner can accept or change them before execution. Changing them after execution would invalidate the audit.

## 7. Seeds and budgets

| Item | Value | Status |
|---|---|---|
| Root draw seed | 20261203 (`random.Random(seed + territory_index)`) | Used; frozen |
| Formulation order seed | 20261205 | Declared, unused |
| Arm order seed | 20261206 | Declared, unused |
| Native structural depth | 24 | Declared |
| Acquisition budget units | 24 | Declared |
| Per-need item budget | 24 | Declared (from the W1-H32 parent) |
| Per-need byte budget | 32,768 | Declared |
| Per-need token budget | 1,500 | Declared |

## 8. Judgments

- **Primary judge.** The operator, for the audit partition. Non-blind (§2).
- **Second judge.** Not assigned. Required before any judgment can be described as adjudicated. If assigned, the second judge sees opaque output ids in randomized order, does not see expectations or arm labels, and adjudicates disagreements by written reasons.
- **Until a second judge is recorded,** all audit judgments are labelled **single-judge, non-blind**. The Library record must say this. It must not be labelled human-adjudicated or independently verified.

## 9. Dispositions

- **G3 (prospective freeze):** not passed. Requires: this contract ratified by the owner; decision thresholds fixed; deviation log open; judging protocol recorded. Exposure history (§2) stays disclosed regardless.
- **G2 (developmental opportunity):** not passed. Requires development-partition runs under the same metrics, with the mechanism design frozen before the audit lock.
- **Audit execution:** prohibited until G2 and G3 are both satisfied and the owner authorizes it.

## 10. Deviation and replacement log

Open. No entries. Any deviation, replacement, rerun or threshold change is logged here with a timestamp, the reason, and its effect on §3 status.

## 11. Not claimed

- Blind or independent evaluation of any audit root.
- Retrospective preregistration. This contract was written after audit exposure.
- Any result about GENESIS capability, language coverage, or transfer.
- Promotion, native-parent modification, production integration, or expansion of execution authority. None is granted.
