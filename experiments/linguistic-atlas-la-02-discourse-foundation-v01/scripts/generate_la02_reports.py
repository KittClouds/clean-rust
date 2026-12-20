import json
from pathlib import Path

WS = Path(r"C:\code land\clean-rust\experiments\linguistic-atlas-la-02-discourse-foundation-v01")
EXT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01")

def load_j(name):
    return json.loads((WS / name).read_text(encoding="utf-8"))

recon = load_j("PARENT-EXPOSURE-RECONCILIATION.json")
lic = load_j("SOURCE-LICENSE-LEDGER.json")
auth = load_j("ANNOTATION-AUTHORITY-LEDGER.json")
fresh_m = load_j("FRESH-LONG-DOCUMENT-MANIFEST.json")
ment_r = load_j("MENTION-ALIGNMENT-RECEIPT.json")
rel_r = load_j("RELATIONSHIP-ALIGNMENT-RECEIPT.json")
mask_c = load_j("SUPERVISION-MASK-CONTRACT.json")
fw = load_j("CROSS-ATLAS-EXPOSURE-FIREWALL.json")
rc = load_j("DOCUMENT-ROOT-CLOSURE-RECEIPT.json")
pm = load_j("DISCOURSE-PARTITION-MANIFEST.json")
ca = load_j("CONSUMER-ALIGNMENT-RECEIPT.json")
ei = load_j("EVALUATOR-ISOLATION-RECEIPT.json")
res = load_j("RESOURCE-EXPENDITURE-LEDGER.json")
nc = load_j("NEGATIVE-CONTROL-RECEIPT.json")
gd = load_j("GATE-DISPOSITION.json")
adm = load_j("LA02-ADMISSION-MANIFEST.json")

cov_p = pm["coverage_by_partition"]
cov_s = pm["coverage_by_key_source"]

def write_doc(name: str, text: str):
    (WS / name).write_text(text.strip() + "\n", encoding="utf-8")
    (EXT / "manifests" / name).write_text(text.strip() + "\n", encoding="utf-8")

# 1. SOURCE-FEASIBILITY-ATLAS.md
write_doc("SOURCE-FEASIBILITY-ATLAS.md", f"""
# LA-02 · Source Feasibility & Licensing Atlas

**Receipts:** `SOURCE-LICENSE-LEDGER.json`, `ANNOTATION-AUTHORITY-LEDGER.json`, `PARENT-EXPOSURE-RECONCILIATION.json`

## 1. Admitted Sources (`4` Total: `2` Historical Regression Extensions + `2` Fresh Long-Doc Families)
| Source | Role | Pinned Revision | License | Authority Tier | Coverage Scope | Admitted Docs |
|---|---|---|---|---|---|---:|
| **GUM V12.2.0** | `DA-REG` Historical Extension | `1d999e5a0327ecb83015007774f6a9be23ecbc41` | Per-doc (`CC-BY-4.0` / `CC-BY-SA-4.0` / `NC`) | `H1` | `COMPLETE_WITHIN_DECLARED_SCOPE` (`coref`, `appos`, `bridge`, `ana`, `cata`) | `{recon['tier_source_partition_breakdown']['H1|atlas:source:gum:v12.2.0|acquisition']['exposed'] + recon['tier_source_partition_breakdown']['H1|atlas:source:gum:v12.2.0|calibration']['exposed'] + recon['tier_source_partition_breakdown']['H1|atlas:source:gum:v12.2.0|developmental_evaluation']['exposed']}` |
| **LitBank v1** | `DA-REG` Historical Extension | `3e50db0ffc033d7ccbb94f4d88f6b99210328ed8` | `CC-BY-4.0` | `H1` | `COMPLETE_WITHIN_DECLARED_SCOPE` (`coref_chain`, `cop`, `appos`) | `100` |
| **Re-DocRED** (`train_revised` + `dev_revised` ONLY) | Fresh Family 1 · Wikipedia | `e0ab3489edfe72c968261bffed5243b6fefddd22` | `MIT` (annotations) + `CC-BY-SA` (Wikipedia) | `H2` | `PARTIALLY_ANNOTATED` (`PER/ORG/LOC` mapped `K=4`; `MISC` OOO; `TIME/NUM` masked) | `{sum(fresh_m['partition_breakdown'][p]['by_source']['atlas:source:re-docred:v1'] for p in ('DA-ACQ','DA-CAL','DA-SELECT','DA-FRESH'))}` |
| **CRAFT v5.0.2** (`train+dev` ONLY) | Fresh Family 2 · Biomedical PMC OA | `aa33f367b13eae8d50d2c312d6204e9b90ee43bf` | `CC-BY-3.0` | `H1` | `COMPLETE_WITHIN_DECLARED_SCOPE` (`PR/CHEBI/NCBITaxon/CL/SO/UBERON/MONDO` as `OOO`, `IDENTITY`, `APPOS`, nested `NP`) | `67` |

## 2. Investigated & Excluded / Quarantined Candidates
- **DWIE:** **REJECTED** (`UNRESOLVED_UNDERLYING_TEXT_RIGHTS`). Annotations exist in repo, but article texts require scraping live Deutsche Welle pages (`src/dwie_download.py`); excluded per Sections 2.2 & 8.
- **PreCo:** **REJECTED_FOR_PRIMARY** (`NON_COMMERCIAL_FORM_GATED` + `COREF_ONLY`, zero named-entity typing supervision).
- **WikiCoref (`L16-1021`):** **QUARANTINED_SUPPLEMENTAL** — coreference is human-annotated across 30 Wikipedia articles, but CoNLL column-10 NER tags (`PERSON`/`GPE`/`LOC`/`NORP`) were populated by Stanford CoreNLP rather than human NE curators, and mirror lacks explicit redistribution license.
- **GENTLE:** **EXCLUDED** (explicitly removed even from `gum/coref/gum/tsv/` staging; reserved OOD challenge corpus).
- **AMALGUM & DocRED `train_distant.json`:** **EXCLUDED** (machine-generated / distant-supervision labels prohibited from primary).
- **Designated Official Test Splits (`LA2-NC14`):** Strictly excluded `CRAFT craft-ids-test.txt` (`30` articles), `Re-DocRED test_revised.json` (`500` docs), and `DocRED test.json.gz`.
""")

