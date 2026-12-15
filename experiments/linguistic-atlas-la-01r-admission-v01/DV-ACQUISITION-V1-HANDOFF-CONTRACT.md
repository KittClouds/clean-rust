# `dv-acquisition-v1` Validated Consumer Interface (`LA-01R -> DV-00A.3b-L`)

**Master Admission Overlay:** [LA-01R-ADMISSION-OVERLAY.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/views/discovery-virus/LA-01R-ADMISSION-OVERLAY.json)  
**Validation Receipt:** [LA01R-NEGATIVE-CONTROL-RECEIPT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/LA01R-NEGATIVE-CONTROL-RECEIPT.json)

## 1. Exact Alignment with `DV-00A.3b-M/L` (`atlas_iface_m8::validate_and_parse_record`)

Every emitted record in `overlays/la-01r-v01.1/dv-acquisition-v1/*.jsonl` satisfies `dv-acquisition-v1` fail-closed validation while preserving lossless source metadata:
- `contract_version`: `"dv-acquisition-v1"`, `ontology_mapping_version`: `"dv-ont-k4-v1"`
- `coordinate_origin`: `"original"` (`GUM`, `LitBank`) | `"reconstructed"` (`Few-NERD`, `CrossNER`, `WNUT17`, `MultiCoNER v2`) + lossless `source_coordinate_origin`
- `annotation_contract_id`: `"gum-litbank-nested-v1"` | `"fewnerd-sup-v1"` + lossless `source_annotation_contract_id` & `source_id`
- `mapped_type`: `"PERSON"` | `"ORG"` | `"PLACE"` | `"NAMED_ARTIFACT"` | `null` (when `type_supervision_available = false`)
- `partition`: strictly `"acquisition"` or `"calibration"` (`0` `developmental_evaluation` rows in acquisition/cal streams!)
- Explicit per-observation boolean masks: `entity_supervision_available`, `type_supervision_available`, `ontology_supported`, `annotation_authority` (`H1`/`H2`/`D1`/`K1`), `native_scope_status`, plus verified `boundary_relations` (`valid_nested_named_pair`).

## 2. Validated Drive D: Streams (`8,897` Documents · `143,278` Observations · `0` Errors)

| Stream (`overlays/la-01r-v01.1/dv-acquisition-v1/`) | Docs | Emitted Obs | `entity_sup` | `type_sup` | Purpose |
|---|---:|---:|---:|---:|---|
| `strict_primary_seed0_s8.jsonl` | `39` | `2,928` | `40` | `32` | Strict-seed `S8` (`0` K1, `0` leaks) |
| `strict_primary_seed0_s32.jsonl` | `149` | `8,460` | `160` | `128` | Strict-seed `S32` (`0` K1, `0` leaks) |
| `strict_primary_seed0_s128.jsonl` | `540` | `14,416` | `640` | `512` | Strict-seed `S128` (`0` K1, `0` leaks) |
| `strict_primary_seed0_s512.jsonl` | `2,025` | `31,884` | `2,560` | `2,048` | Strict-seed `S512` (`0` K1, `0` leaks) |
| `strict_primary_acq_stratified_4096.jsonl` | `4,096` | `62,672` | `27,765` | `19,168` | Stratified strict-primary `H1/H2` acquisition pool |
| `strict_primary_cal_stratified_1024.jsonl` | `1,024` | `20,037` | `5,759` | `4,769` | Stratified strict-primary `H1/H2` calibration pool |
| `kb_weak_k1_multiconer_acq_1024.jsonl` | `1,024` | `2,881` | `1,554` | `1,406` | **Quarantined `K1` optional weak lane** |
