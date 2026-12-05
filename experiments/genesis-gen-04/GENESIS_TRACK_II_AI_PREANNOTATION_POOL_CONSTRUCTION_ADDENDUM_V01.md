# GENESIS Track II AI-Exploratory Pre-Annotation Pool Construction Addendum V01

**Status:** Owner-directed narrow operation; custody route and exact pool-cap binding still required.  
**Recorded:** 2026-11-29  
**Classification:** Track II AI-adjudicated exploratory evidence only; not human-validated ground truth.

## Scope

This addendum operationalizes only the pre-annotation candidate-pool stage. It does not change Track I, the six frozen arms, the 60-slot / six-family Track II design, the descriptive estimands, scoring, budgets, or the AI annotation/adjudication rubric. Owner direction authorizes this stage to be organized under custody; it is not itself a custody grant, custodian acceptance, private-root binding, or permission to bypass existing access control.

The custodian may execute a read-only, fixed retrieval pass for the frozen Track II questions against the approved source snapshot. The pool must combine the anonymized depth-24 returned menus for all six frozen arms and the existing `independent_dense` and `source_discovery` sources. Preserve the established per-query candidate-pool ceiling `min(256, max(64, 16*top_k))` (256 at `top_k=24`, with the documented 96-candidate single-group case) and the annotation-budget cap from `GEN_04_INFORMATION_BOUNDARY_AND_TRACK2_AUDIT_V01.md`. The union can exceed 24; retain the declared unjudged-candidate sensitivity bounds. Do not invent a new cap, sampling method, source weighting, ranking objective, query, or retrieval configuration. The current AI packet validator only records that the annotation budget was applied; it does not implement or identify the cap-selection routine. If the custodian cannot bind the exact previously approved cap procedure and its source identity before retrieval, stop before source/query access and return that exact blocker.

## Pool-only operation

The retrieval process may internally use each frozen system's normal computation to form its fixed returned menu. It must not tune or alter any arm. The pool-building output preserves only the union-membership and source-to-opaque-ID mapping needed for the later blinded evaluation. Do not retain or export numerical retrieval scores, per-source ranks, latency, comparative performance, relevance estimates, or any outcome summary as part of the annotation packet. Keep the arm/source membership map in the custodian-controlled private store until every annotation and adjudication receipt is sealed.

Deduplicate by exact frozen passage-version/span identity without collapsing distinct revisions. Assign opaque candidate IDs. Create two content-equivalent annotator packets, each containing only the frozen query, the opaque candidate IDs, the candidate text/span and minimum source context needed for the registered rubric. Independently randomize candidate order in A and B. Omit arm/source identities, arm membership, retrieval ranks, scores, prior results, forecasts, labels, witness maps, and the other annotator's or adjudicator's output. Retain every unjudged or budget-excluded candidate in the custodian-side pool ledger and report it as unjudged; do not silently call it irrelevant.

The separate adjudicator receives only disagreement records and the minimum query/candidate content needed to resolve them. It receives no source/arm mapping, rank, score, outcome, forecast, original constructor answer key, or annotation outside the disputed case. `UNRESOLVED`, `REFUSED`, and `MALFORMED` remain valid outcomes.

## Access and isolation gate

Before any prospective packet is exposed, the custodian must bind the exact task runner/session class and verify effective denial of filesystem, shell, Library, Notebook, and inter-agent access for both annotators and the adjudicator. A packet-only prompt is not proof of isolation. A harmless synthetic canary may be used to test denial behavior; it must contain no prospective material. Record the actual agent/runtime identity, available tool inventory, denial-test results, packet/prompt hashes, and transfer receipts. If any prohibited capability is available, or a denial test is inconclusive, do not transfer a prospective packet.

Use the smallest private destinations required: one custodian-only source/pool ledger, isolated per-role input/output locations, and one sealed adjudication bundle. The custodian alone performs the post-seal join from opaque candidates to arm/source membership. No annotation/adjudication task may write to or query the Library, Notebook, shared board, filesystem, shell, or another agent.

## Release sequencing and record

This is Gate 1 construction only. It does not execute the six arms for outcome measurement, score any evaluation, reveal results, authorize GEN-05, or open forecast bodies. Gate 2 remains separately closed. The returned custody receipt must bind the exact approved source snapshot, question set, retrieval executable and arm hashes, pool algorithm and cap rule, packet identities, role-isolation evidence, private destinations, and actual operations. Register the resulting evidence by the least-privileged authorized Library route; if that route is unavailable, preserve it in the approved private custody destination and report the missing registration capability rather than substituting a shared Notebook note.

**Current readiness:** no prospective query or source was accessed for this addendum; no pool was generated; no annotation packet was exposed. Current Codex collaboration agents have shared filesystem/shell and connected-tool access, so they do not satisfy this isolation gate without a different, demonstrably restricted task/session mechanism.
