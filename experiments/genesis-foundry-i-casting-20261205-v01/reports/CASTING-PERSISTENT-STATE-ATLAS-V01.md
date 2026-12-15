# CASTING-PERSISTENT-STATE-ATLAS-V01

Stage C-00 (The Metallurgist) · Attempt `genesis-foundry-i-casting-20261205-v01`

This atlas is the persistent-field census of GNRF v1 as the isolated Slipstream successor writes it. It was derived from the native source (`kernel/direct_runtime/refinery_snapshot.rs`, `native.rs`), from the v1 bytes of three populations, and from the exact-span anatomy receipts. The companion documents are `CASTING-BYTE-ANATOMY-V01.md` (byte accounting), `CASTING-SOURCE-CONSUMER-MAP-V01.md` (consumers by file and line) and `CASTING-LOGICAL-FIELD-INVENTORY-V01` (section 3 below).

## 1. Populations

| Population | Role | Documents | Dictionary terms | Posting incidences | GNRF v1 bytes | Identity evidence |
|---|---|---:|---:|---:|---:|---|
| S01 | small-population and golden reference | 150 | 2,751 | 6,777 | 374,057 | `s01-v1.gnr` `be1083…0624eaf` |
| LONGPROSE | positional and variable-length state | 101 | 4,478 | 27,081 | 1,726,229 | `longprose-v1.gnr` `7b2fba…50ee55d` |
| SCALE100K (historical) | matched Polish comparison | 100,000 | 55,956 | 5,494,950 | 282,103,911 | SHA-256 `d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c`, equal to the Polish pinned digest |

The regenerated SCALE100K v1 artifact is byte-identical to the historical Polish artifact: the independent comparison run passed `--expected-v1-sha256 d18490…` before any comparison was made (ledger entry `independent-scale100k-compare-r4`).

## 2. Top-level structure

A GNRF v1 artifact is a 156-byte header, a metadata JSON document (`genesis.compiled-generation/v1`) and a query-state JSON document (`genesis.idx-p1-query-state/v1`). The header carries SHA-256 and BLAKE3 digests for each document. Reconciliation for SCALE100K:

| Component | Bytes | Share |
|---|---:|---:|
| Header | 156 | 0.0% |
| Metadata JSON | 26,203,193 | 9.3% |
| Query-state JSON | 255,900,562 | 90.7% |
| **Total** | **282,103,911** | 100% |

Measured (not modelled) reconciliation: header + metadata + state = file length, and both SHA-256 digests match the header (`CASTING-BYTE-ANATOMY-V01.md`, section 1).

## 3. Logical field inventory

Cardinalities are for SCALE100K. "Consumer" names the native module that reads the field after activation; `CASTING-SOURCE-CONSUMER-MAP-V01` gives line-level evidence.

### 3.1 Metadata

| Field | Logical type | Cardinality | Consumers | Validation |
|---|---|---:|---|---|
| `schema` | constant tag | 1 | parser | must equal `genesis.compiled-generation/v1` |
| `generation_id` | string | 1 | identity check | must equal the caller's expected id |
| `configuration_id` | string | 1 | configuration resolution | must resolve to a supported configuration |
| `configuration_sha256` | 32-byte digest | 1 | configuration fingerprint | recomputed and compared |
| `multi_field` | boolean | 1 | generation identity | boolean only |
| `sources[]` | record list | 100,000 | source bindings, source resolution, logical manifest digest | identity validation; byte-span bounds |
| `sources[].namespace` | string | 100,000 | source permission key | key validation |
| `sources[].resource_id` | string | 100,000 | source resolution | key validation |
| `sources[].doc_id` | `u64` | 100,000 | document correspondence | unique within namespace |
| `sources[].revision_id` | `u64` | 100,000 | revision identity | equality with binding |
| `sources[].content_blake3` | 32-byte digest | 100,000 | content integrity | equality with source bytes at resolution |
| `sources[].source_bytes` | `u32` | 100,000 | half-open span bound | span must fit |

### 3.2 Query state: document arrays

