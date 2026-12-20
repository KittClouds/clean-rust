# CASTING-LOGICAL-FIELD-INVENTORY-V01

Stage C-00 consolidated field inventory · Attempt `genesis-foundry-i-casting-20261205-v01`

This inventory joins three sources so that each persisted field carries its logical identity, its v1 cost, its v2 cost, its consumers and its validation requirement in one row:

- v1 JSON bytes by field: `CASTING-BYTE-ANATOMY-V01.md` §2–§3 (exact-span walk, reconciled to 282,103,911 bytes).
- v2 binary bytes by field: `CASTING-BYTE-ANATOMY-V01.md` §5 (independent size model, exact against the measured v2 sections of all three populations).
- Consumers and validation: `CASTING-PERSISTENT-STATE-ATLAS-V01.md` §3, and the textual reference map `CASTING-SOURCE-CONSUMER-MAP-V01.json`.

Numbers are for the historical SCALE100K population (100,000 documents, 55,956 dictionary terms, 5,494,950 posting incidences) unless marked otherwise. Byte counts in the v1 column are the JSON text cost of the field including its key, punctuation and separators.

## 1. Metadata section

| Field | Logical identity | Type and cardinality | v1 JSON bytes | v2 bytes | Validation | Reconstruction dependency |
|---|---|---|---:|---:|---|---|
| `schema` / tag | Format tag | constant, 1 | in the 98-byte metadata enclosure | 4 | Must equal the supported tag | None |
| `generation_id` | Caller-visible generation identity | string, 1 | scalar (in enclosure) | 39 | Equal to caller-expected id | Logical manifest digest |
| `configuration_id` | Frozen configuration selector | string, 1 | scalar | 29 | Must resolve to a supported configuration | Configuration fingerprint |
| `configuration_sha256` | Configuration fingerprint | 32-byte digest, 1 | scalar | 32 | Recomputed and compared | Configuration resolver |
| `multi_field` | Generation identity flag | boolean, 1 | scalar | 1 | Boolean only | Logical manifest digest |
| `sources` | Source identity records | list, 100,000 | 26,203,193 less scalars (the metadata's dominant cost) | 10,488,890 | Identity validation; span bounds; strictly ordered document ids | Source binding, source resolution, logical manifest digest |
| `sources[].namespace` | Permission namespace | string, 100,000 | 3,800,000 values + 1,100,000 keys | included in strings | Key validation; UTF-8 | Permission check before source access |
| `sources[].resource_id` | Source resource identity | string, 100,000 | 1,088,890 values + 1,300,000 keys | included in strings | Key validation; UTF-8 | Source resolution |
| `sources[].doc_id` | External document identity | `u64`, 100,000 | 488,890 values + 800,000 keys | 8 each (800,000) | Unique within namespace | Document correspondence |
| `sources[].revision_id` | Revision identity | `u64`, 100,000 | 100,000 values + 1,300,000 keys | 8 each (800,000) | Equal to binding | Revision identity |
| `sources[].content_blake3` | Content integrity digest | 32-byte digest, 100,000 | 11,525,095 values + 1,600,000 keys | 32 each (3,200,000) | Equal to source bytes at resolution | Content integrity |
| `sources[].source_bytes` | Source length | `u32`, 100,000 | 300,000 values + 1,400,000 keys | 4 each (400,000) | Half-open span must fit | Span bound |

Notes on the metadata figures:

- The v2 `sources` total of 10,488,890 bytes is the fixed record part (52 bytes per record: `doc_id` 8, `revision_id` 8, digest 32, `source_bytes` 4 = 5,200,000) plus the two length-prefixed strings (`namespace`, `resource_id`: 5,288,890 bytes, of which 800,000 are length prefixes). The `sources` count prefix (8 bytes) is in the 10,489,003 metadata section total with the scalars.
- The v1 metadata JSON repeats six property names in every record: 7,500,187 bytes in total across all of the artifact's keys, almost all of it in this section. The v2 metadata stores no names.

## 2. Query-state section, document arrays and flags

| Field | Logical identity | Type and cardinality | v1 JSON bytes | v2 bytes | Consumers (atlas) | Validation |
|---|---|---|---:|---:|---|---|
| `external_ids` | External identifier per ordinal | `u64`, 100,000 | 588,891 | 800,008 | Document ordinal map; result identity | Length equal to document count |
| `doc_text_bytes` | Per-document text byte count | `u64`, 100,000 | 400,001 | 800,008 | Scoring normalisation | Equal to source span end |
| `doc_tok_counts` | Per-document token count | `u64`, 100,000 | 300,001 | 800,008 | Scoring | Length equal to document count |
| `doc_att_bytes` | Per-document attribute bytes | `u64`, 100,000 | 200,001 | 800,008 | Scoring; helper state | Length equal to document count |
| `doc_is_stale` | Eligibility flag | boolean, 100,000 | 600,001 | 100,008 | Eligibility | Boolean only |
| `text_stale_marker` | Text staleness flag | boolean, 100,000 | 600,001 | 100,008 | Eligibility | Boolean only |
| `helper_docs` | Helper rows per document | list of lists, 100,000 | 300,001 (all empty) | 800,008 (count prefix per document; no rows) | Helper state | Row count bounded; row width 9 bytes |
| `temporal_docs` | Temporal and revision group per document | optional triple, 100,000 | 1,700,001 (1,200,000 `null`) | 300,008 | Temporal filtering | Option tags 0/1 only |
| `n_rev_groups` | Revision-group count | `u64`, 1 | scalar | 8 | Revision-group eligibility | Bounded by record budget |

The document-array group in v2 totals 4,000,040 bytes (`external_ids`, `doc_text_bytes`, `doc_tok_counts`, `doc_att_bytes`, `helper_docs`), as the exact model reports.

## 3. Query-state section, lexical channels

| Field | Logical identity | Type and cardinality | v1 JSON bytes | v2 bytes | Consumers (atlas) | Validation |
|---|---|---|---:|---:|---|---|
| `lit_dict` | Lexical term to term identifier | `(string, u32)`, 51,082 terms | 756,845 | 614,716 | Term lookup | Ordering; string validity; identifier range |
| `lit_df` | Document frequency per term | `u32`, 51,082 | 156,892 | 204,336 | Scoring | Length equal to term count |
| `lit_postings` | Posting lists `(document ordinal, impact bits)` | 51,082 lists, 5,489,941 incidences | 103,801,085 | 44,328,192 | Posting traversal; exact scoring | Ordinal in range; list boundaries; impacts kept as exact `u32` bits |
| `alias_dict` + `alias_postings` | Alias channel | 4,874 terms | 95,825 + 104,347 = 200,172 | 166,266 | Alias channel | As for lexical |
| `morph_*`, `stem_*`, `compound_*` | Morphology, stem and compound channels | 0 terms, 0 lists here | 12 (empty) | included in the 60-byte remainder | Those channels | Empty channels still carry their count prefixes |

## 4. Query-state section, positional IDX-P1 state

| Member | Logical identity | v1 JSON bytes (all namespaces) | v2 bytes (all namespaces) | Consumers (atlas) | Validation |
|---|---|---:|---:|---|---|
| `pos` (total) | IDX-P1 positional state, 5 namespaces | 146,296,284 | 87,760,395 | Positional navigation and exact occurrence boundaries | Offsets monotone; directory references in range; spans within encoded stream |
| `offsets` | Per-document offset into the directory | 1,257,691 | `u32` vector, 4 bytes per value plus a count prefix | Positional navigation | Monotone; bounded by directory length |
| `directory` | `(term id, span start, span count)` per posting occurrence, 5,494,950 entries | 93,605,433 | 12 bytes per entry plus a count prefix | Positional lookup | Term id in range; span within stream |
| `encoded_spans` | IDX-P1 encoded byte stream, 21,020,851 bytes | 51,432,929 | 1 byte per value plus a count prefix | Positional decoding | Stored as raw bytes; no re-encoding |

The v1 `pos` cost is dominated by the directory triples (decimal text plus punctuation) and by one decimal integer and a comma per encoded byte. The v2 cost is the fixed-width directory and the raw stream.

## 5. Totals and reconciliation

| Component | v1 bytes | v2 bytes |
|---|---:|---:|
| Header and framing | 156 | 184 (superheader and directory) |
| Metadata | 26,203,193 | 10,489,003 |
| Padding | 0 | 5 |
| Query state | 255,900,562 | 137,574,029 |
| **File** | **282,103,911** | **148,063,221** |

Both totals reconcile exactly. The v2 state total is the sum of the per-field model rows in `CASTING-BYTE-ANATOMY-V01.md` §5 (`pos` 87,760,395; lexical postings 44,328,192; document arrays 4,000,040; lexical dictionary 614,716; temporal 300,008; lexical df 204,336; stale flags 200,016; alias 166,266; remainder 60).

## 6. Fields not exercised by this population

The directive asks for the field inventory to include every family that can carry data. In the three measured populations, morphology, stem and compound channels are empty, temporal options are all `null` (in SCALE100K) or present only where LONGPROSE carries them, and all stale flags are `false`. The v1 decoder's `deny_unknown_fields` rule closes the field set for v1 as the source writes it. The v2 format carries these families with explicit counts, so a population that populates them is covered by the same layout, but that population was not measured. This is recorded as residual R-06 in `CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`.
