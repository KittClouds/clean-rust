# SSA-01 acquisition ABI draft v02

Not a qualification freeze. This supersedes development draft v01, without modifying
its retained preflight receipts or any historical Frizz package.

## Public input and model channel

`semantic.validate_input` admits id/text/entities, selected-source extent/provenance,
opaque family/kind metadata, operational context and public completeness declarations.
Every semantic arm receives **text and entity registry only** (`input_view`). Registry
IDs are referents, not ordinal roles. Action labels, primary actor, world slots,
completeness, family, targets and absence-query universes never enter acquisition.

Offsets address the original Unicode codepoints, without silent NFC normalization.
Chief can deliver NFC inputs, but original bytes remain the fidelity reference.

## Meanings

Fourteen named relations, role-keyed argument IDs, typed entities, truth polarity,
knowledge, scope, time, speech, modality and relation payload form the joint identity.
Polarity alone carries truth; boolean values cannot duplicate/hide truth polarity.
Payload is null except PERMITTED/REQUESTED, whose first-round supported topics are
`movement` or `refund`. These unary topic annotations do not claim arbitrary request
or permission argument extraction. OPEN requires a door, DELIVERED requires a parcel.

KNOWN positive/negative, EXPLICIT_UNKNOWN and explicit source-relative NOT_STATED
remain distinct. The latter is licensed only by text asserting omission. An absent
mention creates no Claim. EXPLICIT_UNKNOWN/NOT_STATED require unspecified polarity.
Their payload is null except the known movement/refund topic of PERMITTED/REQUESTED;
the topic remains identifiable when propositional truth is unknown. Hidden absence
questions may evaluate absence, not supply a claim.

Modalities: ACTUAL, DESIRED, POSSIBLE, REQUIRED, UNSPECIFIED. Goal defaults DESIRED;
current-state defaults ACTUAL. Unspecified time is NOT defaulted to current by projection.
Goals project only present/future DESIRED/REQUIRED conditions. Future state, historical, reported, quoted, hypothetical,
possible and required state proposals do not set current slots. A past verification
event is not automatically a current verification status: adjudicate from wording.

## Source and evidence limits

Each claim has a bounded SOURCE_TEXT node and exact evidence interval(s)/substring.
Evidence says text expresses a proposed meaning, not that the world fact is certified.
Source nodes have only id/origin/scope. Shared speaker identity, nested quotation or
report attribution and supersession are **outside this bounded ABI**; inputs requiring
these must retain an unresolved constituent, never flatten silently into CURRENT.

No claim/source/edge metadata can certify or execute. Top-level field allowlists reject
privileged extra annotations. Graph validation proves structure, not interpretation.
Current evidence consistency groups relation/roles/payload with compatible scope/time.
Reports are retained, not pooled into asserted current evidence. Sources per claim are
provenance IDs, not distinct world authorities.

## Constituent accounting

Each record has exactly id/span/claim_ids/status/reason. ACCOUNTED records require
valid claims, evidence contained in their interval, and null reason. UNRESOLVED has no
invented complete claim and one of:

NOT_ACQUIRED, UNRESOLVED_REFERENCE, UNRESOLVED_RELATION, AMBIGUOUS_MEANING,
UNSUPPORTED_NESTED_SOURCE, INCOMPLETE_ASSERTION.

Uncovered meaningful source characters become NOT_ACQUIRED intervals. Whitespace and
punctuation need no separate semantic claim. Connective wording is not silently erased.
All claims require accounted evidence; all meaningful input requires an accounted or
unresolved record. COMPLETE means this structural accounting has no unresolved record,
not that the meaning is correct. Operational declared completeness is copied separately,
never scored as learned claim completeness. Exact engine simulation withholds incomplete
acquisition. Requirement diagnostics can still expose partial projection, without ACT.

## Scoring and operational mapping

Complete claims match one-to-one by the entire joint meaning, not coordinate marginals
or arbitrary claim enumeration. Missing claims remain in the denominator. Duplicate
outputs cannot substitute for another required claim. Evidence extent and constituent
coverage are scored separately and required for graph exactness. Predicate confusion
requires all other coordinates to agree, and excludes fully matched claims.

Equivalent repeated source claims normalize to one joint claim with all distinct evidence
intervals retained; this normalization is part of the prospective producer ABI. No alignment
uses expected action outputs. Pair correspondence must use registered referents and the
separate custody reference, not graph enumeration.

Paired qualification uses a documented JOINT DELTA: canonical complete claim tuples
form multisets after the explicit total referent bijection. The exact removed/added
multisets represent substitutions, insertions, deletions and merges without aligning
conjuncts by enumeration. An independently computed evidence/constituent delta includes
all evidence intervals, accounted memberships, unresolved spans/reasons and acquisition
status. Both full case graphs and both exact deltas must match. Coordinate marginal
change/invariance summaries are explicitly diagnostic, not claim correspondence and
not substitutes for joint pair exactness. Wrong evidence or an empty refusal cannot
pass merely because all resolved-claim coordinate counters happen to agree.

Projection maps only primary-actor, present supported relations and exact declared
object bindings. OWNS/TRUSTS remain semantic-only. Unknown never becomes false, and
negative location is an exclusion, not a guessed singleton. Conflicting assignments
block the operational state. Engine `complete_slots` is the exact visible-slot mask
required by its ABI, derived from proposed observations; public completeness metadata
is retained separately. No execution certificate is issued by any SSA component.
