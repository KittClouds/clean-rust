# Graph v0.2 amendment 1 — submission for Chief review

Status: proposed; fitting remains prohibited until Chief accepts exact bytes.
Implementation: `graph_v02.py`; scorer: `score_v02.py`; registry: `registry_v02.py`.
The initial draft modules and the original 540 development cases are retained.

## Content, groups and operator scope

Content is relation, typed roles and literal topic only, without truth or currency.
AND groups have 2–8 distinct members, each a content, operator or nested AND node.
Member order is presentation, not meaning; canonical scoring sorts complete member
expressions. REPORT(AND(P,Q)), AND(REPORT(P),Q), NEGATE(AND(P,Q)) and
AND(NEGATE(P),Q) remain distinct. A source can report shared groups; multiple
sources can refer to one content node. Content evidence intervals may be shared.
Caps: 16 content nodes, 64 operators, 16 groups, eight edges of nesting depth.
Cycles, orphans, dangling members, invented bindings and incomplete membership
are rejected. Every node's evidence must fall inside a constituent reachable from
its root. Unresolved spans remain visible; no silent constituent omissions.

## Attribution, endorsement and source authority

Each reference is `{status, entity_id}`. Status is KNOWN (registered identity),
ANONYMOUS (text specifies an unnamed participant), UNKNOWN (text explicitly
states identity is unknown), UNRESOLVED (compiler cannot bind it), or NOT_APPLICABLE.
These are not interchangeable. UNRESOLVED references require an explicit unresolved
constituent and prohibit COMPLETE acquisition. Source entities may be agents,
records or named sources; arbitrary unregistered names are never invented.

REPORT/QUOTE attribution identifies the utterer/source. Endorsement separately
records ENDORSED/DISAVOWED and whose endorsement it is; UNSPECIFIED has no holder.
Source authority separately records EXPLICITLY_AUTHORIZED/UNAUTHORIZED and the
claimant of that authority; NOT_ESTABLISHED has no claimant. Both annotations are
scoped to that exact REPORT/QUOTE node and its target, not global permissions.
Only explicit source text or prospectively permitted public metadata may license
them. Source authority is a proposed semantic claim, never a world certificate.
An endorsed or authorized report does not establish its embedded event.

## Time

`operator_time` describes when the assertion/report/goal-expression event occurred.
`proposition_time` describes when the embedded proposition is situated. Both have
PRESENT/PAST/FUTURE/UNSPECIFIED/NOT_APPLICABLE. PRESENT is relative to the declared
source-selected observation's reference time, not inferred merely from verb tense
or a current record heading. UNPECIFIED means no licensed time; NOT_APPLICABLE
means the axis has no temporal meaning. Nested explicit times retain their scope;
present reporting never overwrites past content. A present report of a past event
can set REPORT.operator_time=PRESENT and REPORT.proposition_time=PAST, or attach
a HISTORICAL node with proposition_time=PAST. Those encodings are not silently
equated by scoring: the target adjudication must choose an explicit convention.

## Knowledge

NEGATE(P) is negative content, not uncertainty. UNCERTAIN(P) requires a holder
reference. EXPLICIT_UNKNOWN(P) and NOT_STATED(P) each require a record reference.
INSUFFICIENT_EVIDENCE(P) requires an evidence-scope reference. Other knowledge
coordinates are NOT_APPLICABLE; unnamed but explicit scopes may be ANONYMOUS.
Silence creates no epistemic assertion. A named record and evidence collection
are declared `record` and `evidence_scope` entities, not ordinary object arguments.
All four operators retain their attachment target and cannot promote a fact.

## Relation registry

Registry SSA02_RELATION_REGISTRY_1 declares 16 relations and typed roles before
independent authoring. Alongside historical SSA meanings it declares ADVISES
(agent,recipient) and BORROWS (agent,object,lender). OWNS, TRUSTS, ADVISES and
BORROWS have no BANK projection. Ownership does not assert holding; borrowing is
an acquisition event, not perpetual possession. Unknown/unregistered relations
remain unresolved and count as missed acquisition, never as a nearby BANK label.

## Scoring and projection

Root-expression counts include whole conjunction membership and all scoped
metadata; leaf content counts are reported separately. Complete graph exactness
additionally requires every evidence interval, constituent and acquisition status.
Identity renaming and AND member reordering are not errors. Operator order, holder,
record, attribution, endorsement, authority and time changes are meaning changes.
Incorrect current assignments and promotion of the same noncurrent content are
separate measures. An incorrect predicate is not automatically called a scope error.

Only direct present assertions can become proposed current state. Positive
ASSERT(AND(P,Q)) can establish two proposed positives; NOT(AND(P,Q)) cannot
establish NOT(P) and NOT(Q). Reports, goals, history, epistemic and hypothetical
content never become current facts. Projection remains diagnostic and truth-
uncertified. The exact engine binary and its historical artifacts remain unchanged.

## Matched development contract

R1 and R2 must consume identical text, registry, full amended DAG targets and
TRAIN-fit families, in identical seeded order. No operational context, source
authority certificate, action label, family ID or target identifier enters tokens.
Both must emit all amended coordinates and complete conjunction membership.
R1 is a corrected-data flat whole-constituent pooling readout; R2 separately
localizes content and operator nodes, using the same supervised evidence and
attachment targets. Equal parameters, initialization, frozen LFM revision,
optimizer, steps, token exposures, objective weights, capacities and decoding
rules are required. Any deviation must be disclosed rather than hidden.

Proposed first dose: CPU fp32, four threads, seeds101/211, 16 epochs, AdamW lr.001,
weight_decay.01, clipping1, batch1, maximum192 tokens. No adapter. All task means
have separately logged numerators/denominators; contrast weight.1, cosine margin.25.
Both heads use the same contrast pairs. Selection uses family-disjoint development
complete-graph fidelity, incorrect commitments and coverage, with noncurrent/goal
slices reported separately. There is no fresh qualification tuning.

The draft readout.py/train.py currently implement only the earlier unary-chain ABI
and are NOT approved fitting code. They must be versioned/adapted to this complete
DAG before any fit; otherwise the scope contrast would be artificially restricted.
The original 540-case corpus remains development-only; amended targets and added
scope contrasts will be a new manifest, not an overwrite or independent qualification.
