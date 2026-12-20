# CASTING-BYTE-ANATOMY-V01

Stage C-00 · Attempt `genesis-foundry-i-casting-20261205-v01`

Byte accounting for the GNRF v1 artifact of the historical SCALE100K population, with the matching v2 section accounting. The v1 numbers come from an exact-span walk of the JSON (`scripts/casting_byte_anatomy_v1.py`, receipt `receipts/independent/scale100k-v1-byte-anatomy.json`). The v2 numbers come from the measured artifact and from an independent size model (`scripts/casting_v2_size_model.py`, receipt `receipts/independent/scale100k-v2-size-model.json`).

## 1. Reconciliation (v1, measured)

| Item | Bytes | Check |
|---|---:|---|
| Header | 156 | fixed |
| Metadata JSON | 26,203,193 | SHA-256 matches header digest |
| Query-state JSON | 255,900,562 | SHA-256 matches header digest |
| **File** | **282,103,911** | `156 + 26,203,193 + 255,900,562` = file length: exact |
| Enclosing object bytes (braces, top-level names, separators) | 98 metadata + 342 state | included in the total below |

Class totals over the whole file (each byte belongs to exactly one class):

| Class | Bytes | Share |
|---|---:|---:|
| Decimal numeric literals | 189,985,601 | 67.35% |
| Structural JSON punctuation | 77,162,348 | 27.35% |
| Property names (keys) | 7,500,187 | 2.66% |
| String values | 5,255,175 | 1.86% |
| Literals `true` / `false` / `null` | 2,200,004 | 0.78% |
| Enclosing objects and header | 596 | <0.01% |
| **Total** | **282,103,911** | 100% |

Sum check: 189,985,601 + 77,162,348 + 7,500,187 + 5,255,175 + 2,200,004 + 596 = 282,103,911.

## 2. Metadata JSON (26,203,193 bytes)

Almost all metadata is the `sources` array of 100,000 identity records.

| Member within each source record | Key bytes (all records) | Value bytes | Value content |
|---|---:|---:|---|
| `content_blake3` | 1,600,000 | 11,525,095 | 32 decimal integers per record (8,225,095 numeric bytes, 3,300,000 structural bytes) |
| `namespace` | 1,100,000 | 3,800,000 | strings |
| `resource_id` | 1,300,000 | 1,088,890 | strings |
| `doc_id` | 800,000 | 488,890 | decimal integers |
| `revision_id` | 1,300,000 | 100,000 | decimal integer `0` |
| `source_bytes` | 1,400,000 | 300,000 | decimal integers |

Two observations:

- The 32-byte content digests are the largest metadata cost. As decimal integer arrays they occupy 11.5 MB; as raw bytes they occupy 3.2 MB.
- Property names are repeated in every record: 7.5 MB of the metadata is names. The v2 metadata stores no names.

## 3. Query-state JSON by top-level field (255,900,562 bytes)

| Field | Bytes | Share | Numeric | Structural | Other | Cardinality |
|---|---:|---:|---:|---:|---:|---|
| `pos` (IDX-P1 positional) | 146,296,284 | 57.2% | 97,600,426 | 48,695,671 | 187 keys | 5 namespaces |
| `lit_postings` | 103,801,085 | 40.6% | 81,739,156 | 22,061,929 | 0 | 51,082 lists |
| `temporal_docs` | 1,700,001 | 0.66% | 0 | 500,001 | 1,200,000 `null` | 100,000 rows |
| `lit_dict` | 756,845 | 0.30% | 244,300 | 204,329 | 308,216 strings | 51,082 terms |
| `text_stale_marker` | 600,001 | 0.23% | 0 | 100,001 | 500,000 `false` | 100,000 |
| `doc_is_stale` | 600,001 | 0.23% | 0 | 100,001 | 500,000 `false` | 100,000 |
| `external_ids` | 588,891 | 0.23% | 488,890 | 100,001 | 0 | 100,000 |
| `doc_text_bytes` | 400,001 | 0.16% | 300,000 | 100,001 | 0 | 100,000 |
| `helper_docs` | 300,001 | 0.12% | 0 | 300,001 | 0 | 100,000 empty lists |
| `doc_tok_counts` | 300,001 | 0.12% | 200,000 | 100,001 | 0 | 100,000 |
| `doc_att_bytes` | 200,001 | 0.08% | 100,000 | 100,001 | 0 | 100,000 |
| `lit_df` | 156,892 | 0.06% | 105,809 | 51,083 | 0 | 51,082 |
| `alias_postings` | 104,347 | 0.04% | 74,562 | 29,785 | 0 | 4,874 lists |
| `alias_dict` | 95,825 | 0.04% | 18,386 | 19,497 | 57,942 strings | 4,874 terms |
| `morph`, `stem`, `compound` dictionaries and postings | 12 | <0.01% | 0 | 12 | 0 | empty |
| `schema`, `n_rev_groups` | 32 | <0.01% | 1 | 0 | 31 | scalars |

