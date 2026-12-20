# Slipstream computational lifetime map — V01

## Boundary

This audit describes the copied RF04/RF05 workspace at the pre-edit identity in `receipts/SLIPSTREAM-PREFLIGHT-V01.json`. The protected parent remains on D: and is not edited. The candidate remains W1-H / IDX-P1; this flight changes only an opt-in query execution path. The compiled representation and persistent generation format are outside the treatment.

## Query-read path

1. `GenEngine::build` constructs the dense runtime index, dictionaries, document metadata, postings and IDX-P1 positional store from the supplied population.
2. `GenEngine::workspace` creates caller-owned `QueryWorkspace`; this owns `DenseScratch` and the menu, pack and output buffers.
3. `GenEngine::acquire_score` calls `DenseIndex::acquire_score_into_planned`, which reaches `search_into_impl` in `kernel/direct_runtime.rs`.
4. The query is tokenized and expanded into ordered `GroupItems`. For each group and expansion, `postings_for(kind)` returns a document-ordered posting slice. Each posting contributes its impact and query weight to that document's group winner. The current implementation visits the full slice and addresses the winner row by `doc_id * stride`.
5. After posting traversal, the same winner rows feed coverage eligibility, tier-2 rare-evidence checks when enabled, candidate-pool selection, positional structural scoring, ranking, menu selection, packing, and evidence extraction. Row data therefore remains live until all downstream operations that need it have finished.
6. The caller may reuse the workspace for later queries. W1-H retains high-water winner capacity across active widths; W1-E is a separately configured reclaiming alternative.

## Current scratch allocation anatomy

For `N` documents and active compact query width `G`, the authoritative W1-H winner representation contains `N * G` `f32` scores and `N * G` `u8` expansion ordinals: `5 * N * G` logical payload bytes, before vector capacity and allocator overhead. For non-compact/additive queries the existing fallback has full-width winner-kind and quality arrays. These are measured as implementation allocations, not as a promise about process memory.

Other scratch remains population-sized in this candidate: document stamps, lexical and coverage scalars, final scores, acquisition tier/coverage fields, and optional diagnostic state. Thus bounding winner rows alone does **not** make the complete workspace O(window size). Touched-document inventory and candidate-output buffers also remain subject to their existing contracts.

## Slipstream lifetime hypothesis and invariant

The candidate execution processes disjoint internal-document ranges in increasing order. For each posting list it keeps one monotone cursor, so each posting is consumed once. Within each document, group order and expansion order remain the same as the incumbent. The local winner row is reused only after the document has been evaluated for eligibility and global admission. Rows retained for global candidates are copied into a bounded survivor store and remain available to every existing downstream reader.

The initial window widths are 256, 2,048 and 16,384 documents. The admitted global pool and survivor rows remain bounded by the existing exact pool limit; a request whose selected pool would exceed the configured window or explicit experimental cap must be refused before traversal. A partial final window is allowed. The default workspace and dense path remain available as the exact comparator and fallback.

## Observable readers and scope limits

The relevant post-traversal winner readers include `structural_score_one`, `select_menu_from_scored`, `extract_pool_evidence`, `extract_menu_evidence`, `pack_direct_into`, and `doc_winners_scores`; optional V3 and shadow instrumentation have additional readers. A windowed path must route every selected candidate to its retained survivor row. V3 entropy/inventory, shadow builds, and explicitly exhaustive unbounded pools are not silently approximated; unless separately implemented and qualified, the windowed entry point rejects those combinations while the incumbent path remains unchanged.

## Inherited evidence (not new measurements)

The parent reports a 100K mixed W1-H winner payload of approximately 4.0 MB at width 8, and a whole-workspace diagnostic in which per-document arrays remain present. Those are inherited measurements and do not qualify Slipstream. The current run will report its own allocator, process, work-counter and latency observations separately.

## Post-implementation addendum — 2026-12-05

The measured successor bounds the score/ordinal winner rows and document-stamp slots by configured window width. It keeps monotone per-group/per-expansion posting cursors and retains exact rows for bounded survivors. Ordinary windowed query observation does not retain a full population winner/touched inventory; an explicit opt-in capture does and is measured separately.

The 1M allocator result is 25,044,840–25,414,760 retained workspace bytes for W256–W16384, versus 74,794,920 bytes for dense. Setup peaks are 43,022,280–43,086,792 versus 74,795,078 bytes. These results bound only a part of the live workspace: remaining scalar and scratch arrays retain a population-sized floor. Thus Slipstream reduces, but does not eliminate, population dependence.

The final window-local stamp epoch fix is required for correctness when local stamp slots are reused. The initial failure and repaired controls are preserved in the resource logs and exactness receipt. See `SLIPSTREAM-WINDOW-EXECUTION-CONTRACT-V01.md` for the final execution contract.
