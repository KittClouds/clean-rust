# ORRÆA · Dynamic Context Weaver

**Implementation:** [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs)

## 1. Boundary Revalidation & Focused Interval Selection

Before materializing text excerpts, `weaver::weave_context`:
1. Starts from `confluence.ranked[offset..]` (tracking unique sources via `ResRevKey` and crediting `per_family_limit` once per unique source revision rather than once per chunk).
2. Re-reads every target record through `db.read_record(actor, &rec_ref)` and checks `db.get_resource` currentness against `AccessPolicy::CurrentOnly`.
3. **Sub-Document Preference (`focused_spans`)**: When a `(key, revision_id)` group has both full-payload root candidates (e.g., `NumericalPlug` `ResolutionKind::Session`) and narrower sub-document hits (`ParagraphMessage`, `SentenceObservation`, `Occurrence`), the Weaver selects the focused intervals + compact first-line header anchor (`header_line_span`) instead of swallowing focused intervals inside a multi-kilobyte root payload. `SourceHandle::total_bytes` continues to record the complete resource length for follow-up `ContextEnvironment::slice_utf8` inspection.
4. **Query-Aligned Paragraph Windowing (`select_query_aligned_spans`)**: When only a full-revision span exists and its payload exceeds `soft_per_block_bytes` (derived from `eff_budget_bytes` divided across `target_items`), deterministic paragraph scoring selects the session header anchor plus highest query-term density turns (or balanced lead + tail turns on zero-lexical-overlap semantic hits) using exact verified UTF-8 byte ranges.

## 2. Rank-Preserving Budget Packing & Exact Pagination

- Formats `temporal_label`, lifecycle/currentness flags, and negation/qualifier flags (`not `, `never `, `no longer`, `retracted`, `superseded`, `if `, `unless `) onto each `ContextBlock`.
- Enforces `OutputBudget::max_items`, `max_bytes`, and optional `max_estimated_tokens` (`estimate_tokens(&b.source_excerpt) + 16`):
  - If a high-rank block crosses remaining byte/token limits after at least one block is kept, the Weaver attempts compacting that block into remaining headroom (`>= 320` bytes) cleanly at a UTF-8 boundary, and otherwise halts packing (`break`) rather than leaping over high-priority rank #2/#3 evidence to pack tiny low-rank filler.
- `ContinuationToken::cursor_offset` advances strictly past the highest `ordered` position already materialized (`offset + last_kept_ordered_pos + 1`) so paginated follow-up requests never duplicate delivered sources.

## 3. Tokenizer Honesty

`tokenizer_kind` is explicitly stamped `"heuristic_whitespace_and_chars_estimate_not_model_exact"` so heuristic word/char estimates (`words.max(bytes.div_ceil(4))`) are never mistaken for model-exact tokenizer counts.