The positional member breakdown is the largest single finding:

| Positional member (all 5 namespaces) | Bytes | Numeric tokens | Structural bytes | Meaning |
|---|---:|---:|---:|---|
| `directory` | 93,605,433 | 16,484,850 | 27,474,758 | `[term, start, count]` per posting occurrence (5,494,950 triples) |
| `encoded_spans` | 51,432,929 | 21,020,851 | 21,020,859 | IDX-P1 payload, one decimal integer per byte |
| `offsets` | 1,257,691 | 200,005 | 200,010 | per-document offsets into the directory |

Decimal directory triples are the largest query-state cost (93.6 MB). The IDX-P1 bytes cost 51.4 MB as text for 21.0 MB of content.

## 4. Per-posting arithmetic

Posting incidences: 5,494,950 (lexical 5,489,941; alias 5,009). Each incidence occupies:

| Representation | Bytes per incidence in its payload |
|---|---:|
| v1 lexical posting `[doc, bits]` | about 18.9 average (numeric 14.9 + structural 4.0, including list brackets) |
| v1 positional directory triple `[term, start, count]` | about 17.0 average |
| v2 lexical posting | 8 (two `u32`) |
| v2 positional directory entry | 12 (three `u32`) |

These are averages over the measured totals, not per-value constants.

## 5. GNRF v2 section accounting (measured and modelled)

| Section | Bytes | Share of 148,063,221 |
|---|---:|---:|
| Superheader and directory | 184 | <0.01% |
| Metadata section | 10,489,003 | 7.08% |
| Canonical padding | 5 | <0.01% |
| State section | 137,574,029 | 92.92% |
| **Total** | **148,063,221** | 100% |

The independent size model reproduces the measured metadata, state and total byte counts exactly (`modelled == measured` for all three).

Per-field v2 state payload (model, exact):

| Field | Bytes | Share of state |
|---|---:|---:|
| Positional (`pos`) | 87,760,395 | 63.79% |
| Lexical postings | 44,328,192 | 32.22% |
| Document arrays (`external_ids`, `doc_text_bytes`, `doc_tok_counts`, `doc_att_bytes`, `helper_docs`) | 4,000,040 | 2.91% |
| Lexical dictionary | 614,716 | 0.45% |
| Temporal rows | 300,008 | 0.22% |
| Lexical df | 204,336 | 0.15% |
| Stale flags (`doc_is_stale`, `text_stale_marker`) | 200,016 | 0.15% |
| Alias dictionary and postings | 166,266 | 0.12% |
| Remaining scalars and empty channels | 60 | <0.01% |
| **State total** | **137,574,029** | 100% |

Per-field v2 metadata payload (model, exact): sources 10,488,890; configuration id 29; generation id 39; configuration digest 32; flag 1; counts and tags 12.

## 6. Matched comparison (v1 JSON → v2 binary)

| Component | v1 bytes | v2 bytes | Change |
|---|---:|---:|---:|
| Metadata | 26,203,193 | 10,489,003 | −59.97% |
| Query state | 255,900,562 | 137,574,029 | −46.24% |
| Header and framing | 156 | 189 | +33 bytes (v2 directory and padding) |
| **Total** | **282,103,911** | **148,063,221** | **−47.52%** |

## 7. Avoiding overlapping savings

The categories in sections 2–3 are not additive savings. The v2 reduction is the sum of the component changes above, measured once. Removing property names (metadata) and removing structural punctuation (query state) are separate ledger lines; each is measured in the v1 class totals and neither is double-counted in section 6.

## 8. Unresolved byte categories

- The v2 state uses a count prefix (`u64`) for every vector and every posting list, including the 51,082 posting lists. Their cost is in section 5 and is not separated further.
- The `doc_*` arrays use `u64` widths although their values fit smaller types for this population. A narrower-width candidate was not evaluated; it would change the format and is outside this commission.
