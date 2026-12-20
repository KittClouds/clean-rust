# Existing Laboratory Bank Inventory (Phase D0.1)

**Audit Mode:** Read-only metadata & manifest inspection only. Zero sealed holdouts or protected evaluation populations opened; zero existing banks mutated.

## 1. Inspected Existing Discovery Virus & Laboratory Populations

| Bank / Population | Location | Format & Size | Purpose & Scope | Overlap / Reuse Assessment |
|---|---|---|---|---|
| `DEV_ORIGINAL` (`DV-00A.2` / `DV-00A.2R`) | `C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03a-accessibility-ridge-v01\src\corpus_synth.rs` (`POPULATION-MANIFEST.json`) | In-code Rust deterministic synthetic generator (`seed=101`, `3,840` docs = `12` families × `80` roots × `4` variants) | Mechanistic contextual discrimination wind tunnel (`Person`, `ORG`, `PLACE`, `NAMED_ARTIFACT`, `NONENTITY`; `S8`/`S32`/`S128`; `FS_FC`/`FS_UC`/`US_FC`/`US_UC`) | Zero natural-language text. Referenced immutably in `Atlas-C` (`ATLAS-C-MECHANISTIC`); cannot supply natural linguistic diversity. |
| `R5_EXPOSED` (`DV-00A.2R`) | `discovery-virus-dv-00a-03a-accessibility-ridge-v01\src\fresh_r5.rs` (`sha256: 7d8f1ceec24af501...`) | `480` synthetic docs (`320` entities + `160` non-entities) | Regression challenge for unseen literal anchors/boundaries | Synthetic only; zero overlap with public natural corpora (`Atlas-C` regression reference). |
| `AR_FRESH` (`DV-00A.3a`) | `discovery-virus-dv-00a-03a-accessibility-ridge-v01\src\pop_ar.rs` (`sha256: 0c4b62703bee7c8c...`) | `960` synthetic docs (`240` roots, `1,040` entities + `160` NE) | Generalized candidate accessibility challenge (`AR01..AR12`) | Synthetic only; zero overlap with public natural corpora (`Atlas-C` regression reference). |
| `ff-s15-bank-01..08` / `bank-v5-methodology` | `C:\code land\clean-rust\experiments\ff-s15-bank-*`, `D:\kammi-preservation\bank-v5-methodology-v01` | Python/JSON worldgen & bank methodology | FIREFLY functional-sufficiency & world-state experiments | Structural methodology (root-disjoint partitioning, sealed custody separation, manifest hashing) reused conceptually; no NER text overlap. |
| `ctg-01-bank-07-p0` | `C:\code land\clean-rust\experiments\ctg-01-bank-07-p0`, `D:\kammi-preservation\ctg-01-bank-07-p0-v01` | Atlas/benchmark readiness harness | Bank evaluation & power methodology | Zero natural-language NER corpus overlap. |

## 2. Existing Drive D: Storage Conventions

Drive D: (`Elements`, NTFS, `2.00 TB` total, `333.14 GB` free) contains `D:\kammi-preservation` (preservation snapshots), `D:\kammi-v3-data` (V3 graph database), `D:\kammi-v3-evidence-allowlist`, and `D:\1-datalabel` (unrelated PNG screenshot archive). No `D:\Kinetic-Kammi\Research-Banks\` tree previously existed; therefore `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\` is established cleanly without colliding with or modifying any existing research bank.

## 3. Overlap & Reuse Conclusions

- **Natural-language overlap:** `0` existing laboratory banks contain Few-NERD, GUM, WNUT 2017, LitBank, CrossNER, or MultiCoNER V2 documents.
- **Protected evaluation overlap:** Existing sealed laboratory holdouts were not read; synthetic `DEV_ORIGINAL` / `R5_EXPOSED` / `AR_FRESH` use synthetic syllable stems (`Hester Albrin`, `bram`, `calt`, `Oakhaven Millworks`) disjoint from natural corpora.
- **Schema reuse:** `Split` (`acquisition`, `qualification`, `calibration`, `eval`), `Cohort` (`FS_FC`, `FS_UC`, `US_FC`, `US_UC`), `S8`/`S32`/`S128`, and 5-class DV target labels are preserved for the DV view while decoupled from source-native ontologies.