# 2. HISTORICAL-DISCOURSE-EXTENSION-REPORT.md
write_doc("HISTORICAL-DISCOURSE-EXTENSION-REPORT.md", f"""
# LA-02 · Historical Discourse Extension Report (`DA-REG`)

**Sources:** `GUM V12.2.0` (`226` strict-admitted / `227` total normalized) + `LitBank v1` (`100` docs). All `326` admitted documents are permanently **EXPOSED** (`DA-REG` regression & diagnostic evaluation only; `0` fresh eligibility).

## Exact Coordinate Alignment & Recovered Layers
- **GUM V12.2.0:**
  - Verified **1-to-1 sequential token alignment (`227/227` docs)** between upstream `coref/gum/tsv/*.tsv` (`1d999e5a0327ecb83015007774f6a9be23ecbc41`) and local `sources/raw/gum/dep/*/*.conllu` mapped to `normalized/documents/documents.parquet` UTF-8 bytes (`0` unaligned tokens).
  - Extracted `Entity=(...)` coreference clusters, `coref/ana/cata`, explicit `appos`, and `bridge:*` discourse edges (`0` quarantined GUM relations).
  - Note on `LA-01R` admission: `226` GUM docs are strict-admitted in `DA-REG`; the `1` partition-closure-excluded GUM doc from `LA-01R` remains tracked cleanly in `regression/` and excluded from `DA-REG` consumer metrics.
- **LitBank v1:**
  - Verified **`100/100` exact SHA-256 byte-for-byte identity** between `coref/brat/*_brat.txt` (`3e50db0ffc033d7ccbb94f4d88f6b99210328ed8`) and Atlas `documents.parquet`.
  - Aligned all `coref/brat/*_brat.ann` coreference clusters (`<ClusterName>-<id>`), `cop` (copular), `appos` (apposition), and `PROP_*/NOM_*/PRON_*` tags (`1` discontinuous span quarantined cleanly in `MENTION-ALIGNMENT-RECEIPT.json`).

## `DA-REG` Relationship Inventory (`167,649` Edges Across `326` Docs)
| Normalized Edge Type | Total `DA-REG` | `GUM V12.2.0` (`226`) | `LitBank v1` (`100`) |
|---|---:|---:|---:|
| `IDENTITY` | `{cov_p['DA-REG']['relationship_type_counts']['IDENTITY']}` | `{cov_s['DA-REG::GUM_V12.2.0']['relationship_type_counts']['IDENTITY']}` | `{cov_s['DA-REG::LitBank_v1']['relationship_type_counts']['IDENTITY']}` |
| `BRIDGING` | `{cov_p['DA-REG']['relationship_type_counts']['BRIDGING']}` | `{cov_s['DA-REG::GUM_V12.2.0']['relationship_type_counts']['BRIDGING']}` | `0` |
| `APPOSITION` | `{cov_p['DA-REG']['relationship_type_counts']['APPOSITION']}` | `{cov_s['DA-REG::GUM_V12.2.0']['relationship_type_counts']['APPOSITION']}` | `{cov_s['DA-REG::LitBank_v1']['relationship_type_counts']['APPOSITION']}` |
| `COPULAR` | `{cov_p['DA-REG']['relationship_type_counts']['COPULAR']}` | `0` | `{cov_s['DA-REG::LitBank_v1']['relationship_type_counts']['COPULAR']}` |
| `CONTAINMENT` | `{cov_p['DA-REG']['relationship_type_counts']['CONTAINMENT']}` | `{cov_s['DA-REG::GUM_V12.2.0']['relationship_type_counts']['CONTAINMENT']}` | `{cov_s['DA-REG::LitBank_v1']['relationship_type_counts']['CONTAINMENT']}` |
| `UNMAPPED_DISCOURSE` | `{cov_p['DA-REG']['relationship_type_counts']['UNMAPPED_DISCOURSE']}` | `{cov_s['DA-REG::GUM_V12.2.0']['relationship_type_counts']['UNMAPPED_DISCOURSE']}` | `0` |
""")

