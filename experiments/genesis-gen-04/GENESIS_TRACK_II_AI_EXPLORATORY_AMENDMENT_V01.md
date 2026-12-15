# GENESIS Track II AI-Exploratory Amendment V01

**Status:** Prospective-only amendment, authorized by Owner GO on 2026-11-29  
**Amends:** `GEN_04_DESCRIPTIVE_V02_PROTOCOL.md` (SHA-256 `5544d2f691006b54255258cfb09f72125bd5b3d39d52fff02baa588f5d8e8575`)  
**Scope:** Track II annotation and interpretation only. This amendment does not change Track I, any contender, any frozen configuration, the H1/H2 estimands, or any historical artifact.

## 1. Scientific classification

Track II remains a separate 60-slot natural-prose evaluation, six families of ten slots, using the existing frozen pooling, depth, budget, candidate-source and disjointness requirements. Its labels and resulting comparisons are **AI-adjudicated exploratory evidence**, not human-validated ground truth. They must not be described as human judgments, human validation, or ground truth. They do not enter Track I estimands or alter the descriptive H1/H2 contract.

Track I remains unchanged in full: 120 independent worlds, the six frozen arms, all information brackets and resource regimes, independent world construction, original guards, target-cell weights, and descriptive-only reporting. Its inputs, execution path, and acceptance criteria are not amended here.

## 2. Prospective annotation roles and blinding

Before any prospective Track II pool is constructed, bind four distinct agent instances and their actual model/runtime identities: one constructor, annotator A, annotator B, and a separate adjudication agent. The constructor may not annotate or adjudicate. Each annotator works in a fresh, separate task context and receives the same frozen query/pool content with opaque candidate IDs and independently randomized candidate order. Neither annotator receives the other's outputs, system/arm identity mapping, per-arm rankings, evaluation outcomes, forecast bodies or derived forecast targets. The adjudicator receives the two sealed annotation records and only the query/candidate material needed to resolve disagreements; it receives no arm mapping, outcomes, forecasts, or constructor-side answer keys.

Agent/task-context separation is a process control, not an operating-system access-control claim. Record actual identities and tool/runtime boundaries; do not claim stronger isolation than was enforced. If a task instance can access another role's packet or sealed output through its connected tools, stop and redesign that handoff before exposing prospective material.

Freeze and hash the construction instructions, annotation rubric, annotator prompts, adjudication prompt, model/provider/runtime versions, sampling settings, output schema and randomization procedure before construction. No prompt or model changes are allowed after prospective labels are seen. Do not train, fine-tune, or adapt a model on prospective labels.

## 3. Annotation and disagreement contract

Both annotators independently label every pooled candidate using the existing Track II facets: relevance grade, insufficient-evidence status, ambiguity, attachment requirement, temporal validity and supporting byte spans. Store each annotator's raw response unchanged. The separate adjudication agent reviews every disagreement and may emit a resolution or `UNRESOLVED`; it must not be forced to choose. Agreement cases retain both original labels and are marked as agreement, not silently rewritten as adjudicated observations.

Preserve, at minimum: both raw annotation payloads; the adjudicator's raw payload; every disagreement and resolution status; uncertainty/confidence text and structured confidence if emitted; unresolved, malformed, refused and unjudged cases; opaque candidate/query IDs; input and output hashes; rubric and prompt hashes; model/provider/runtime identities; execution timestamps; and custody/transfer receipts. No result may discard disagreement merely because a downstream metric requires one label.

Report annotator agreement as an AI-agent agreement diagnostic only. Report primary exploratory ranking summaries under the adjudicated labels, with annotator-A-only and annotator-B-only sensitivity, unresolved counts and unjudged pessimistic/optimistic bounds. Keep all Track II results analytically separate from Track I and label every table and conclusion `AI-adjudicated exploratory`.

## 4. Execution and versioning requirements

The existing V02 Track II packet and executable explicitly require human adjudication and must not be used to ingest AI annotations or emit human-qualified fields. Preserve them unchanged. Before a Track II run, produce a separately versioned AI-Track-II schema/adapter and isolated executable (or an equivalent versioned implementation) whose outputs identify `ai_exploratory` adjudication, retain raw role-level records, and cannot emit human-validation or confirmatory classifications. Track I behavior must remain byte-for-byte/configuration-identical to the frozen candidate; any shared-source change requires development verification demonstrating unchanged Track I inputs, guards, estimands and outputs on the frozen synthetic suite.

Run development-only schema, blinding/provenance, disagreement, unresolved-case and reporting tests before any prospective annotation. In particular, prove that the AI packet cannot satisfy the old human schema and that the AI report cannot claim human-validated ground truth. Bind source, executable, protocol, prompts, schemas, preflight receipts and output custody identities by SHA-256.

## 5. Authorization boundary

This amendment records the Owner-authorized Track II method change and authorizes preparation of the amended workflow. It does not fabricate custodian acceptance, forecast custody, agent role acceptance, private destinations, or a separate release binding. Prospective construction or annotation may begin only after the independent custodian accepts the exact flight, confirms the private destinations and access boundary, and the applicable exact-hash release binding is recorded. No contender execution, outcome access, or GEN-05 scoring may precede the applicable execution release. Existing forecast bodies remain isolated from constructors and annotators.

**Supersession:** Only the V02 protocol clauses requiring human Track II annotation/adjudication and prohibiting AI-only Track II evidence are superseded prospectively. All other V02/V02.1 requirements and all historical results remain unchanged.
