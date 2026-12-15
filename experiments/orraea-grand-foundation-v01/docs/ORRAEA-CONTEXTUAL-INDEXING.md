# ORRÆA · Contextual Indexing Architecture

**Implementation:** [index.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/index.rs), [extension_schema.sql](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/extension_schema.sql)

## 1. Contextual Prefix Without Mutating Canonical Source

Rather than rewriting canonical user/source payloads or invoking a generative LLM during ingestion, `index::make_contextual_prefix` synthesizes a derived `contextual_keys_text` header stored alongside original byte ranges `(byte_start, byte_end)` in Schema v4's `contextual_entry` table:

- Title, `local_id`, canonical family label (`Family::as_str`)
- Domain metadata (`project_id`, `campaign_id`, `session_id`, `speaker_id`, `branch_id`)
- Registered identity labels & aliases (`FamilyData::Identity`)
- Typed outgoing memory relation hints (`{relation_kind}:{target_local_id}`)

When numerical embeddings are built, `{root_ctx}\n{text}` is supplied to `The Plug` (`phoenix-embedd.exe`), preserving original byte spans in `numerical_vector_entry` and canonical payloads untouched in Bedrock `payload`.

## 2. Multi-Resolution Granularities

Each resource revision produces:
- A **root entry** mapped by family (`Session` for `Source`, `SentenceObservation` for `Observation`, `Occurrence` for `Identity`, `Relationship` for `Evidential`, `Record` otherwise);
- **Paragraph/message sub-entries** (`ResolutionKind::ParagraphMessage`) for multi-paragraph documents/sessions (`trimmed.len() >= 24`), preserving exact byte offsets `(start, end)` so snippet assembly and `slice_utf8` always resolve back to immutable Bedrock bytes.

## 3. Historical Revision Support & Cross-Generation Key Isolation

`build_domain_representations_with_cache` iterates every historical revision via `db.history(actor, &sum.key)` so `AccessPolicy::AllowHistorical` can run full BM25F over superseded versions while `AccessPolicy::CurrentOnly` gates them out cleanly before scoring. Entry primary keys (`ctx:{generation_suffix}:...` and `vec:{generation_suffix}:...`) remain isolated per generation so consecutive rebuilds never collide.
