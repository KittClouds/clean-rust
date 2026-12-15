# GNRF-V2-FORMAT-SPECIFICATION-V01

Attempt: `genesis-foundry-i-casting-20261205-v01` · Directive `GENESIS-FOUNDRY-I-CASTING-V01` · Stage C-01 (The Mold)

This specification describes the GNRF v2 bytes that the isolated workspace actually writes and reads (`workspace/crates/genesis-core/src/compiled_format/v2.rs`, `native.rs`, `kernel/direct_runtime/binary_v2.rs`). Every offset and width below was read from that source and is exercised by the S01, LONGPROSE and SCALE100K artifacts.

## 1. Identity classes

| Identity | Definition in this format |
|---|---|
| Logical generation digest `generation_sha256` | SHA-256 of the canonical JSON logical manifest (`genesis.compiled-generation/v1`, fields `generation_id`, `configuration_id`, `configuration_sha256`, `multi_field`, `sources`). Unchanged from v1. It is recomputed from decoded v2 metadata on open. |
| Physical artifact digest `H2` | SHA-256 of the entire GNRF v2 file. Supplied by the host as an expected value before any parse. |
| Physical artifact digest `H1` | SHA-256 of the entire GNRF v1 file (`d18490…` for SCALE100K). |
| Section digests | SHA-256 of each section payload, stored in the directory. Checked after `H2`. |

The v1 BLAKE3 section digests are not carried into v2. Integrity of v2 rests on `H2` (host-pinned) plus per-section SHA-256.

## 2. Superheader (40 bytes, little-endian)

| Offset | Width | Field | Value |
|---|---|---|---|
| 0 | 8 | magic | `GNRF0002` |
| 8 | 4 | version | `2` |
| 12 | 4 | header length | `40` |
| 16 | 8 | total file length | exact file length |
| 24 | 4 | section count | `2` |
| 28 | 4 | directory entry length | `72` |
| 32 | 8 | required capabilities | `1` (bit 0 = this state layout). Any other value is refused. |

## 3. Section directory (2 entries × 72 bytes, starting at offset 40)

| Relative offset | Width | Field |
|---|---|---|
| 0 | 4 | section id: `1` metadata, `2` state (must equal entry index + 1) |
| 4 | 4 | flags (must be `0`) |
| 8 | 8 | payload offset (artifact-relative, 8-byte aligned) |
| 16 | 8 | payload length |
| 24 | 8 | record count (`document_count` for both sections in this version) |
| 32 | 4 | record width (must be `0`: variable-width records) |
| 36 | 4 | reserved (must be `0`) |
| 40 | 32 | SHA-256 of the payload |

Layout rules enforced by `v2::validate`: metadata begins at `align8(184)` = 184; state begins at `align8(metadata_end)`; the gap bytes are canonical zero fill; state ends exactly at end of file (no trailing data); sections do not overlap; offsets are 8-aligned; section length is bounded by the caller.

For SCALE100K the measured layout is: header and directory 184 B, metadata 10,489,003 B at offset 184, 5 B padding, state 137,574,029 B at offset 10,489,192, total 148,063,221 B.

## 4. Primitive encodings

| Primitive | Encoding |
|---|---|
| integers | fixed width, little-endian (`u8`, `u16`, `u32`, `u64`, `i64`) |
| count | `u64` |
| string | `u32` byte length followed by UTF-8 bytes (strict UTF-8 check on decode) |
| bool | `u8` 0 or 1 |
| option | `u8` tag 0/1, then the value when tag is 1 |
| floating point | not used directly; numerical impacts are stored as their exact `u32` bit patterns |
| raw bytes | `count` then bytes (used for IDX-P1 encoded spans and 32-byte digests) |

No pointers, `usize`, allocator state, `Vec` headers or struct padding are persisted.

## 5. Metadata section (section id 1)

| Order | Field | Encoding |
|---|---|---|
| 1 | metadata tag | `u32` = `1` |
| 2 | generation id | string |
| 3 | configuration id | string |
| 4 | configuration SHA-256 | 32 raw bytes |
| 5 | multi-field flag | `u8` |
| 6 | source count `N` | `u64` |
| 7 | per source, in canonical order | namespace (string), resource id (string), document id (`u64`), revision id (`u64`), content BLAKE3 (32 raw bytes), source byte length (`u32`) |

## 6. State section (section id 2)

The state section is one flat canonical stream. Its order is fixed:

