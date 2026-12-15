# The Linguistic Atlas · LA-01R (`The Anatomy of Supervision · Overlay V01.1`)

**Campaign:** `linguistic-atlas-la-01r-admission-v01`  
**Canonical Overlay Location (Drive D:):** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\overlays\la-01r-v01.1\`  
**Admission Pointer (Drive D:):** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\views\discovery-virus\LA-01R-ADMISSION-OVERLAY.json`  
**Parent Run:** `research:run:linguistic-atlas-la-00-foundation:la-00-foundation-v01:a001` (`LA-00`)  
**Terminal Disposition:** **`LA01R_ADMISSION_OVERLAY_VERIFIED__RENDEZVOUS_READY`**  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research only

## 1. Zero-Mutation Overlay Guarantee

All `11` canonical V01 tables and manifests (`documents.parquet`, `observations.parquet`, `partitions/*`, `teaching_records.jsonl`, `gum_grounded_non_entities.parquet`, `views/discovery-virus/DV-ACQUISITION-VIEW-MANIFEST.json`, etc.) remained **100% untouched** (`v01_immutability_verified = true`, [V01-IMMUTABILITY-RECEIPT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/V01-IMMUTABILITY-RECEIPT.json)). Total append-only overlay footprint on Drive D: is **`89.51 MiB`** (`0` bulk corpus bytes duplicated to Drive C:).

## 2. Verification Summary

- **`20 / 20` Integrity Controls PASS** ([LA01R-NEGATIVE-CONTROL-RECEIPT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/LA01R-NEGATIVE-CONTROL-RECEIPT.json))
- **`9 / 9` Admission Gates (`LA1R-G0..LA1R-G8`) PASS** ([LA01R-GATE-DISPOSITION.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/LA01R-GATE-DISPOSITION.json))
- **`8,897` emitted `dv-acquisition-v1` documents (`143,278` observations)** validated fail-closed across `7` streams (`0` UTF-8 errors, `0` SHA mismatches, `0` `eval` leaks, `0` `M1` labels, `0` `K1` leaks in strict primary).
