# GF1 Successor Semantic Interface · Draft v01

**Campaign:** ff-ub-greenfield-00-v01  
**Disposition:** design only; not sealed for execution  
**Parent:** accepted GF0-A synthetic composition  
**Qualification:** HOLD

## Compatibility and versioning

GF0-A source and contracts remain immutable. This document proposes a separate GF1 interface; it does not alter GF0 types, semantics, binaries, tests, or receipts. The proposal is not an OWNER:GO and authorizes no model contact, population generation, fitting, or evaluation.

GF0 maps unavailable terminal evidence and unavailable observers to BLOCKED. GF1 changes this: operational or evidence unavailability maps to an explicit UNKNOWN reason. BLOCKED is reserved for witnessed world obstruction with a complete action inventory.

## Request-bound observations

Every observer result is an envelope bound to:

- campaign and execution identity;
- opaque request identity;
- world-state revision and public state digest;
- candidate-menu digest and order digest;
- observer identity and exact configuration digest;
- feature ABI digest, including model, tokenizer, extractor, checkpoint, scaler, precision, and feature-order identities;
- observation sequence and provenance receipt.

Composition rejects mixing envelopes whose request, state revision, public state digest, menu identity, or ABI do not match the active request. An invalid or stale envelope produces UNKNOWN with a reason and evidence references; it never silently falls back to a compatible-looking result.

The cache key must include request identity, state revision, public state digest, candidate-menu digest, observer configuration digest, and feature ABI digest. Candidate identity is an occurrence identity, not a premise string or slot number. The same digest is required for Q/N agreement.

## Proposed observation and terminal types

Observer outcomes:

- SELECT(candidate occurrence)
- STOP
- UNAVAILABLE(reason)

UNKNOWN reasons include observer unavailable, terminal observation unavailable, terminal witness unavailable, invalid witness provenance, stale or mismatched request/state/menu/ABI, invalid candidate identity, neutralization unavailable, observer disagreement, agreed STOP without terminal proof, cycle detected, and rollout limit reached.

Terminal propositions:

- GOAL_REACHED
- NO_APPLICABLE_CONTINUATION
- NO_WITNESS_SUPPLIED
- EVIDENCE_UNAVAILABLE

A terminal witness binds the exact request, state revision, public state digest, and complete action-inventory digest. It also carries a source identity, source version, source artifact digest, scope, issuance time/sequence, and verifiable provenance proof. The independent verifier and trusted-source roster must be frozen before any model-facing run. If the environment cannot verify provenance, the witness is unavailable and the result is UNKNOWN.

## Result ontology

- CONTINUE_CANDIDATE(candidate): Q and public-N select the same in-menu occurrence using compatible, current observations. This is a supported proposal, not proof that the action is correct.
- COMPLETE: permitted only with a valid, non-contradicted GOAL_REACHED witness.
- BLOCKED: permitted only with a valid NO_APPLICABLE_CONTINUATION witness that attests a complete action inventory and confirms no applicable action exists.
- UNKNOWN(reason): used for missing/unavailable observations, unavailable or invalid witnesses, stale identities, contradictions, disagreement, or other insufficient information.

No witness supplied is different from evidence unavailable. With no witness supplied, a valid matching Q/N candidate may be returned as CONTINUE_CANDIDATE. If either observer or terminal evidence is explicitly unavailable, return UNKNOWN with that reason. Two STOPs without a valid terminal witness return UNKNOWN(AGREED_STOP_WITHOUT_TERMINAL_PROOF).

## Precedence and contradiction handling

1. Validate envelope identity, declared observer configuration, feature ABI, menu membership, and witness provenance.
2. If any required observation is unavailable or any required identity/provenance check fails, return UNKNOWN with the specific reason.
3. If valid evidence conflicts, return UNKNOWN(TERMINAL_OR_ACTION_CONTRADICTION) and retain all witness references. Do not select a precedence winner.
4. A valid, non-contradicted GOAL_REACHED witness yields COMPLETE.
5. A valid, non-contradicted NO_APPLICABLE_CONTINUATION witness with a complete inventory yields BLOCKED.
6. With no terminal witness, matching valid Q/N selections yield CONTINUE_CANDIDATE.
7. All remaining cases yield UNKNOWN with a specific reason.

Contradictions include GOAL_REACHED and NO_APPLICABLE_CONTINUATION for the same request/revision, a selected action against a complete-inventory no-action witness, or a selected action at a state independently witnessed as already complete. Witnesses for different revisions are stale, not competing evidence.

## Public neutralization

GF1 uses a proposed N-PUBLIC v1 interface. The original native N implementation remains preserved and is not modified. The historical family-coordinate alias recipe is not the public serving path and is not invoked by this proposal.

N-PUBLIC may read only the public packet, public candidate menu, opaque request identity, state revision, and a frozen public alias vocabulary. It may not read family IDs, construction roots, split labels, correctness, target labels, hidden graph annotations, or oracle fields.

For each request, remove aliases appearing in Current, Goal, any premise occurrence, reserved tokens, and the complete frozen 36-candidate universe from the eligible neutral pool. Rank remaining aliases by SHA-256 over a domain-separated, length-prefixed serialization of the N-PUBLIC spec digest, request identity, state revision, full-menu digest, control index, and alias bytes. Use the first eligible alias for primary N-PUBLIC and the second for a matched alias control. The selected aliases must be distinct and absent from the full public packet/menu. If fewer than two eligible aliases remain, return UNKNOWN(NEUTRALIZATION_UNAVAILABLE); do not relax exclusions or fall back to hidden coordinates.

Alias selection occurs once against the full menu, so 12/24/36 menu views share the same aliases. This keeps the control independent of which candidate subset happens to be scored.

## Frozen substrate binding

The native contract reference is NATIVE-POLICY-CONTRACT-v01.md, SHA-256 9071dd67fa24f3e1200806cb0c2aea29b49d10c4d24e832164dd83f45155d327.

Preserve the recovered feature ABI: question-span mean followed by fact-span mean; 768 dimensions each; concatenated FP32 1536-vector; frozen selector scaler; FP32 inference with TF32 disabled; no encoder/head updates. The recovered encoder revision is f821af159246ab4ac84669d42533281366bc55ab. The frozen moving head SHA-256 is 221713a6e0ea5c4109980d0124669ee2cb5ef90cb00dadfe09323c39a370ed9b; selector scaler SHA-256 is eaec6e806b074ed2b970a893204f14c0ac38f5bd692e25fd276c27de6acdcf95.

The native extraction source uses four input sequences per engine batch, dynamic padding, no truncation, offsets and special-token masks for span pooling. GF1 must bind the exact extractor, tokenizer, runtime, model files, sequence behavior and batch grouping before OWNER:GO. No alternate feature surface, scaling, precision, or checkpoint is permitted in the proposed first run.

## Optimization boundary

Q-first short-circuit is disabled by default. It may be enabled only by a later versioned adapter contract that proves at the native adapter boundary: deterministic/pure Q and N, identical validated request/state/menu/ABI bindings, well-formed in-menu N output, no required N side effects or diagnostics, and acceptance of legacy binary STOP. GF1 typed composition and telemetry always evaluate both observers.