# 3. NATIVE-DOCUMENT-GEOMETRY-REPORT.md
write_doc("NATIVE-DOCUMENT-GEOMETRY-REPORT.md", f"""
# LA-02 · Native Document Geometry Report

**Principle (Section 10):** Preserve genuine paragraph boundaries where present in source text; NEVER fabricate paragraph breaks or concatenate unrelated sentences (`LA2-NC17`).

| Partition / Source | Docs | `ORIGINAL_SOURCE_BYTES` & `original_paragraph_geometry` | `RECONSTRUCTED_TOKEN_BYTES` & `reconstructed_sentence_sequence` | Mean Pars / Doc | Mean Sents / Doc | Mean Tokens / Doc |
|---|---:|---:|---:|---:|---:|---:|
| **`DA-REG` (`GUM + LitBank`)** | `{cov_p['DA-REG']['documents']}` | **`{cov_p['DA-REG']['original_paragraph_docs']}` (`100%`)** | `0` | `{cov_p['DA-REG']['paragraphs_per_doc']['mean']}` | `{cov_p['DA-REG']['sentences_per_doc']['mean']}` | `{cov_p['DA-REG']['length_tokens']['mean']}` |
| **`DA-ACQ`** | `{cov_p['DA-ACQ']['documents']}` | `{cov_p['DA-ACQ']['original_paragraph_docs']}` (`CRAFT`) | `{cov_p['DA-ACQ']['reconstructed_sequence_docs']}` (`Re-DocRED`) | `{cov_p['DA-ACQ']['paragraphs_per_doc']['mean']}` | `{cov_p['DA-ACQ']['sentences_per_doc']['mean']}` | `{cov_p['DA-ACQ']['length_tokens']['mean']}` |
| **`DA-CAL`** | `{cov_p['DA-CAL']['documents']}` | `{cov_p['DA-CAL']['original_paragraph_docs']}` (`CRAFT`) | `{cov_p['DA-CAL']['reconstructed_sequence_docs']}` (`Re-DocRED`) | `{cov_p['DA-CAL']['paragraphs_per_doc']['mean']}` | `{cov_p['DA-CAL']['sentences_per_doc']['mean']}` | `{cov_p['DA-CAL']['length_tokens']['mean']}` |
| **`DA-SELECT`** | `{cov_p['DA-SELECT']['documents']}` | `{cov_p['DA-SELECT']['original_paragraph_docs']}` (`CRAFT`) | `{cov_p['DA-SELECT']['reconstructed_sequence_docs']}` (`Re-DocRED`) | `{cov_p['DA-SELECT']['paragraphs_per_doc']['mean']}` | `{cov_p['DA-SELECT']['sentences_per_doc']['mean']}` | `{cov_p['DA-SELECT']['length_tokens']['mean']}` |
| **`DA-FRESH` (`CRAFT + Re-DocRED`)** | `{cov_p['DA-FRESH']['documents']}` | **`{cov_p['DA-FRESH']['original_paragraph_docs']}` (`CRAFT`: mean `102.3` pars, `6,685` tok)** | `{cov_p['DA-FRESH']['reconstructed_sequence_docs']}` (`Re-DocRED`: `1` block, `8.7` sents) | `{cov_p['DA-FRESH']['paragraphs_per_doc']['mean']}` | `{cov_p['DA-FRESH']['sentences_per_doc']['mean']}` | `{cov_p['DA-FRESH']['length_tokens']['mean']}` |

- Every byte offset (`[start_byte, end_byte)`) across all `{ment_r['total_occurrences_across_all_partitions']}` occurrences verified exact UTF-8 decoding and verbatim surface equality (`utf8_interval_failures: 0`).
""")

# 4. DISCOURSE-RELATIONSHIP-ABI.md
write_doc("DISCOURSE-RELATIONSHIP-ABI.md", f"""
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
""")

# 5. DISCOURSE-COVERAGE-ATLAS.md
write_doc("DISCOURSE-COVERAGE-ATLAS.md", f"""
# LA-02 · Discourse Coverage Atlas

**Receipt:** `DISCOURSE-PARTITION-MANIFEST.json` · Zero unexposed `LA-01R` contamination (`CROSS-ATLAS-EXPOSURE-FIREWALL.json`).

## Partition Comparison (Section 15 Required Coverage Dimensions)
| Metric | `DA-REG` (`326`) | `DA-ACQ` (`491`) | `DA-CAL` (`164`) | `DA-SELECT` (`164`) | `DA-FRESH` (`150`) |
|---|---:|---:|---:|---:|---:|
| Independent Sources | `GUM` (`226`) + `LitBank` (`100`) | `CRAFT` (`31`) + `Re-DocRED` (`460`) | `CRAFT` (`10`) + `Re-DocRED` (`154`) | `CRAFT` (`10`) + `Re-DocRED` (`154`) | `CRAFT` (`16`) + `Re-DocRED` (`134`) |
| Total Occurrences | `{cov_p['DA-REG']['occurrences_total']}` | `{cov_p['DA-ACQ']['occurrences_total']}` | `{cov_p['DA-CAL']['occurrences_total']}` | `{cov_p['DA-SELECT']['occurrences_total']}` | `{cov_p['DA-FRESH']['occurrences_total']}` |
| Entity-Supervised Occs (`M_entity`) | `{cov_p['DA-REG']['entity_supervised_occurrences']}` | `{cov_p['DA-ACQ']['entity_supervised_occurrences']}` | `{cov_p['DA-CAL']['entity_supervised_occurrences']}` | `{cov_p['DA-SELECT']['entity_supervised_occurrences']}` | `{cov_p['DA-FRESH']['entity_supervised_occurrences']}` |
| Typed `K=4` Occs (`M_type`) | `{cov_p['DA-REG']['typed_in_ontology_occurrences']}` | `{cov_p['DA-ACQ']['typed_in_ontology_occurrences']}` | `{cov_p['DA-CAL']['typed_in_ontology_occurrences']}` | `{cov_p['DA-SELECT']['typed_in_ontology_occurrences']}` | `{cov_p['DA-FRESH']['typed_in_ontology_occurrences']}` |
| Out-of-Ontology (`OOO`) Entities | `{cov_p['DA-REG']['out_of_ontology_entity_occurrences']}` | `{cov_p['DA-ACQ']['out_of_ontology_entity_occurrences']}` | `{cov_p['DA-CAL']['out_of_ontology_entity_occurrences']}` | `{cov_p['DA-SELECT']['out_of_ontology_entity_occurrences']}` | `{cov_p['DA-FRESH']['out_of_ontology_entity_occurrences']}` |
| Exact Entity Repetition Rate | `{cov_p['DA-REG']['exact_repetition_entity_rate_pct']}%` | `{cov_p['DA-ACQ']['exact_repetition_entity_rate_pct']}%` | `{cov_p['DA-CAL']['exact_repetition_entity_rate_pct']}%` | `{cov_p['DA-SELECT']['exact_repetition_entity_rate_pct']}%` | **`{cov_p['DA-FRESH']['exact_repetition_entity_rate_pct']}%`** |
| Docs with Entity Repetition | `{cov_p['DA-REG']['docs_with_entity_repetition_pct']}%` | `{cov_p['DA-ACQ']['docs_with_entity_repetition_pct']}%` | `{cov_p['DA-CAL']['docs_with_entity_repetition_pct']}%` | `{cov_p['DA-SELECT']['docs_with_entity_repetition_pct']}%` | **`{cov_p['DA-FRESH']['docs_with_entity_repetition_pct']}%`** |
| Nested Occurrences | `{cov_p['DA-REG']['nested_occurrences']}` | `{cov_p['DA-ACQ']['nested_occurrences']}` | `{cov_p['DA-CAL']['nested_occurrences']}` | `{cov_p['DA-SELECT']['nested_occurrences']}` | `{cov_p['DA-FRESH']['nested_occurrences']}` |
| Multi-Mention Identity Clusters | `{cov_p['DA-REG']['multi_mention_identity_clusters']}` | `{cov_p['DA-ACQ']['multi_mention_identity_clusters']}` | `{cov_p['DA-CAL']['multi_mention_identity_clusters']}` | `{cov_p['DA-SELECT']['multi_mention_identity_clusters']}` | `{cov_p['DA-FRESH']['multi_mention_identity_clusters']}` |
| Alias-Diverse Clusters (`>=2` surfs) | `{cov_p['DA-REG']['alias_diverse_clusters']}` (`{cov_p['DA-REG']['alias_diversity_among_multi_pct']}%`) | `{cov_p['DA-ACQ']['alias_diverse_clusters']}` (`{cov_p['DA-ACQ']['alias_diversity_among_multi_pct']}%`) | `{cov_p['DA-CAL']['alias_diverse_clusters']}` (`{cov_p['DA-CAL']['alias_diversity_among_multi_pct']}%`) | `{cov_p['DA-SELECT']['alias_diverse_clusters']}` (`{cov_p['DA-SELECT']['alias_diversity_among_multi_pct']}%`) | **`{cov_p['DA-FRESH']['alias_diverse_clusters']}` (`{cov_p['DA-FRESH']['alias_diversity_among_multi_pct']}%`)** |
| Contradictory Same-Surface Clusters | `{cov_p['DA-REG']['contradictory_same_surface_distinct_clusters']}` (`{cov_p['DA-REG']['docs_with_contradictory_surface_bindings']}` docs) | `{cov_p['DA-ACQ']['contradictory_same_surface_distinct_clusters']}` (`{cov_p['DA-ACQ']['docs_with_contradictory_surface_bindings']}` docs) | `{cov_p['DA-CAL']['contradictory_same_surface_distinct_clusters']}` (`{cov_p['DA-CAL']['docs_with_contradictory_surface_bindings']}` docs) | `{cov_p['DA-SELECT']['contradictory_same_surface_distinct_clusters']}` (`{cov_p['DA-SELECT']['docs_with_contradictory_surface_bindings']}` docs) | **`{cov_p['DA-FRESH']['contradictory_same_surface_distinct_clusters']}` (`{cov_p['DA-FRESH']['docs_with_contradictory_surface_bindings']}` docs)** |

## Contrast Against `LA-01R` Short-Doc Fresh Populations
In `DV-00A.3b-R` (`AG_NATURAL_FRESH`), `Few-NERD` / `CrossNER` / `WNUT17` exhibited only `4.0%–5.2%` surface repetition and `0.0%` nesting. In **`DA-FRESH`**, **`97.33%` of documents** exhibit entity repetition (`82.31%` entity occurrence repetition; `38.36%` in Wikipedia `Re-DocRED` alone and `91.89%` in `CRAFT` biomedical full-text articles).
""")

