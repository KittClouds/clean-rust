# Development Evidence-Assessment Contract V02 · RG01 native census

Status: **PREPARED. NOT FROZEN FOR INDEPENDENT ASSESSMENT.** The contract is written before any census output is inspected. The independence requirement cannot be satisfied with the current appointment state, and that is reported as a blocker. It is not relaxed. No census outputs have been produced or inspected. No Pass A, B or C run has occurred.

## 1. Evaluator identity

- No independent evaluator is assigned.
- The second judge (`scientist_2_gemini`, `b1/SECOND_JUDGE_APPOINTMENT_V01.md`) is nominated, not operational. Its owner files and checks are missing. It is outside this contract and is not used here.
- The census operator authors (the Claude Code agent that built the harness, packets and contracts) are not admissible as the independent evaluator. Stage 7 cannot be scored by them under the independence rule.
- **Blocker:** Phase I independent evidence assessment (`CENSUS_V02` §5.3) is unsatisfied. Stage 7 scoring cannot be authorised until an independent developmental assessor is identified and recorded by the owner.

## 2. Exposure declaration

- The 12 development roots are operator-read and developmental (`NATIVE_DEVELOPMENTAL_CENSUS_CONTRACT_V02.md` §2).
- Per-root historical reuse is not established here. Unknown exposure is reported as unknown.
- The census is developmental re-measurement, not a confirmatory set.
- No audit root, audit need, audit formulation, audit judgment or reserve material is read by this contract or its packets.

## 3. Evidence obligations (unchanged from V01)

- The 48 development needs, with their `category`, `obligation`, `expected` and `evidence_quotes`, are identical to `CENSUS_EVALUATOR_DEV_V01`. A field-by-field comparison found 0 differences.
- Obligations present: `NONE`, `q1`, `q1 AND q2`.
- **Open item:** the textual definitions of `q1` and `q2` are not restated here. They must be cited from `b1/ADJUDICATION_PROTOCOL_V01.md` before any stage-7 scoring. This item is not verified in this step.

## 4. Source correspondence requirements

- A quote corresponds to source only if its exact UTF-8 bytes occur at the recorded byte range in the root's source text. Verified: 39 of 39 quotes located.
- Each quote's byte range maps to the set of V02 windows that overlap it. 36 quotes sit inside one window. 3 quotes span two windows and are recorded explicitly as `multi_window`.
- A quote counts as delivered only if every window covering its byte range is delivered. Partial delivery of a multi-window quote is recorded as partial, not as satisfied.
- Byte correspondence is not sufficient for obligation satisfaction. Admissibility is judged by the evaluator under the obligation, as in B1 P1.

## 5. Residual-classification rules

- Failure boundaries are recorded per formulation over stages 1 to 7 (touched sources, scored candidates, admitted inventory, structural selection, menu, delivered evidence, independent assessment). The boundary is observation only and does not assign causality.
- Outcome classes follow `contracts/FACTORED_OUTCOME_CONTRACT_V01.md` (E, B, A, X, G) and the ROB-04 vocabulary (SUPPORTED, PARTIAL, UNRESOLVED, UNSUPPORTED, CONTRADICTORY, INSUFFICIENT, ABSENT, RESOURCE_LIMITED).
- A boundary is not a cause. Causal attribution needs a separate analysis.
- A missed source is recorded as not retrieved, not as absent.
- Unavailable internal observations stay unavailable (for example, the pre-depth admitted prefix with masks and qualities, which is only exposed by the excluded NAMR feature).

## 6. Freeze

- The rules above are fixed by this document. The document's hash is recorded in the readiness receipt.
- Any change after census outputs exist voids this freeze and is recorded as a deviation.
