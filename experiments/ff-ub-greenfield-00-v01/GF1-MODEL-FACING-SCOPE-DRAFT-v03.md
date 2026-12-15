# GF1 Model-Facing Development Scope · Draft v03

**Campaign:** ff-ub-greenfield-00-v01  
**Stage:** GF1-A, prospective developmental comparison  
**Status:** design only; not OWNER:GO  
**Qualification:** HOLD  
**Principal engineer:** Fabbi  
**Scientific disposition:** GF0-A accepted as synthetic composition only

## Mission and boundaries

Prepare a first prospective, model-facing engineering comparison of the recovered frozen operator. Compare R, Q, public-information-only N, GF-C0 composition, an equal-information deterministic comparator, and a separately labeled privileged graph reference. Measure single-step and bounded multi-step behavior. No fitting is proposed.

GF0-A source and outputs remain unchanged. All model/runtime artifacts, data populations, and future results receive new GF1 identities. This draft does not authorize execution, population generation, model/tokenizer/CUDA contact, fitting, protected evaluation, deployment, or canonical promotion. The consumed R1 truth ledger remains closed.

## Frozen inherited operator

Bind and re-verify the parent FF-UB-53 v02 release, source identities, encoder revision, moving head, selector scaler, tokenizer/runtime, and feature ABI before any later authorization. The native source-recovered contract is experiments/ff-ub-rescue-50-53-r01/NATIVE-POLICY-CONTRACT-v01.md.

Keep the encoder and head frozen. Preserve question-then-fact feature order, 1536-dimensional FP32 vectors, scaler values, candidate ordering, STOP as a separate sentinel, score precision, and existing native R/Q equations. Historical N remains immutable. The public path uses N-PUBLIC v2 as specified in GF1-SEMANTIC-INTERFACE-v02.md; it does not use the family-coordinate alias recipe.

## Prospective developmental population

Proposed minimum engineering panel: 1,536 initial states from three independent construction roots, 512 states per root. Each root has 128 states in each predeclared construction cell:

1. Current already equals Goal.
2. A unique graph-grounded next action exists.
3. Multiple graph-grounded next actions exist.
4. A complete public action inventory exists but no applicable continuation exists.

These are generator strata, not labels exposed to the operators. The adapter receives only the public request and candidate menu. Target path, cell, root, correctness, and privileged graph annotations remain outside the policy interface.

Each state has an ordered 36-occurrence candidate universe and a separate STOP sentinel. Construct matched candidate pairs on relation, rendering template, token-length bin, and Current-incidence status; preserve pair IDs. Add 12-, 24-, and 36-candidate menu views from that same universe, preserving pairs and identity. The neutral alias is selected from the full 36-item menu before menu views are formed.

Root derivation is fixed as follows. Let root_label be ASCII DEV-A, DEV-B, or DEV-C. root_seed = SHA256(UTF8("FFGF1-DEV-ROOT-v01") || 0x00 || UTF8("ff-ub-greenfield-00-v01") || 0x00 || UTF8("GF1-A") || 0x00 || UTF8(root_label)). A request identity is the first 16 bytes of SHA256(UTF8("FFGF1-REQUEST-v01") || 0x00 || root_seed_raw_32 || state_counter_u64_be). State counters run from 0 through 511 within a root and do not encode stratum or outcome. No root label, seed, cell, family, or outcome is passed to an operator. Terminal roots use a distinct FFGF1-TERMINAL-ROOT-v01 domain tag and labels TERMINAL-A/B/C. No sibling renderings or transformed copies cross roots. There is no training partition because no fitting occurs. DEV-A is for interface and construction debugging; DEV-B is for bounded engineering choices; DEV-C is a locked developmental confirmation root, opened once the implementation and comparator are frozen. Inspecting DEV-C consumes it as development evidence; it can never become terminal evidence.

A future terminal panel is proposed at 3,072 states: three new roots ×1,024 states, with 256 states per construction cell per root. It must use a distinct terminal namespace and seeds, be generated only after the candidate/interface lock and a new OWNER:GO, and remain unavailable to all development, debugging, and source selection. Its analysis contract, thresholds, and exposure controls must be frozen before generation.

## Comparators and controls