# 6. NATURAL-WITNESS-DISTANCE-ATLAS.md
write_doc("NATURAL-WITNESS-DISTANCE-ATLAS.md", f"""
# LA-02 · Natural Witness Distance & Temporal Availability Atlas

## `IDENTITY` Witness Distance Distribution (Sentences, Paragraphs, Tokens)
| Slice | `IDENTITY` Links | Sent Dist (med / p90 / max) | Par Dist (med / p90) | Tok Dist (med / p90 / max) | Earlier Witness % | Later Witness % | Both % |
|---|---:|---|---|---|---:|---:|---:|
| `DA-REG::GUM` (`226`) | `{cov_s['DA-REG::GUM_V12.2.0']['identity_link_distance']['identity_links']}` | `2.0 / 27.0 / 214` | `0.0 / 9.0` | `32.0 / 516.0 / 1,850` | `77.34%` | `77.34%` | `54.68%` |
| `DA-REG::LitBank` (`100`) | `{cov_s['DA-REG::LitBank_v1']['identity_link_distance']['identity_links']}` | `3.0 / 56.0 / 178` | `3.0 / 56.0` | `74.0 / 1,397.0 / 3,376` | `90.73%` | `90.73%` | `81.46%` |
| `DA-FRESH::Re-DocRED` (`134`) | `{cov_s['DA-FRESH::Re-DocRED']['identity_link_distance']['identity_links']}` | `2.0 / 7.0 / 17` | `0.0 / 0.0` (seq) | `55.0 / 173.0 / 404` | `67.32%` | `67.32%` | `34.63%` |
| **`DA-FRESH::CRAFT` (`16`)** | **`{cov_s['DA-FRESH::CRAFT_v5']['identity_link_distance']['identity_links']}`** | **`23.0 / 231.0 / 490`** | **`6.0 / 58.0`** | **`489.0 / 4,982.0 / 10,951`** | **`78.40%`** | **`78.40%`** | **`56.80%`** |
| **`DA-FRESH` Combined (`150`)** | `{cov_p['DA-FRESH']['identity_link_distance']['identity_links']}` | `17.0 / 223.0 / 490` | `4.0 / 56.0` | `360.0 / 4,843.0 / 10,951` | `77.37%` | `77.37%` | `54.74%` |

## Scientific Implications for `WM-01`
- **Forward vs Bidirectional asymmetry:** Across all multi-mention cluster occurrences, `67.3%–90.7%` possess an *earlier* witness (`causal` regime) and symmetrically `67.3%–90.7%` possess a *later* witness (`offline` backward-only), while in `Re-DocRED` `65.4%` of multi-cluster mentions have **one-sided** context only (first or last in chain — proving why bidirectional `W6` materially expands witness reach!).
- **`CRAFT` stresses extreme-gap memory:** Median `IDENTITY` witness span is **`489` tokens** (`p90 = 4,982` tokens, max `10,951`), directly discriminating selective vs scalar forgetting (`WM-H05`) across 100+ intervening paragraphs.
""")

