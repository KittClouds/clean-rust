# ORRÆNIX R03 · Native Observatory interface contract v01

Status: **local release candidate; live remote activation pending admitted assets and tool-catalog registration**.

## Operating split

- The R02 worker remains the owner of the existing 36 operations. R03 routes those calls to the R02 executable and preserves the verified `archive_search` output.
- R03 adds seven scientist-facing operations: `lexical_lookup`, `numerical_search`, `recall`, `graph_explore`, `evidence_collect`, `ner_extract`, and `connection_propose`.
- Four new operations use the R03 native worker: Recall, graph exploration, evidence collection, and Notebook proposals. Lexical lookup uses a retained native worker. Numerical search uses the native First Breath adapter. NER has a typed, fixed-schema request but returns an explicit unavailable status until an extraction-only host route is approved.
- No generic capability execution is exposed.

## Identity and permissions

Every operation receives its domain and exact record revision where applicable. The host connection supplies its principal and allowed domains; callers cannot override either in tool arguments. Lexical references are checked against the source registry before return. Graph and evidence operations recheck access to each returned record. First Breath filters the pinned generation against the authenticated host principal and rechecks source revision and digest before source resolution. Source text is excluded by default; numerical source return is opt-in and capped at 16 KiB per request.

The host, not a tool caller, pins the Chrysalis snapshot and First Breath store. Tool output returns the generation identity used. A stale or unavailable generation remains explicitly incomplete.

## New instruments

| Instrument | Contract | Completion and side effects |
|---|---|---|
| `lexical_lookup` | Exact key only; key ≤256 UTF-8 bytes; requires generation ID, revision ID, and SHA-256 of the admitted snapshot. The snapshot is persistent in a retained worker rather than rebuilt per call. | Returns ordered references after current-source authorization. Misses are valid complete results. No canonical entity resolution or writes. |
| `numerical_search` | Requires domain, query ≤4,096 bytes, exact resource/revision/generation, `top_k` 1–128, and `approximate` or `shortlist_exact_refined` mode. Refined mode requires depth 1–512. | One native activation → search → exact resolution → release sequence. Source text is opt-in; max returned bytes 16,384. Store or encoder absence is `unavailable`; stale identity is `stale`; unresolved/unauthorized hits are omitted and marked partial. No fallback to the legacy Plug. |
| `recall` | Explicit unique domains (1–4), query ≤4,096 bytes, and 1–4 distinct lanes among `lexical`, `temporal`, `graph`, `first_breath`; result count ≤32; evidence output ≤16 KiB; graph hops ≤3. | Runs the existing Context Weaver for supported lanes. First Breath uses the exact host-pinned per-domain generation and returns its receipt. Missing or incomplete requested organs make the combined result partial. Continuation is supported for one domain only. No silent lane substitution. |
| `graph_explore` | 1–32 exact revision-bound roots, direction `both`/`outgoing`/`incoming`, hops 0–3, nodes ≤96, edges ≤384, optional typed relation-kind filter. | Returns typed recorded relations and explicit traversal completeness. It does not infer entailment. Read-only. |
| `evidence_collect` | 1–16 exact `(record revision, binding_id)` requests; aggregate source cap 1–16,384 bytes. | Returns exact source-bound spans and per-item status. Refused or stale items remain explicit; read-only. |
| `ner_extract` | Exact source revision and half-open UTF-8 byte range ≤16 KiB, lowercase SHA-256 digest, fixed schema `phoenix-story-boundary-shadow-v1` (11 labels). Callers cannot supply a new label vocabulary. | Currently `unavailable`: R06 exposes a full analysis producer, not an extraction-only remote operation. The frozen Small Arm D bundle remains a proposed candidate, not production-promoted. No substitute extractor runs. |
| `connection_propose` | Notebook-only proposal with subject, object, relation kind, rationale and 1–16 exact evidence bindings. | Writes a working Notebook proposal with a distinct evidence-binding map. It does not publish an authoritative graph edge or promote a claim. |

## Lifeboat resume

`lifeboat_resume.request` is explicitly:

- `capsule`: exact Notebook capsule key and revision.
- `expand_item_ids`: 0–64 exact item IDs.
- `expand_references`: must be `false`; source references are acquired separately through evidence/source tools.
- `reference_excerpt_bytes`: 0–2,048.
- `max_bytes`: optional, 1–12,000; defaults to 12,000.

This removes the prior ambiguity between item expansion and source-reference expansion.

## Shared result semantics

Acquisition results preserve the underlying stage status and use `complete`, `partial`, `unavailable`, `unsupported`, `stale`, `budget_exhausted`, or `denied` where applicable. A valid empty result is complete. An incomplete downstream stage does not erase successful earlier-stage observations. Errors are bounded safe codes; protected record details are not disclosed on refusal.

## Current activation boundary

The local synthetic package exposes 43 tools and passes its qualification receipt. The live connector still exposes the original 36-tool catalog. The current Library generation is BM25F, not an admitted Chrysalis snapshot. No approved persistent First Breath host generation or matching query encoder is configured. NER remains unavailable until an extraction-only route is approved. No live connector cutover or live source read was performed.
