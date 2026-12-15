# Discovery Virus Supervision Readiness Report (`DV-00A.3b · Camp III-B.2`)

**Status:** Developmental acquisition & calibration ready (`S8`–`S512` `0` shortfalls); Qualification (`Atlas-Q`) `HOLD` pending independent custody.  
**View Root:** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\views\discovery-virus\`

## 1. Grounded Supervision Budgets (`DV-SUPERVISION-BUDGETS.json`)

| Budget | Target Total | Realized Total | Per-Class (`Person`/`Org`/`Place`/`NamedArtifact`/`NonEntity`) | Shortfalls | Docs Accessed | Additional Grounded Obs in Accessed Docs |
|---|---|---|---|---|---|---|
| **`S8`** | `40` | `40` | `8 / 8 / 8 / 8 / 8` | `0` | `39` | `2,494` |
| **`S32`** | `160` | `160` | `32 / 32 / 32 / 32 / 32` | `0` | `146` | `6,444` |
| **`S128`** | `640` | `640` | `128 / 128 / 128 / 128 / 128` | `0` | `539` | `15,622` |
| **`S512`** | `2,560` | `2,560` | `512 / 512 / 512 / 512 / 512` | `0` | `2,044` | `32,080` |

*Note on Document Exposure:* Accessing multi-entity documents (especially GUM) exposes additional grounded annotations inside the same document; `SUPERVISION-LEDGER.json` accounts for both targeted seed labels and document-level exposure separately.

## 2. Supervision Pools Ready for `DV-00A.3b`

- `original_synthetic`: Immutable references in `Atlas-C` (`DEV_ORIGINAL`, `R5_EXPOSED`, `AR_FRESH`).
- `random_natural`: Hash-shuffled `budget_s512_refs.json` (`2,560` examples).
- `diverse_natural`: `pool_diverse_refs.json` (`2,048` round-robin stratified across sources & genres).
- `contrastive_natural`: `Atlas-B` (`9,500` structured teaching records + `3,500` grounded GUM `NON_ENTITY` intervals).
- `redundant_natural`: `pool_redundant_refs.json` (`2,048` high-frequency Wikipedia surfaces, `freq >= 20`).
- `mixed_natural_and_synthetic`: Controlled union of `S128`/`S512` + `Atlas-C`.

## 3. Readiness Assessment

Ready for `DV-00A.3b` without importing any pretrained model or LLM teacher. Remaining risk factors: (a) `88.7%` of lowercase `ENTITY_TYPED` spans originate from MultiCoNER V2 EN lowercase formatting, (b) `ENTITY_TYPE_UNKNOWN` relies exclusively on CrossNER `misc` (`1,441` spans), and (c) `Atlas-Q` awaits independent custodian instantiation.