# 7. IDENTITY-AND-STRUCTURAL-COVERAGE-REPORT.md
write_doc("IDENTITY-AND-STRUCTURAL-COVERAGE-REPORT.md", f"""
# LA-02 · Identity, Alias Diversity & Structural Containment Report

## Structural Complementary Coverage Across Sources
- **Typing + Identity (`Re-DocRED` + `DA-REG`):** Only `Re-DocRED` (fresh: `2,382` typed `K=4` occs in `DA-FRESH`, `7,785` in `DA-ACQ`) and `DA-REG` (`15,478` typed in-ontology occs across `GUM` + `LitBank`) supply simultaneous `K=4` (`PERSON/ORG/PLACE`) typing AND gold `IDENTITY` clusters.
- **Full-Article Geometry + Nesting + OOO (`CRAFT` + `DA-REG`):**
  - `DA-FRESH::CRAFT` supplies `8,896` nested mentions, `185` entity-in-entity containment pairs, `599` `APPOSITION` edges, and `13,346` domain biological entity mentions (`ENTITY_OUT_OF_ONTOLOGY`, `type_sup = false`).
  - `DA-FRESH::Re-DocRED` has only `7` nested mentions (`5` entity-in-entity pairs) because DocRED annotators rarely nest shorter `vertexSet` mentions inside longer ones — a real source property recorded transparently rather than synthesized.
  - `DA-REG` (`GUM` + `LitBank`) remains the primary **general-domain** regression source combining `K=4` named entities, `10,361` entity-in-entity nesting pairs, `1,037` `APPOSITION`, `466` `COPULAR`, and `4,843` `BRIDGING` edges.
""")

# 8. DV-DISCOURSE-V1-CONSUMER-CONTRACT.md
write_doc("DV-DISCOURSE-V1-CONSUMER-CONTRACT.md", f"""
# `dv-discourse-v1` Validated Consumer Interface Contract

**Location on Drive D:** `D:\\Kinetic-Kammi\\Research-Banks\\Linguistic-Atlas\\extensions\\la-02-discourse-v01\\views\\dv-discourse-v1\\`  
**Isolation Proof:** `EVALUATOR-ISOLATION-RECEIPT.json` (`LA2-NC15`, `LA2-NC16` exact SHA-256 perturbation invariance).

## 1. Stream Inventory & Access Rules
| Stream File | Docs | Role | Exposed Supervision |
|---|---:|---|---|
| `da_acq_operational.jsonl` / `da_acq_supervised.jsonl` | `{cov_p['DA-ACQ']['documents']}` | Fresh acquisition (`CRAFT` `31` + `Re-DocRED` `460`) | Operational text/geometry only vs authorized `M_entity/M_type/M_identity/M_boundary/M_discourse` |
| `da_cal_operational.jsonl` / `da_cal_supervised.jsonl` | `{cov_p['DA-CAL']['documents']}` | Fresh calibration (`CRAFT` `10` + `Re-DocRED` `154`) | Operational vs authorized calibration masks |
| `da_select_operational.jsonl` + `evaluator_only/da_select_evaluator.jsonl` | `{cov_p['DA-SELECT']['documents']}` | Model selection (`CRAFT` `10` + `Re-DocRED` `154`) | Operational stream strips ALL gold fields (`0` label keys); evaluator stream restricted to scoring harness |
| `da_fresh_operational.jsonl` + `evaluator_only/da_fresh_evaluator.jsonl` | `{cov_p['DA-FRESH']['documents']}` | Evaluator-only fresh discourse (`CRAFT` `16` + `Re-DocRED` `134`) | **STRICT EVALUATOR-ONLY:** `da_fresh_operational.jsonl` SHA-256 `{ei['da_fresh_operational_sha256'][:24]}...` verified invariant under annotation perturbation |
| `da_reg_operational.jsonl` + `evaluator_only/da_reg_evaluator.jsonl` | `{cov_p['DA-REG']['documents']}` | Exposed historical regression (`GUM` `226` + `LitBank` `100`) | Regression & diagnostic evaluation ONLY; never eligible for fresh admission |

## 2. Fail-Closed Mask Rules for Future `WM-01A` Consumers
1. Never treat unannotated capitalized spans in `Re-DocRED` (`PARTIALLY_ANNOTATED`) or `TIME`/`NUM` (`entity_sup = false`) as non-entity negatives (`LA2-NC12`).
2. Never infer `CONTAINMENT` (`CONTAINS` / `CONTAINED_BY`) as referential `IDENTITY` (`LA2-NC09`).
3. Keep `DA-REG` (`GUM` + `LitBank`) strictly segregated in `EXPOSED_REGRESSION_ONLY` reports separate from untouched `DA-FRESH`.
""")

