# SSA-02 Graph v0.2 amendment 2

Submitted target implementation: `graph_v03.py`, scorer `score_v03.py`, paired
and family scorer `pairs_v03.py`. Amendment1 remains unchanged, including its
retained tests. Fitting is still prohibited pending Chief exact-byte approval.

All amendment1 structural/source/epistemic/registry rules remain, with the
following canonicalization and accounting corrections.

## Explicit observer clock

Each public input declares `reference_time={value:<timezone-qualified ISO timestamp>,
provenance:PUBLIC_INPUT_METADATA}`. It is observer-visible task metadata, not an
answer. The graph binds it unchanged. PRESENT/PAST/FUTURE are relative to this
clock, not file timestamps, tense alone, source currentness, or a current report.
The final model input adapter must provide this same clock to both arms.

## Unique scoped proposition time

HISTORICAL is removed from serialized operators. A present report about a past
event is REPORT(operator_time=PRESENT, proposition_time=PAST, target=P).
A past report about a present proposition is REPORT(operator_time=PAST,
proposition_time=PRESENT, target=P); neither establishes a current fact.

Each root-to-leaf claim occurrence has exactly one proposition-time assignment.
Shared neutral content may be discussed under different times by different roots;
that does not relocate time onto the content identity. A content-facing wrapper,
or a wrapper targeting an AND group consisting solely of bare content/nested bare
groups, carries its meaningful proposition_time (UNSPECIFIED when unlicensed).
A wrapper targeting another operator or a group with content-facing operator
branches uses NOT_APPLICABLE. The nearest content-facing branches then supply
time. Duplicate assignments and unassigned bare group branches are rejected.
No wrapper inherits currency from a reporting event.

Current proposals require a PRESENT assertion event and PRESENT proposition time
at the canonical content-facing scope. Thus ASSERT(time=PRESENT,
proposition_time=NOT_APPLICABLE, NEGATE(operator_time=NOT_APPLICABLE,
proposition_time=PRESENT,P)) can propose a direct negative. This uses the same
two axes without violating unique assignment. It does not license NEGATE(REPORT(P))
or distribute NEGATE(AND(P,Q)). Chief should explicitly confirm this effective-
proposition-time interpretation of the direct-negative projection rule.

## Unresolved identity linkage

Every UNRESOLVED reference is identified by an `unresolved_identity_links` entry:
operator_id, reference_field, evidence span, and constituent_id. The constituent
must be UNRESOLVED_REFERENCE, and contain that exact span. The span must lie
inside the named operator's evidence. The set of links must match the unresolved
reference coordinates exactly, without duplicate links or unrelated gap credit.
Linkage is scored separately and is part of strict graph exactness. Anonymous
and explicitly unknown sources remain distinct and do not require artificial
unresolved links. All unknown material remains visible.

## Registry reconciliation

The complete declared nonprojectable relation list is OWNS, TRUSTS, ADVISES,
BORROWS, REQUESTED and TRANSFERRED (`registry_v02.NON_BANK`). The first four
are primary non-BANK semantic coverage; the last two retain historical SSA event
meanings without a direct BANK observation-slot projection. No listed relation
is mapped to current holding, consent or permission merely to fit BANK.

## Paired and family scoring

`pairs_v03.pair` requires typed referent correspondence, both strict graphs correct,
and exact changes/invariances in canonical meanings, evidence, constituents and
identity linkage. Identical wrong answers cannot earn pair credit. Reference
clock is retained in semantic pair signatures. `pairs_v03.families` reports exact
whole-family outcomes and fixes family as the resampling unit. No dependent
paraphrase row is called an independent sample.

False promotion counts exclude current proposals already supported by the
reference: a correct current fact appearing alongside a report of the same fact
does not become a false scope error. Incorrect current assignments are still
reported separately. Conditional action diagnosis remains separate from semantics.

## Dependency and fitting gates

Amendment2 deliberately imports retained `graph_v02.py`, `graph.py`, `score_v02.py`
and `score.py` helpers. Freeze must bind their hashes along with all transitive
selected-source dependencies; none is an unbound runtime compatibility shim.

The shared full-DAG readout prototype `dag_readout.py` can emit content, operator,
AND, node attachments, group membership, source/holder identity, both time axes,
and evidence. It is currently wired to amendment1 and is not authorized fitting
code. It will be adapted/versioned to accepted amendment2 before the matched
prefit manifest. The chain-only draft will not be used for the architecture test.
Both arms must retain equal node limits, objective/exposure, optimizer and seeds.

The original 540 development cases and all SSA-01 bytes remain unchanged. New
accepted targets, clock metadata and required scope/time contrasts will use an
independent development manifest. No model, challenge input or reference has
been contacted, and no architecture result is being claimed by these tests.
