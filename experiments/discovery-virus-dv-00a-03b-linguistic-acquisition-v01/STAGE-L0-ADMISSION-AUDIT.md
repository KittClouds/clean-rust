# Stage L0 Admission Audit & Interface Readback (`L0.1–L0.3`)

**Machine Receipt:** [ATLAS-ADMISSION-READBACK.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/ATLAS-ADMISSION-READBACK.json)  
**Implementation:** [src/admission_l0.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/src/admission_l0.rs)

## 1. `LA-01R` Prerequisite Check (`L0.1` — `FAIL / HOLD`)

Inspecting Kammi Library (`0` `LA-01R` hits), Scientist Notebook (`0` `LA-01R` hits), and read-only Drive D: manifest headers (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\views\discovery-virus\DV-ACQUISITION-VIEW-MANIFEST.json`) confirms:
- **Found V01 Construction Manifest:** `"contract": "linguistic-atlas.dv-acquisition-view-manifest/v1"` (`generated_at_utc: 2026-12-06T06:35:12Z`).
- **Missing Reviewed `LA-01R` Overlay (`V01.1`):** No `LA-01R-ADMISSION-OVERLAY.json`, `LA-01R-ADMISSION-RECEIPT.json`, or reviewed admission-view manifest exists yet.
- **Specific Blocking Gaps (Consistent with `note_ab68aa20b2fa466a`):**
  1. Per-source authority quarantine (`H1/H2` strict primary vs `K1` MultiCoNER v2 Wikipedia/Wikidata weak lane vs `D1` GUM deterministic negatives vs `M1` rejection).
  2. Per-document license gating (GUM per-genre NC clauses, WNUT internal-only restrictions).
  3. Near-duplicate (`9,512` prefix clusters) and `Atlas-B` contrastive-endpoint partition closure.
  4. Strict exclusion of exposed `Atlas-C` (`DEV_ORIGINAL / R5 / AR_FRESH`) panels from natural training.
  5. Direct emission or conversion mapping into the verified **`dv-acquisition-v1`** schema (`views/discovery-virus/` currently stores ID reference lists pointing to Parquet rather than `dv-acquisition-v1` document records with byte offsets, hashes, and per-observation boolean masks).

**Action Taken (`RV-G0 FAIL -> ATLAS_ACQUISITION_ADMISSION_HOLD`):** Halted before reading `0` Parquet rows or natural annotations, preserving `0` unadmitted corpus consumption.

## 2. Authority Separation (`L0.2`) & Adapter Validation (`L0.3`)

- **`AuthorityTier` enum (`src/admission_l0.rs`):** Enforces `H1/H2` strict primary eligibility, opt-in `D1` deterministic complement, `K1` weak-lane quarantine, and hard rejection of `M1` (`model_generated`) and `U1`.
- **`dv-acquisition-v1` Synthetic Validation:** **`12 / 12`** synthetic fixtures passed (`7` masked positive examples ingested; `eval` partition, mid-codepoint UTF-8 split, `v99` contract, missing `root_id`, `model_generated`, and duplicate `doc_id` rejected fail-closed) ([ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json)).