| Order | Field | Encoding |
|---|---|---|
| 1 | state schema tag | `u32` = `1` |
| 2 | external document ids | `u64` vector |
| 3 | document text bytes | `u64` vector |
| 4 | document token counts | `u64` vector |
| 5 | document attribute bytes | `u64` vector |
| 6 | document stale flags | bool vector |
| 7 | lexical dictionary | dictionary: `count`, then (string key, `u32` term id) |
| 8 | lexical document frequencies | `u32` vector |
| 9 | lexical postings | `count` terms, each `count` rows of (`u32` document ordinal, `u32` impact bits) |
| 10 | positional state | `u32` namespace count (5); per namespace: `u32` offsets vector, directory `count` of (`u32` term, `u32` start, `u32` count), encoded span `count` + raw bytes |
| 11 | alias dictionary | dictionary |
| 12 | alias postings | postings |
| 13 | morphology dictionary | dictionary |
| 14 | morphology postings | postings |
| 15 | helper rows | `count` documents, each `count` rows of (`u16`, `u32`, `u16`, `u8`) |
| 16 | temporal rows | `count`, each (option `i64`, option `i64`, option `u32`) |
| 17 | revision-group count | `u64` |
| 18 | text-stale markers | bool vector |
| 19 | stem dictionary | dictionary |
| 20 | stem postings | postings |
| 21 | compound dictionary | dictionary |
| 22 | compound postings | postings |

Deviation from the directive: the directive's provisional twelve-section organization (separate string storage, dictionary, posting-descriptor, payload, positional-directory and document-state sections) is not implemented. The version-2 artifact has two sections. The state section is one logical stream in the order above. Consequences:

- Section-level integrity covers the whole state stream, not individual dictionary or posting sections.
- The admission limit `max_section_bytes` applies to the whole state stream.
- String storage is inline length-prefixed rather than a checked offset table.
- Posting descriptors are implicit in the sequence (count-prefixed lists) rather than stored as separate offset arrays.

These choices keep the format small and the decoder simple. They are recorded as a residual in `CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md` and the Lexicon/Living-Image handoffs.

## 7. Canonical rules

- The writer emits the fields in the order above. The same logical state yields identical bytes on repeated writes; the Rust test `gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits` asserts identical artifact digests for two writes.
- Padding is canonical zero fill and is checked on decode.
- Record counts in the directory must equal the decoded source count.
- Floating-point values are never converted; impacts are stored as the exact bit patterns already held by the runtime.

## 8. Logical correspondence from v1 to v2

| v1 JSON field (`genesis.idx-p1-query-state/v1`, metadata `genesis.compiled-generation/v1`) | v2 position |
|---|---|
| `schema` (both documents) | replaced by the version header and the numeric tags |
| metadata `generation_id`, `configuration_id`, `configuration_sha256`, `multi_field`, `sources` | metadata section, fields 2–7 |
| metadata `sources[*].namespace`, `resource_id`, `doc_id`, `revision_id`, `content_blake3`, `source_bytes` | metadata section, field 7 per source |
| state `external_ids`, `doc_text_bytes`, `doc_tok_counts`, `doc_att_bytes`, `doc_is_stale` | state fields 2–6 |
| state `lit_dict`, `lit_df`, `lit_postings` | state fields 7–9 |
| state `pos.namespaces[0..5].{offsets, directory, encoded_spans}` | state field 10 |
| state `alias_dict`, `alias_postings`, `morph_dict`, `morph_postings` | state fields 11–14 |
| state `helper_docs`, `temporal_docs`, `n_rev_groups`, `text_stale_marker` | state fields 15–18 |
| state `stem_dict`, `stem_postings`, `compound_dict`, `compound_postings` | state fields 19–22 |

Equivalence is established by decoding both artifacts to canonical logical projections and comparing them (see `CASTING-CANONICAL-LOGICAL-COMPARISON-V01.md`). The v1 metadata JSON is 26.2 MB at SCALE100K and the v2 metadata section is 10.5 MB; the v1 `schema` and key-name bytes are the main removed cost (see `CASTING-BYTE-ANATOMY-V01.md`).

## 9. Versioned dispatch

`NativeIndex::supported_compiled_format_versions()` returns `[1, 2]`. The v1 reader and writer are retained unchanged. No automatic v1-to-v2 conversion is provided. A migration operation is not required by the directive and is not implemented.

## 10. Known format limits

- Two-section layout only (see section 6).
- No per-section BLAKE3; SHA-256 only.
- The writer does not produce a separate staging path. `write_new` creates the target with `create_new`, removes it on error, and calls `sync_all`. Publication isolation is therefore limited to create-new semantics; see the admission contract.
- The state section is fully materialized before writing. See `CASTING-STAGING-ANATOMY-V01.md`.