# 9. NEGATIVE-DATA-LEDGER.md
write_doc("NEGATIVE-DATA-LEDGER.md", f"""
# LA-02 · Negative Data, Limitations, Firewall Rejections & Audit Ledger

1. **Zero Unexposed Long Docs in `LA-01R` (`LA2-0`):** Reconciled `18,608` exposed IDs identically (`17,584 strict_primary + 1,024 kb_weak K1 = 18,608`); confirmed `0/226` GUM and `0/100` LitBank docs remained unexposed.
2. **Aggressive Cross-Atlas Wikipedia Pruning (`Re-DocRED`):** Screening `3,553` `train_revised + dev_revised` Wikipedia docs against all `175,791` `LA-00/LA-01R` documents excluded **`2,651` docs (`2,248` 6-gram overlaps, `41` sentence containments, `10` GUM wiki titles, `352` too short/sparse)**, retaining `902` strictly clean zero-6gram Wikipedia docs.
3. **Incidental Cross-Source Boilerplate Audit (`CRAFT`):** `60/67` full-length PMC biomedical papers matched at least one generic 6-gram in `LA-01R` (`"from the national institutes of health"`, `"it is important to note that"`, etc.) with **`0` document hash, `0` PMID, and `0` sentence matches**. We initially saw a 39-article spurious clustering from shared NIH/HHMI funding phrasing before correcting `CRAFT` internal component closure to `>= 12`-word non-grant sentences (`67/67` admitted cleanly, balanced `31/10/10/16`).
4. **No Single Fresh Corpus Combines Everything:**
   - `Re-DocRED` (`902` docs) gives `PERSON/ORG/PLACE` + `vertexSet` coref + Wikidata relations, **but** uses `reconstructed_sentence_sequence` (`median 8 sents / 187 tok`), `PARTIALLY_ANNOTATED` coverage, and rare nesting (`7` nested spans in `DA-FRESH`).
   - `CRAFT v5.0.2` (`67` docs) gives `ORIGINAL_SOURCE_BYTES` full articles (`mean 6,685 tok / 102 pars`), `APPOSITION`, deep nesting (`8,896` in `DA-FRESH`), and long gaps (`p90 = 4,982 tok`), **but** only domain biomedical entity spans (`ENTITY_OUT_OF_ONTOLOGY`, `type_sup = false`).
5. **Source Rejections & Quarantined Coordinates:** Rejected `DWIE` (unresolved DW text rights), `PreCo` (form-gated NC + coref-only), `GENTLE` (OOD challenge split), `AMALGUM` (machine labels), `DocRED distant/test`, `CRAFT test (30)`. Quarantined `1` discontinuous LitBank annotation and discontinuous multi-span XML items (`{fw['craft_screening'].get('quarantined', 0)}` / logged in `MENTION-ALIGNMENT-RECEIPT.json`) rather than guessing coordinates.
6. **Memory / Size Stop Caught & Resolved:** Uncompressed pairwise $O(n^2)$ `IDENTITY` edges plus inline JSON relationships breached `512 MiB` (`1,019.56 MiB` and `572.65 MiB`). Switched bulk tables to ZSTD Parquet + lossless `O(n)` consecutive/anchor `IDENTITY` links (`identity_cluster_id` retained per occurrence) + compact consumer fields, finishing at **`{res['drive_d_total_mib']} MiB <= 512.0 MiB`**.
""")