1. Native R, frozen.
2. Native Q, frozen.
3. N-PUBLIC v2, with primary neutral alias U0.
4. N-PUBLIC alias control U1, selected by the same public-only frozen rule; U1 is sensitivity/control evidence, not a post-hoc choice.
5. GF-C0-Legacy and the GF1 typed successor, both consuming request-bound Q/N observations. GF0-A implementation stays unchanged; a GF1 adapter or wrapper is new source.
6. Same-information deterministic comparator: public-text exact alias match from Goal to a candidate endpoint, requiring a unique in-menu match; otherwise UNKNOWN. It sees only the public packet/menu, has no model feature, family key, or graph access.
7. Privileged graph reference: separate upper-bound reference using the generated full graph and exact transition rules. It is never a policy, is never passed to the adapter, and is reported separately from same-information performance.

Do not execute historical native N's family-coordinate recipe in the public route. If later engineering requires that comparison, it needs a separately defined information boundary and authorization.

## Work sequence

1. Bind parent source and model-file identities by hash only; audit the feature ABI and source tree. No model load during this preparation.
2. Freeze N-PUBLIC serialization, witness schema/trust verifier, action semantics, adapter identity checks, neutral alias controls, and output metrics.
3. After a distinct OWNER:GO, generate and seal the 1,536-state developmental population and its public-only packet/menu projection. Keep graph truth and terminal witnesses in a separately permissioned development reference partition.
4. Implement a new GF1 adapter. Every Q/N result binds request ID, state revision, public-state digest, menu digest/order, observer configuration, and feature ABI. Q-first stays disabled.
5. Materialize one-step features for the 36-candidate universe. Derive 12/24/36 views from the same cached candidate features; never mix outputs across menu digests.
6. Compare R, Q, N-PUBLIC U0/U1, Legacy C0, typed C0, and the same-information comparator on all DEV-A/DEV-B states. Score the privileged graph reference separately.
7. Run bounded rollouts on 384 preselected starts, 128 per root, for at most eight decisions including the initial decision. Each policy gets its own trajectory. Stop on COMPLETE, valid BLOCKED, UNKNOWN, cycle, or the eight-decision cap. Never splice trajectories. Preserve first divergence and every transition proof.
8. Freeze any engineering choice before opening DEV-C. DEV-C is developmental only; it cannot qualify a route or replace future terminal evidence.
9. Produce replayable receipts and a scientist handoff. Stop at GF1-A closeout. Any terminal evaluation, fitting, or deployment needs a separate contract and grant.

## Measurements

For each policy, root, construction cell, and menu size report exact action accuracy; false STOP; false CONTINUE; wrong-candidate rate; coverage; valid CONTINUE_CANDIDATE rate; COMPLETE/BLOCKED/UNKNOWN rates by reason; Q/N disagreement; first divergence; completion and obstruction behavior; rollout length; cycle and step-cap frequency; and compute/resource costs.

The same-information comparator and graph reference remain separate columns. Report all denominators. Developmental results select engineering work only; they are not prospective qualification.

## Stop conditions

Preserve and stop the affected path on parent/checkpoint/scaler/ABI mismatch, invalid or contradictory witness provenance, identity leakage, cross-root contamination, feature-cache misbinding, resource-cap breach, an unauthorized data exposure, or any need to change the frozen scientific object. No automatic fallback to hidden family fields, alternate features, fitting, or terminal data.
## V02 workload accounting correction

V02 supersedes the v01 resource proposal. The v01 estimate counted one encoder-using rollout path, but the scope compares four distinct paths that can diverge: R, Q, N-PUBLIC U0, and GF-C0. Legacy and typed GF-C0 share one candidate trajectory; the U1 alias control is one-step only. The same-information comparator and privileged graph reference use no encoder.

The corrected upper bound is:

- Initial one-step panel: 1,536 states × 216 feature rows = 331,776 rows.
- Four paths: 384 rollout starts per path × 7 additional decisions × 144 feature rows = 1,548,288 rows.
- Total: 1,880,064 encoder input rows, at most 470,016 encoder batches of four sequences.
- Head scoring: 52,224 calls with 64-row head blocks, at most 3,342,336 head rows.
- FP32 feature cache: 11,551,113,216 bytes. With an equal staging copy, 512 MiB output cap, and 4 GiB reserve, required arithmetic storage is 27,934,064,640 bytes; preflight requires 32 GiB free.

These are prospective caps, not measurements or a runtime prediction. Actual counts must be receipted and remain below the caps. No population or model execution occurred during this correction.
