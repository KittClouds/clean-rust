# Phase 4 integration contract: deferred items from OSG-E0

Status: recorded, not implemented. This contract lists what E0 deliberately does not do. Phase 4 takes these items up as a separate piece of work, with its own fixtures and receipts. It does not extend the E0 experiment.

The owner's final disposition (see `E0_FINAL_CONTRACT.md` §6) records these as the Phase 4 contract, not as E0 scope.

## 1. Deferred items

### 1.1 Dependency reassessment through derivation

**Not in E0.** E0 judges dependency only on the satisfaction of a declared necessary obligation path, and on a declared prior-justification basis. It does not re-derive anything.

Phase 4 must:
- follow the justification and rule graph (the engine's `Justification` records and their input literals and evidence IDs);
- recompute every derived proposition that depends on a quarantined or superseded evidence ID;
- recompute the dependent obligations and paths, and any actions that were justified through them;
- report each affected action as `escalate`, `audit_warning`, or `logged_review`, under the same severity rules as E0.

### 1.2 Multi-level supersession

**Not in E0.** E0 accepts one level of supersession. A chain (a target that is also another supersession's `by`) is rejected as `unsupported_chain`.

Phase 4 must define:
- chain resolution, and the order-free rule for resolving it;
- transitive invalidation: the engine already propagates supersession through provenance ancestors in its `SupersedeSource` event, and Phase 4 must decide whether E0's transition model reuses that or replaces it;
- ambiguity rules for branching chains;
- an acceptance test set comparable to the E0 single-level set.

### 1.3 Re-evaluation when a collision resolves

**Not in E0.** E0 quarantines every copy of a collided ID and does not reconsider the ID later.

Phase 4 must define the transition from quarantined to admitted, for example when an owner resolves a collision. It must decide whether that is an explicit resolution event, in keeping with the explicit-transition rule in v03r1, and what happens to dependent actions that were escalated.

### 1.4 Operational escalation transport

**Not in E0.** E0 records an `ESCALATE_COLLISION` disposition and a review record, but no transport.

Phase 4 must define:
- where review records are delivered (owner queue, Library registration, or ticketing);
- who may acknowledge or close one;
- whether an escalation blocks execution, or only raises it for review;
- retention of review records under the metadata-only rule.

### 1.5 Authority cascades

**Not in E0.** E0 models one transition authority and its revocation. It does not model dependent authorities or cascades from one authority to another.

### 1.6 Time-based re-evaluation

**Not in E0.** E0 evaluates at one logical time per fixture. Validity windows that open or close between evaluations are not re-run.

## 2. Interface that E0 hands to Phase 4

Phase 4 receives the following from E0, unchanged:

- the **review record** (`E0_FINAL_CONTRACT.md` §2): evidence ID, identity classes with raw digests and actual observation timestamps, occurrence counts, propositions, severity, and bases;
- the **identity contract** (`IDENTITY_CONTRACT_v03r1.md`), which Phase 4 must not weaken;
- the **RE-v03 rendering contract**, which is closed and must not be extended silently;
- the **fixtures** (`../fixtures/osg_e0_final_fixtures_v01.json`), as the regression baseline. Phase 4 must keep every E0 expectation that does not depend on a deferred item.

## 3. Acceptance for Phase 4

Phase 4 is accepted when:

1. Every deferred item in §1 has its own pre-registered fixtures, written before the run, with a negative control.
2. The E0 fixture set still passes, except expectations that depend on a deferred item and are restated in a new version.
3. Every new escalation has an audit record with actual timestamps and raw digests.
4. The engine remains unchanged, or any change is recorded as a separate, owner-approved contract.

## 4. Not requested here

No implementation, no new fixtures, and no engine change are made in E0 for any item above. Nothing in this document is a commitment to deliver it.
