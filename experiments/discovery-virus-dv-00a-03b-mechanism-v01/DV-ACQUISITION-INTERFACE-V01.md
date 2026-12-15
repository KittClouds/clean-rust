# `dv-acquisition-v1` Interface Specification & Validation (`Stage M8 · GA-G11`)

**Contract Schema:** [DV-ACQUISITION-INTERFACE-SCHEMA.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/DV-ACQUISITION-INTERFACE-SCHEMA.json)  
**Fixtures & Receipt:** [ACQUISITION-ADAPTER-FIXTURE-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/ACQUISITION-ADAPTER-FIXTURE-MANIFEST.json) · [ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json)  
**Implementation:** [src/atlas_iface_m8.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/src/atlas_iface_m8.rs)

## 1. Read-Only Handshake Contract (`dv-acquisition-v1`)

The adapter isolates the mechanism core from raw external corpora by requiring every ingested document record to declare:
- Immutable byte identity: `document_id`, `document_content_sha256` (strictly matching UTF-8 `text` SHA-256), `text`, `coordinate_origin` (`original` | `reconstructed`).
- Provenance & ontology binding: `annotation_contract_id` (`fewnerd-sup-v1` | `gum-litbank-nested-v1`), `ontology_mapping_version` (`dv-ont-k4-v1`), `partition` (`acquisition` | `calibration` only — `eval` / `holdout` / `sealed` rejected fail-closed), `root_id` (non-empty).
- Explicit supervision masks per `observation`: `start_byte` / `end_byte` half-open valid UTF-8 codepoint boundaries, `native_label`, nullable `mapped_type`, `entity_target`, boolean masks `entity_supervision_available` & `type_supervision_available`, `annotation_authority` (`model_generated` rejected), and `coverage_status`.
- Separate `boundary_relations` array preserving valid nesting (`VALID_NESTED_INNER`/`OUTER`) without collapsing spans.

## 2. Fail-Closed Synthetic Fixture Validation (`12 / 12 PASS`)

- **Positive (`FIX01`–`FIX06` accepted, yielding `7` masked `TrainingExample` records):** Unicode byte offsets, nested entities, explicit common non-entities (`entity_target = false`), unsupported-ontology entity (`type_supervision_available = false`), missing/masked annotation, and `calibration` partition.
- **Negative (`FIX07`–`FIX12` rejected):** `eval` partition (`FIX07`), mid-codepoint UTF-8 split (`FIX08`), unsupported `v99` contract (`FIX09`), missing `root_id` (`FIX10`), prohibited `model_generated` authority (`FIX11`), duplicate `document_id` (`FIX12`).
