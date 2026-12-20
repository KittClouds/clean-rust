# Parallel Expedition Binding (`Branch A: Linguistic Atlas` || `Branch B: DV-00A.3b-M`)

**Campaign:** `discovery-virus-dv-00a-03b-mechanism-v01`  
**Binding Note:** `note_a64391ab7e0e4326`  
**Rendezvous Target (Future, Separately Authorized):** `DV-00A.3b-L · Grounded Linguistic Acquisition`

## 1. Non-Interference & Division of Labor

| Responsibility | Operator A · Data (`LA-00–LA-01 · Drive D:`) | Operator B · Mechanism (`DV-00A.3b-M · Rust`) |
|---|---|---|
| Corpus acquisition & licensing | Owns (`Few-NERD`, `GUM`, `LitBank`, etc.) | **Prohibited** (zero contact) |
| Ontology mapping & partitions | Supplies normalized `mapped_type`, `root_id`, `partition` | Consumes via read-only `dv-acquisition-v1` manifest only |
| Learning & kernel architecture | Does NOT dictate Rust memory layout | Owns `M1..M5`, `K0..K4`, `BC0..BC4`, `CAL0..CAL4`, `SG0..SG5` |
| Validation before rendezvous | Data audits & firewall manifests | 12+ positive/negative synthetic interface fixtures (`Stage M8`) |
| Host resource rule | Runs Drive D: ingestion/normalization | Never reads Drive D: Atlas dirs; records continuous `GetSystemTimes` CPU load |

## 2. Frozen Handshake Schema (`dv-acquisition-v1`)

Both operators meet strictly through immutable read-only manifests satisfying `DV-ACQUISITION-INTERFACE-SCHEMA.json`:
- Half-open valid UTF-8 byte offsets `[start_byte, end_byte)` linked to immutable `document_content_sha256` and explicit `coordinate_origin` (`original` vs `reconstructed`).
- Explicit independent supervision bits `entity_supervision_available` and `type_supervision_available` (`type` unavailable never silently becomes `NonEntity`).
- Explicit `annotation_contract_id`, `ontology_mapping_version`, `partition`, `root_id`, and `annotation_authority` (`human_adjudicated`, etc. — model-generated supervision rejected fail-closed).
- Explicit `boundary_relations` allowing nested (`CONTAINS`/`CONTAINED_BY`) and partial contrast policies without forcing longest-span erasure.
