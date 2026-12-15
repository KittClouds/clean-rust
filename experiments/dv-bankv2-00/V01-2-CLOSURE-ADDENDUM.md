# DV-BANKV2-00 · V01.2 Closure Addendum (Cross-Bank Partition, CRAFT Concept Authority, DV VII/EK-01 & FRAME)

**Parent Runs:** `research:run:dv-bankv2-00:dv-bankv2-00-v01:a001`, `research:run:dv-bankv2-00:dv-bankv2-00-v01-1:a001` (`100%` immutable; `0` tables/views modified)  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research bank

## 1. Status Disposition of All Four Pending Items

| Item | Disposition | Verified Evidence |
|---|---|---|
| **Cross-bank partition reconciliation** | **`RESOLVED_WITH_SAFE_OVERLAY`** | [CROSS-BANK-PARTITION-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/CROSS-BANK-PARTITION-RECONCILIATION.json) + `views/cross_bank_locked/safe_*_doc_refs.json` |
| **CRAFT named-entity vs nominal-concept authority** | **`RESOLVED_WITH_AUTHORITY_OVERLAY`** | [CRAFT-CONCEPT-AUTHORITY-AUDIT.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/CRAFT-CONCEPT-AUTHORITY-AUDIT.json) |
| **`DV VII` / `DV-EK-01` generation binding** | **`BLOCKED_MISSING_PREREQUISITE_GENERATION`** | [DV-VII-EK01-GENERATION-BINDING.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/DV-VII-EK01-GENERATION-BINDING.json) (matches `WM-01A` `WA-G1` fail-closed stop; zero silent waiver) |
| **FRAME acquisition** | **`DEFERRED_NON_BLOCKING`** | Recorded for immutable successor `DV-BANKV2-01` when `data.zip` arrives at `sources/manual_drop/frame_curated_21981061/` |

## 2. Cross-Bank Partition Reconciliation (`LA-02` × `DV-BANKV2-00`)

Comparing all `1,296` shared documents (`902` `Re-DocRED`, `67` `CRAFT`, `227` `GUM`, `100` `LitBank`) across `LA-02` and `DV-BANKV2-00`:
- `EXACT_MATCH`: `789` (`327` `GUM`/`LitBank` + `462` `Re-DocRED`/`CRAFT`)
- `NON_FRESH_REASSIGNMENT`: `474`
- `EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH`: `19` (`19` `CRAFT` articles exposed in `LA-02` `DA-ACQ`/`DA-CAL`/`DA-SELECT` that landed in `DV2` `DA-FRESH`)
- `LA02_FRESH_EXPOSED_IN_V2_NONFRESH`: `14` (`13` `CRAFT` + `1` `Re-DocRED` `0135_Wayne_Gretzky_Drive` reserved in `LA-02` `DA-FRESH` that landed in `DV2` non-fresh splits)
- **Safe Conservative Overlay (`views/cross_bank_locked/`):** Pins all shared roots strictly to `LA-02` partitions while keeping unshared `FantasyCoref` (`191`) and `UNER_English-EWT` (`700`) and excluding `SciER` (`90`, `LA2-X_RESTRICTED`): `DA-ACQ = 854`, `DA-CAL = 307`, `DA-SELECT = 273`, `DA-FRESH = 426`, `DA-REG = 326`, with `0` cross-partition root overlaps (`component_quarantined_aux_docs = 0`).

## 3. CRAFT Named-Entity vs. Nominal-Concept Authority

Audited all `110,923` `CRAFT v5.0.2` observations in `DV-BANKV2-00`:
- **`0` `DV K=4` (`Person`/`Organization`/`Place`/`NamedArtifact`) named-entity supervision** across all `7` CRAFT ontologies.
- **`15,485` Grounded Nominal Biomedical Concepts** (`SO: 9,442`, `CL: 6,043`, `UBERON: 0` in emitted subset): restricted strictly to concept-recognition and containment/identity; excluded from proper named-entity positive admission.
- **`35,210` Domain Biomedical OOO Concepts** (`PR: 20,168`, `CHEBI: 7,734`, `NCBITaxon: 7,308`): domain out-of-ontology biomedical concept + identity only.
- **`60,228` Coreference-Only Mentions** (`53,392` `common_nominal`, `3,703` `pronominal_mention`, `3,133` `discourse_referent`): `entity_supervision_available = false`, `identity_supervision_available = true`.

## 4. `DV VII` / `DV-EK-01` Generation Binding Status

Bank-side SHA-256 anchors for `V01`, `V01.1`, and `V01.2` are frozen in [DV-VII-EK01-GENERATION-BINDING.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/DV-VII-EK01-GENERATION-BINDING.json), while `DV_VII_composed_recognition` (`GE6+RF3+RF1+BC1+U4`) and `DV_EK_01_exact_kernel` remain `found: false` (`BLOCKED_MISSING_PREREQUISITE_GENERATION`), consistent with `WM-01A` Gate `WA-G1`.