# 10. SCIENTIST-HANDOFF.md (All 14 Section 20 Questions)
write_doc("SCIENTIST-HANDOFF.md", f"""
# LA-02 · Scientist Handoff & Direct Answers to All 14 Commission Questions

**Terminal Disposition:** **`LA02_DISCOURSE_FOUNDATION_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW`** · **Qualification:** `HOLD` (`Authority: proposed`)  
**Negative Controls:** `{nc['passed']}/{nc['total']} PASS` · **Drive D Storage:** `{res['drive_d_total_mib']} MiB / {res['drive_d_ceiling_mib']} MiB` (`0` bulk files on Drive C:)

1. **How many genuinely unexposed independent long-document roots were admitted?**  
   **`969` completely unexposed independent roots** (`966` distinct cross-document components) across **2 independent source families** (`902` zero-6-gram-overlap Wikipedia `Re-DocRED` + `67` full-length biomedical PMC `CRAFT v5.0.2`), partitioned into **`DA-ACQ: 491`**, **`DA-CAL: 164`**, **`DA-SELECT: 164`**, and evaluator-only **`DA-FRESH: 150` (`134` Wikipedia + `16` full PMC articles)**.

2. **Which sources provide valid named-entity and identity supervision together?**  
   - **In-ontology `K=4` (`PERSON`/`ORG`/`PLACE`) + `IDENTITY`:** **`Re-DocRED`** (`902` fresh docs; `2,382` typed + `527` `MISC` OOO occs in `DA-FRESH`) and historical **`DA-REG`** (`226 GUM + 100 LitBank`: `15,478` typed + `4,939` OOO occs).
   - **Out-of-ontology biomedical entities (`entity_sup=true, type_sup=false`) + `IDENTITY` + `APPOSITION`:** **`CRAFT v5.0.2`** (`67` fresh docs; `13,346` OOO biomedical entities in `DA-FRESH`).

3. **Which sources provide only partial or relationship-specific supervision?**  
   - **`Re-DocRED`** is **`PARTIALLY_ANNOTATED`** (salient entity-graph mentions only; `TIME`/`NUM` masked out of `M_entity`, zero implied negative authority for unannotated NPs).
   - **`WikiCoref` (`30` docs)** and **`PreCo`** are documented as relationship/coref-only / form-gated in `SOURCE-FEASIBILITY-ATLAS.md` and excluded from primary named-entity admission (`DWIE` excluded on unresolved text rights).

4. **Were the historical GUM and LitBank annotation layers aligned successfully?**  
   **Yes — 100% deterministic alignment.** `227/227` GUM V12.2.0 docs matched 1-to-1 sequentially between `coref/gum/tsv/*.tsv`, `dep/*.conllu`, and `documents.parquet` (`0` quarantined GUM edges); `100/100` LitBank docs matched `coref/brat/*_brat.txt` byte-for-byte SHA-256 (`1` discontinuous relation span quarantined), emitting `{cov_p['DA-REG']['relationship_type_counts']}` across `326` strict-admitted `DA-REG` docs.

5. **How much original document geometry survived?**  
   `100%` of **`DA-REG` (`326/326`: `GUM + LitBank`)** and **`100%` of `CRAFT v5.0.2` (`67/67`, `16/16` in `DA-FRESH`, mean `102.3` paragraphs / `6,685` tokens)** preserve `ORIGINAL_SOURCE_BYTES` and `original_paragraph_geometry`. All `902` `Re-DocRED` documents explicitly declare `RECONSTRUCTED_TOKEN_BYTES` and `reconstructed_sentence_sequence` (`1` sequence block per doc, zero fabricated paragraph breaks).

6. **What annotation and licensing limitations remain?**  
   - `Re-DocRED`: `MIT` (annotations) + Wikipedia `CC-BY-SA`, `PARTIALLY_ANNOTATED`, minimal nesting (`7` nested spans in `DA-FRESH`), no original `\n\n` paragraph breaks.
   - `CRAFT v5.0.2`: `CC-BY-3.0`, all human concept annotations are biomedical (`PR/CHEBI/NCBITaxon/CL/SO/UBERON/MONDO` -> `ENTITY_OUT_OF_ONTOLOGY`, `type_sup = false`).
   - `GUM V12.2.0` retains `87` `NONCOMMERCIAL_RESEARCH_ONLY` docs inside `DA-REG` (`EXPOSED_REGRESSION_ONLY`).

7. **How many cross-Atlas overlaps were detected?**  
   Screening against all **`175,791` existing Atlas documents** (`2.78M+` 6-grams + `GUM wiki_map.tab`) detected and **excluded `2,299` overlapping Wikipedia candidates** in `Re-DocRED` (`2,248` 6-gram overlaps, `41` sentence containments, `10` `GUM` titles, plus `352` short/sparse filtered), and audited `60/67` `CRAFT` papers for incidental funding/academic 6-gram phrasing with **`0` document/PMID/sentence matches** — leaving **`0` residual cross-Atlas overlap** across all `969` fresh docs.

8. **How much exact repetition, alias diversity and nested recognition is available?**  
   In untouched **`DA-FRESH` (`150` docs)**: **`82.31%` exact entity repetition rate** (`97.33%` of docs; `38.36%` in `Re-DocRED` vs `91.89%` in `CRAFT`), **`60.87%` alias diversity** (`2,347 / 3,856` multi-mention identity clusters; `43.55%` in `Re-DocRED` vs `63.56%` in `CRAFT`), **`8,903` nested occurrences** (`8,896` in `CRAFT`, `7` in `Re-DocRED`), and **`213` contradictory same-surface distinct-identity bindings** across `27` docs. In **`DA-REG` (`326` docs)**: `41.46%` repetition, **`82.47%` alias diversity** (`9,301 / 11,278`), and `26,856` nested occurrences (`10,361` entity-in-entity pairs).

9. **How large and distant are the identity clusters?**  
   `DA-FRESH` holds `5,999` clusters (`3,856` multi-mention; `22,508` `IDENTITY` links): overall median link span **`17` sentences / `4` paragraphs / `360` tokens** (`p90 = 223` sentences / `56` paragraphs / `4,843` tokens, max `10,951` tokens — driven by `CRAFT`'s `489` median / `4,982` p90 tokens, alongside `Re-DocRED`'s `2` sent / `55` token median).

10. **How much potentially useful evidence occurs before versus after target mentions?**  
    In `DA-FRESH`, **`77.37%`** of multi-mention cluster occurrences have an *earlier* witness (`67.32%` `Re-DocRED`, `78.40%` `CRAFT`), **`77.37%`** have a *later* witness, and **`54.74%`** have *both* (`34.63%` `Re-DocRED`, `56.80%` `CRAFT`) — quantifying directly why offline bidirectional `W6` has a `22.6%–32.7%` suffix-only witness reach over strictly causal streaming!

11. **Is the fresh evaluation population adequate for WM-01A?**  
    **Yes, with source-role stratification documented explicitly (`WM01A-READINESS.md`).** `DA-FRESH` (`150` untouched roots: `134` Wikipedia + `16` full PMC articles, `0` cross-Atlas leakage) exceeds the `20–30` root planning target by `5×` and covers entity repetition (`97.3%` docs), alias diversity (`60.9%`), contradictory surface ambiguity (`213` cases), long-range forgetting (`10,951` tokens), apposition (`599`), and nested OOO recognition (`8,896` nested). Its complementary limits (`Re-DocRED` partial typing / medium length; `CRAFT` OOO bio entities) are paired cleanly with `DA-REG` (`GUM + LitBank`) for general-domain multi-paragraph `K=4` regression.

12. **Can the operational consumer access evaluator-only information?**  
    **No (`0` keys, perturbation-invariant SHA-256).** Verified by `LA2-NC15` (`0` forbidden keys across `da_fresh_operational.jsonl`) and `LA2-NC16` (exact SHA-256 `{ei['da_fresh_operational_sha256']}` under active perturbation of evaluator occurrences & edges).

13. **What acquisition, calibration and evaluation responsibilities are supported?**  
    `DA-ACQ` (`491` roots), `DA-CAL` (`164` roots), `DA-SELECT` (`164` roots, operational + evaluator separated), `DA-FRESH` (`150` roots, strictly evaluator-only), and `DA-REG` (`326` exposed docs, regression/diagnostics only) — supporting Stage `W1–W2` opportunity/oracle auditing, `W3–W8` exact vs associative vs modulation experiments (`Re-DocRED` for `K=4` typing/alias, `CRAFT` for long-gap admission/OOO/nesting/forgetting), and `W9` fresh natural reporting.

14. **What additional data, if any, remains necessary?**  
    None is required to start **`WM-01A` (W0–W2)** cleanly once **`DV VII / DV-EK-01`** establishes the frozen Clock 2 baseline. If a later phase (`WM-01D/E`) needs fresh *non-biomedical* 2,000+ token documents carrying complete in-ontology `K=4` (`PER/ORG/LOC`) + `BRIDGING` edges simultaneously, that would require a targeted fresh corpus beyond `Re-DocRED`/`CRAFT` (e.g., an open-licensed successor to GUM `V13+` once published).
""")

