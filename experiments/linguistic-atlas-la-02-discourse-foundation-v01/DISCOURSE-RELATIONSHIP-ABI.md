# LA-02 · Discourse Relationship ABI (`la02-discourse-relationship-v1`)

## 1. Strict Semantic Separation (Never Collapsed — `LA2-NC09`)
| Normalized Edge Type | Semantic Contract | Sources |
|---|---|---|
| `IDENTITY` | Same referential entity within a coreference cluster (emitted as `O(n)` consecutive antecedent + canonical first-mention anchor links; lossless `identity_cluster_id` preserved on every occurrence) | `GUM`, `LitBank`, `CRAFT`, `Re-DocRED` |
| `APPOSITION` | Descriptive or identifying appositive relationship | `GUM` (`appos`), `LitBank` (`appos`), `CRAFT` (`APPOS relation`) |
| `COPULAR` | Predication or attribution (`cop`) | `LitBank` (`cop`) |
| `BRIDGING` | Related/associative/part-whole discourse reference without referential equality (`bridge:*`) | `GUM` (`bridge:*`) |
| `SEMANTIC_RELATION` | Wikidata inter-entity factual relation (`P*`) between distinct entity clusters | `Re-DocRED` (`labels`) |
| `CONTAINMENT` | Strict UTF-8 interval nesting (`outer_start <= inner_start` & `inner_end <= outer_end`, distinct bounds, authority `D1`) | All sources |
| `UNMAPPED_DISCOURSE` | Native edge lacking clean binary equivalence (e.g., GUM `split` antecedents) preserved untouched | `GUM` |

## 2. Schema Fields (`ZSTD Parquet` Full Ledger on Drive D:)
`relationship_id`, `document_root`, `document_id`, `document_revision`, `source_occurrence_id`, `target_occurrence_id`, `native_relationship_type`, `normalized_relationship_type`, `annotation_authority`, `derivation_method`, `source_interval`, `target_interval`, `sentence_distance`, `paragraph_distance`, `token_distance`, `permitted_use`, `annotation_revision`, `provenance_reference`.

Compact `dv-discourse-v1` consumer streams preserve `relationship_id`, `src_id`, `tgt_id`, `norm_type`, `native_type`, `authority`, `sent_dist`, `par_dist`, `tok_dist`.
