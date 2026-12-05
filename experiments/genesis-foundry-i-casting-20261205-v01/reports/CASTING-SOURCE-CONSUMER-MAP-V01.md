# CASTING-SOURCE-CONSUMER-MAP-V01

Stage C-00 companion · Attempt `genesis-foundry-i-casting-20261205-v01`

This map records, for each persisted GNRF field, every file and line in the successor workspace (`workspace/crates/genesis-core`) that mentions the field name as a whole word. The raw machine-readable map is `reports/CASTING-SOURCE-CONSUMER-MAP-V01.json`; its method string states the search rule.

## What this map establishes, and what it does not

- It establishes where each persisted field name is textually referenced in the isolated successor source, including tests, binaries and examples.
- It does not establish semantic dependency. A reference can be a field assignment, a validation, a test fixture, a comment or an unrelated identifier with the same spelling. Consumer statements in `CASTING-PERSISTENT-STATE-ATLAS-V01.md` §3 come from reading the relevant code. This map is the index used to find that code.
- The search covers the successor workspace only. It does not cover the protected parent workspace, which was verified byte-identical to its snapshot instead.

## Reference counts by field

| Persisted field | Files referencing it | Textual references |
|---|---:|---:|
| `external_ids` | 5 | 74 |
| `pos` | 7 | 123 |
| `temporal_docs` | 4 | 28 |
| `alias_postings` | 4 | 27 |
| `morph_postings` | 4 | 27 |
| `helper_docs` | 4 | 25 |
| `text_stale_marker` | 4 | 19 |
| `doc_tok_counts` | 3 | 25 |
| `lit_dict` | 3 | 23 |
| `doc_text_bytes` | 3 | 23 |
| `lit_postings` | 3 | 22 |
| `alias_dict` | 3 | 22 |
| `stem_postings` | 3 | 22 |
| `compound_postings` | 3 | 22 |
| `doc_att_bytes` | 3 | 20 |
| `morph_dict` | 3 | 20 |
| `stem_dict` | 3 | 20 |
| `compound_dict` | 3 | 20 |
| `lit_df` | 3 | 18 |
| `doc_is_stale` | 3 | 15 |
| `n_rev_groups` | 3 | 16 |
| `configuration_id` | 6 | 76 |
| `sources` | 4 | 66 |
| `multi_field` | 10 | 57 |
| `generation_id` | 3 | 51 |
| `doc_id` | 7 | 56 |
| `revision_id` | 6 | 32 |
| `namespace` | 7 | 38 |
| `resource_id` | 3 | 22 |
| `content_blake3` | 4 | 18 |
| `source_bytes` | 2 | 14 |
| `configuration_sha256` | 1 | 16 |

## Concentration

The largest concentration is in the direct-runtime state files:

- `kernel/direct_runtime.rs` is the frozen kernel module that holds the query index. It contains most of the references to the document arrays and the positional state. Its contents are byte-identical to the parent candidate baseline (`receipts/SOURCE-DELTA-INVENTORY-V01.json`), so these references are the inherited runtime's own use of the fields.
- `kernel/direct_runtime/refinery_snapshot.rs` is the successor's persistence translator. It contains the logical-to-wire mapping for every field (its `DenseState` structure).
- `kernel/direct_runtime/binary_v2.rs` is the successor's v2 field encoder and decoder. Its references follow the field order of `DenseState`.
- `native.rs` and `refinery_tests.rs` carry the identity fields (`generation_id`, `configuration_id`, `configuration_sha256`, source fields) for the public API and its tests.

## Consumers that matter for the Casting result

Three findings from the map were checked against the code and are relevant to the claims:

1. The positional state (`pos`) has the widest reference footprint (7 files, 123 references). The v2 writer and reader handle it as raw bytes plus fixed-width directory entries. The IDX-P1 navigation code is unchanged.
2. The identity fields appear in the golden runner and in the native API. The v2 open path checks them before any runtime state is built (see `CASTING-ENCODER-DECODER-CONTRACT-V01.md`).
3. The source fields (`namespace`, `resource_id`, `content_blake3`, `source_bytes`) are referenced by source resolution in `native.rs` and `refinery_tests.rs`. Source access and permission checks are unchanged by the Casting (directive §12.2).
