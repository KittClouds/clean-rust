# OSG-E0 v03 evidence contract: identity, rendering equivalence, and explicit transitions

Version: `v03`. Status: pre-registered with the v03 fixtures before the first v03 checker run. Implemented in `../checker/`, outside `osg_engine`. The engine is unchanged. This contract does not authorise production use.

Supersedes, for identity and transitions only, the v02 contract (`../../v02/contract/SEMANTIC_FINGERPRINT_CONTRACT_v02.md`). v02 is unchanged. The sfc-v02 fingerprint is unchanged and is no longer used for any replay decision.

Source: an owner `OWNER:GO` note selecting normalised identity for the v02 failure B09, with six refinements. Each refinement is stated below as a numbered rule (R1 to R6).

## 1. Rendering-equivalence contract RE-v03 (refinement 6)

RE-v03 is the only rendering equivalence. It is declared per contract, not inferred from the data.

`render3(span)`:

1. Split on Unicode whitespace and join with one ASCII space.
2. If the result ends with a single full stop `.` that is not part of a `..` run, remove that final `.` and trim trailing whitespace.
3. Nothing else is changed.

Consequences:

- Whitespace runs, leading and trailing whitespace, and a single terminal full stop are rendering-only. This is the permitted variation in B09.
- Any other punctuation is meaningful and is never stripped. Examples: `?`, `!`, `;`, `:`, interior commas, decimal points in numbers such as `1.5`, and `..`.
- Abbreviations are not special-cased. `e.g.` renders as `e.g`. This is a declared limitation.
- No universal punctuation stripping is established. The rule names exactly one punctuation class.

## 2. Identity-bearing fields (refinement 2 and 3)

Two ingest records sharing an evidence ID are **replays** only if every identity-bearing field agrees. Identity-bearing fields are every field of the record except three:

- the raw span text, which is compared through `render3` only;
- `content_digest`, which is derived from the raw span and is kept for audit (see §5);
- `lifecycle_status`, which must be `Active` at ingest (see §4).

So identity covers: proposition, polarity, epistemic status (modality), applicable window `from`/`until` (temporal applicability), scope, source identity and revision (attribution), provider, origins, provenance ancestors, dependence groups (provenance), `ancestry_known`, evidence authority class (authority), integrity status (integrity), `observed_at`, and provider-local features.

Set-valued fields (origins, ancestors, dependence groups) are compared as sets. Their order is not identity-bearing.

**sfc-v02 alone never establishes replay.** The fingerprint is a claim-content summary and does not carry scope, provenance, modality, attribution, authority, or integrity. A replay decision requires the full identity comparison above.

## 3. Evidence-ID reuse (refinements 2 and 5)

For each evidence ID, over the valid record events (those that pass §4):

1. **All events agree on identity** (one identity class). This is a replay group of size n. Admit one copy and count n−1 idempotent replays.
   - The admitted copy is the **representative** with the lexicographically least raw span among the group. The choice is order-free: it depends on content, not on arrival.
   - Every distinct raw digest in the group is kept in the audit (§5).
2. **Two or more identity classes:** this is a **genuine identity collision**. Quarantine **all** valid events with that ID, including identical copies. Order-independence is the reason (refinement 5): the outcome must not depend on arrival order.
   - A collision diagnostic is kept for each class: raw digests, sfc-v02, and the identity fields that differ.

Rendering-equivalent but not identity-equal events are a collision, not a replay. Example: `Y.` and `Y?` are different under RE-v03 and collide.

## 4. Explicit state transitions (refinement 4)

Lifecycle and authority changes happen only through explicit transition events. They never happen by implicit replacement.

- **Records must arrive `Active`.** A record carrying lifecycle `Superseded` or `Withdrawn` is rejected as `implicit_lifecycle_change`. Its ID is still evaluated for collisions among the other records.
- **Transition events** are separate items in the ingest stream:
  - `supersede(target, by)`: `target` becomes `Superseded`, and `by` must be an admitted record whose `source_revision` is strictly greater than the target's.
  - `withdraw(target)`: `target` becomes `Withdrawn`.
  - `revoke_authority`: the transition authority becomes `Revoked`, via the engine's own `RevokeAuthority` event.
- Validity is decided on the whole ingest set, so it does not depend on arrival order. The rules:
  - Identical transitions are idempotent. A transition that conflicts with another on the same target makes all of them invalid (`ambiguous_transition`).
  - A transition whose target is absent, quarantined, or rejected is invalid (`target_absent_or_quarantined`).
  - `self_transition` is invalid.
  - `not_newer_revision` is invalid for supersession.
  - **Single-level only.** A transition is invalid (`unsupported_chain`) if its target is also the `by` of another transition, or its `by` is also a target. Multi-level supersession is a future investigation, not part of v03.

## 5. Raw digests and audit (refinement 1)

- `content_digest` on every admitted record is `BLAKE3(raw span bytes)`, never normalised.
- For each replay group, the audit keeps the set of distinct raw digests seen, with occurrence counts. This is recorded for integrity review. It is not part of the invariant outcome, because raw bytes legitimately change under span-variant transforms.
- Collision diagnostics keep every raw digest.

## 6. Classification and selection

Unchanged from v02 (`../../v02/contract/...`, §4 and §5):

- In force: lifecycle `Active`, integrity `Verified`, scope match, `from ≤ t ≤ until`.
- Factual contradiction: both asserted (`ObservedConfirmed`), opposite polarity, both in force. Qualified opposition: opposite polarity with at least one qualified record.
- Witness selection: minimum declared priority among satisfied paths. Ties are `AMBIGUOUS_WITNESS`. Undeclared priority is `ESCALATE_UNDECLARED_PRIORITY`.
- New: if the transition authority is `Revoked` or `Prohibited`, the disposition is `BLOCKED_AUTHORITY`. If it is merely not `Active`, the disposition is `NONE`.

## 7. What v03 changes from v02

| Item | v02 | v03 |
|---|---|---|
| Replay test | byte-identical content | identity-bearing fields equal and `render3` equal |
| B09 (trailing period) | collision | idempotent replay |
| Punctuation | not normalised, except sfc-v02's own N | `render3` strips only the terminal full stop |
| Supersession | per-record `supersedes` field | explicit transition events |
| Lifecycle at ingest | any | must be `Active`; otherwise rejected |
| Authority revocation | not modelled | explicit transition event |
| Engine arm | run as-is for comparison | dropped; not needed to answer the v03 question |

## 8. Negative controls (refinement "focused negative controls")

Each of these must be a genuine collision, quarantining both events, whatever the arrival order:

- meaningful terminal punctuation: `Y.` vs `Y?`;
- meaningful interior punctuation: `1.5` vs `15`;
- different scope;
- different provenance (origin);
- different attribution (source identity);
- differing authority class;
- differing integrity status;
- differing modality (epistemic status);
- differing temporal applicability (window).

Positive controls: the B09 trailing-period replay; exact replay; whitespace-only replay.

## 9. Interpretations (for owner confirmation)

1. The admitted copy is the least raw span. It is deterministic and order-free. It is not a claim that the least raw span is "correct".
2. Transition events are separate stream items, not a field on records. This makes them explicit state transitions, as refinement 4 requires.
3. `revoke_authority` is modelled, so authority changes are visibly explicit. Authority-class changes on an evidence record are collisions, not transitions.
4. The chain guard rejects every transition that touches a target and a `by` in the same set, rather than resolving chains. This is conservative. It is order-free.
5. `e.g.` and similar abbreviations are not special-cased under RE-v03.