| Field | Logical type | Cardinality | Observed SCALE100K content | Consumers |
|---|---|---:|---|---|
| `external_ids` | `u64` | 100,000 | identifiers | document ordinal map, result identity |
| `doc_text_bytes` | `u64` | 100,000 | per-document text byte count | scoring normalisation |
| `doc_tok_counts` | `u64` | 100,000 | per-document token counts | scoring |
| `doc_att_bytes` | `u64` | 100,000 | per-document attribute bytes | scoring, helper state |
| `doc_is_stale` | boolean | 100,000 | all `false` | eligibility |
| `text_stale_marker` | boolean | 100,000 | all `false` | eligibility |
| `helper_docs` | list of helper rows per document | 100,000 | all empty lists | helper state |
| `temporal_docs` | optional `(from, to, group)` triple | 100,000 | all three options `null` | temporal filtering |
| `n_rev_groups` | `u64` | 1 | revision-group count | revision-group eligibility |

### 3.3 Query state: lexical and auxiliary channels

| Field | Logical type | Cardinality | Consumers |
|---|---|---:|---|
| `lit_dict` | `(string, u32)` pairs | 51,082 terms | lexical term lookup |
| `lit_df` | `u32` | 51,082 | scoring (document frequency) |
| `lit_postings` | per-term list of `(u32 document ordinal, u32 impact bits)` | 51,082 lists, 5,489,941 incidences | posting traversal, exact scoring |
| `alias_dict`, `alias_postings` | as above | 4,874 terms | alias channel |
| `morph_dict`, `morph_postings` | as above | 0 terms | morphology channel (empty here) |
| `stem_dict`, `stem_postings` | as above | 0 terms | stem channel (empty here) |
| `compound_dict`, `compound_postings` | as above | 0 terms | compound channel (empty here) |

### 3.4 Query state: positional state (IDX-P1)

`pos` holds five namespaces (`NS_COUNT = 5`, the lexical, alias, morphology, stem and compound channels). Each namespace has three members:

| Member | Logical content | Cardinality (all namespaces) | Consumers |
|---|---|---:|---|
| `offsets` | per-document offset table into directory | 200,005 values | positional navigation |
| `directory` | `(u32 term id, u32 span start, u32 span count)` per posting occurrence | 5,494,950 entries | positional lookup |
| `encoded_spans` | IDX-P1 encoded byte stream | 21,020,851 bytes | positional decoding, exact occurrence boundaries |

The IDX-P1 byte stream is stored as opaque bytes. Its compression and navigation algorithms are unchanged.

## 4. Where the bytes go (v1 representation)

Per-class totals from the exact-span anatomy receipt (SCALE100K, whole artifact):

| Token class | Bytes | Share of 282,103,911 | Where it occurs |
|---|---:|---:|---|
| Decimal numeric literals | 189,985,601 | 67.35% | postings, positional directory, positional bytes, source hashes as integer arrays, document arrays |
| JSON structural punctuation (`[ ] { } : ,`) | 77,162,348 | 27.35% | every array element and every record |
| Property names (keys) | 7,500,187 | 2.66% | repeated for every source record (6 keys × 100,000 records) |
| String values | 5,255,175 | 1.86% | source namespaces and resource ids, dictionary terms |
| `true` / `false` / `null` | 2,200,004 | 0.78% | temporal options and stale flags |
| Enclosing objects and header | 596 | <0.01% | top-level member names, braces, header |

These six classes sum exactly to 282,103,911 bytes. The full per-field table is in `CASTING-BYTE-ANATOMY-V01.md`.

## 5. What is necessary and what is representation

| Category | Necessary logical information? | Representation cost in v1 |
|---|---|---|
| Postings `(doc, impact bits)` | yes | decimal digits and punctuation around two integers per incidence |
| Positional directory triples | yes (offsets into the positional stream) | decimal digits and punctuation around three integers per incidence; the largest single v1 field |
| Encoded positional bytes | yes (IDX-P1 payload) | one decimal integer and a comma per byte |
| Source content hashes | yes (identity) | 32 decimal integers per source instead of 32 raw bytes |
| Property names in source records | no | repeated per record |
| Constant schema and empty channel arrays | no | structural syntax only |
| `null` temporal options and `false` flags for this population | population-specific | literal text for every document |

## 6. Gate C-G1

The census above covers every field present in the v1 files of the three populations. The directive asks for a census that is not assumed to be exhaustive. This census is exhaustive for v1 as written by the source at this commit: the decoder's `deny_unknown_fields` rule makes any extra persisted key a parse error. The field set is therefore closed for v1. The field inventory for other populations (for example a population with non-empty morphology or temporal data) was not measured; it is covered by the same schema and is listed as a residual.