# 11. WM01A-READINESS.md
write_doc("WM01A-READINESS.md", f"""
# LA-02 -> WM-01A Readiness Handshake (`dv-discourse-v1`)

- **Foundation Status:** `LA02_DISCOURSE_FOUNDATION_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW` (`Qualification: HOLD`).
- **What `LA-02` Delivers to `WM-01A` (`Stages W0–W2`):**
  1. Untouched **`DA-FRESH` (`150` independent roots)**: `134` Wikipedia `Re-DocRED` docs (`K=4` typing + `vertexSet` coref + Wikidata relations) + `16` full-length `CRAFT` PMC papers (mean `6,685` tok, original paragraphs, `IDENTITY`/`APPOSITION`/nesting, domain `OOO` entities).
  2. Matching **`DA-ACQ` (`491`) / `DA-CAL` (`164`) / `DA-SELECT` (`164`)** splits with `0` root, `0` doc, `0` component leakage and dual source-family balance in every split.
  3. **`DA-REG` (`326` exposed docs: `226 GUM + 100 LitBank`)** with newly aligned `coref`, `appos`, `cop`, and `bridge:*` layers for non-fresh regression & `K=4` nested boundary diagnostics (`977` partial / `549` expanded residual analysis).
- **Mandatory `WM-01A` Consumer Safeguards Inherited:** Keep `DA-FRESH` strictly evaluator-only (`dv-discourse-v1/evaluator_only/`), keep `DA-REG` separate from fresh claims, never infer negatives from unannotated `Re-DocRED` spans (`PARTIALLY_ANNOTATED`), and wait for `DV VII / DV-EK-01` to freeze `W0` before running `WM-01A` execution.
""")

# 12. README.md
write_doc("README.md", f"""
# Linguistic Atlas · `LA-02` · The Discourse Atlas

**Campaign:** `linguistic-atlas-la-02-discourse-foundation-v01`  
**Authorization:** `OWNER_GO__DISCOURSE_ATLAS_FOUNDATION__FRESH_LONG_DOCUMENT_ADMISSION`  
**Terminal Disposition:** **`LA02_DISCOURSE_FOUNDATION_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW`** · **Qualification:** `HOLD`  
**Parent Binding:** `LA-01R-V01.1` (`art_6f605791b6aa02cd`), `art_f38568a28804a76f` (`DV-00A.3b-R` population manifest)  
**Drive D Immutable Extension:** `D:\\Kinetic-Kammi\\Research-Banks\\Linguistic-Atlas\\extensions\\la-02-discourse-v01\\` (`{res['drive_d_total_mib']} MiB / 512.0 MiB` ceiling; `0` bulk files on Drive C:)

## Summary Highlights
- **Stage `LA2-0` Exposure Reconciliation:** Confirmed exact `17,584 strict_primary + 1,024 kb_weak K1 = 18,608` (`0` overlap, `0` unmapped; `0` unexposed GUM/LitBank docs).
- **Stage `LA2-2` Historical Extension (`DA-REG`, `326` strict-admitted exposed docs):** Aligned `227/227` `GUM V12.2.0` (`coref/gum/tsv/` + `dep/*.conllu`) and `100/100` `LitBank` (`coref/brat/*` SHA-256 exact), yielding `167,649` typed edges (`121,790` `IDENTITY`, `4,843` `BRIDGING`, `1,037` `APPOSITION`, `466` `COPULAR`, `38,059` `CONTAINMENT`, `1,454` `UNMAPPED`).
- **Stages `LA2-3..LA2-7` Fresh Discourse Population (`969` Independent Roots Across `2` Independent Families):** Screened against all `175,791` existing Atlas docs (`0` residual overlap) and partitioned cleanly with `0` cross-partition doc/root/component overlap: **`DA-ACQ: 491`** (`31` CRAFT + `460` Re-DocRED), **`DA-CAL: 164`** (`10 + 154`), **`DA-SELECT: 164`** (`10 + 154`), and evaluator-only **`DA-FRESH: 150`** (`16 CRAFT + 134 Re-DocRED`).
- **Coverage & Controls (`LA2-8`):** `DA-FRESH` achieves `82.31%` entity repetition (`97.33%` docs), `60.87%` alias diversity, `213` contradictory same-surface distinct-identity cases, `8,903` nested spans, and `IDENTITY` distances up to `10,951` tokens (`p90 = 4,843`). **`20/20` negative controls PASS**, **`14/14` gates** complete upon `LA2-9` registration readback.

## Deliverable Index
- Reports: `LA02-EXECUTION-CONTRACT.md`, `SOURCE-FEASIBILITY-ATLAS.md`, `HISTORICAL-DISCOURSE-EXTENSION-REPORT.md`, `NATIVE-DOCUMENT-GEOMETRY-REPORT.md`, `DISCOURSE-RELATIONSHIP-ABI.md`, `DISCOURSE-COVERAGE-ATLAS.md`, `NATURAL-WITNESS-DISTANCE-ATLAS.md`, `IDENTITY-AND-STRUCTURAL-COVERAGE-REPORT.md`, `DV-DISCOURSE-V1-CONSUMER-CONTRACT.md`, `NEGATIVE-DATA-LEDGER.md`, `SCIENTIST-HANDOFF.md`, `WM01A-READINESS.md`.
- Receipts & Manifests (`18` JSON files <= `40` per folder): `PARENT-EXPOSURE-RECONCILIATION.json`, `SOURCE-LICENSE-LEDGER.json`, `ANNOTATION-AUTHORITY-LEDGER.json`, `FRESH-LONG-DOCUMENT-MANIFEST.json`, `MENTION-ALIGNMENT-RECEIPT.json`, `RELATIONSHIP-ALIGNMENT-RECEIPT.json`, `SUPERVISION-MASK-CONTRACT.json`, `CROSS-ATLAS-EXPOSURE-FIREWALL.json`, `DOCUMENT-ROOT-CLOSURE-RECEIPT.json`, `DISCOURSE-PARTITION-MANIFEST.json`, `CONSUMER-ALIGNMENT-RECEIPT.json`, `EVALUATOR-ISOLATION-RECEIPT.json`, `RESOURCE-EXPENDITURE-LEDGER.json`, `NEGATIVE-CONTROL-RECEIPT.json`, `GATE-DISPOSITION.json`, `LA02-ADMISSION-MANIFEST.json`, `LIBRARY-REGISTRATION-MANIFEST.json`, `REGISTRATION-READBACK.json`.
""")

print("Generated all 12 Markdown deliverables cleanly (13 total with LA02-EXECUTION-CONTRACT.md).")
for p in sorted(WS.glob("*")):
    if p.is_file():
        sz = p.stat().st_size
        assert sz <= 2 * 1024 * 1024, f"Too large: {p} ({sz})"
print("All Drive C deliverables verified <= 2 MiB.")
