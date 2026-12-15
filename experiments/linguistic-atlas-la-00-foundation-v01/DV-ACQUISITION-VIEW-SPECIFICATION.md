# Discovery Virus Acquisition View Specification (Phase D10)

**Target Consumer:** `DV-00A.3b · Camp III-B.2 · The Generalization of Admission`  
**Contract:** `views/discovery-virus/DV-ACQUISITION-VIEW-MANIFEST.json`

## 1. Architecture (Zero Physical Duplication)

The Discovery Virus acquisition view stores **only lightweight ID selection manifests** (`document_id`, `observation_id` / `candidate_id`, `source_id`, `class`) referencing the immutable canonical Parquet tables in `normalized/`. No separate text copy of the corpus is materialized.

## 2. Supported Supervision Responsibilities

1. **Binary exact-mention admission:** Grounded `ENTITY_TYPED` spans vs. grounded `NON_ENTITY` spans (from GUM complete referring-expression complement) and `PARTIAL_BOUNDARY` contrasts.
2. **Conditional type learning:** `Person`, `Organization`, `Place`, `NamedArtifact` strictly on grounded `ENTITY_TYPED` observations (`ENTITY_TYPE_UNKNOWN` and `ENTITY_OUT_OF_ONTOLOGY` kept separate).
3. **Boundary compatibility & valid nesting:** `DV-BOUNDARY-SUPERVISION-MANIFEST.json` exposing natural `valid_nested_pair` observations from GUM/LitBank and deterministic `exact_vs_partial_boundary` contrasts.
4. **Uncertain & unsupported types:** Explicit preservation of `CrossNER:misc` (`ENTITY_TYPE_UNKNOWN`) and out-of-ontology categories (`Disease`, `Event`, `Time`, `ChemicalCompound`, etc.).
5. **Counterfactual & source-transfer supervision:** `Atlas-B` teaching records (`teaching_records.jsonl`) + `G00`/`G01`/`G10`/`G11` prospective evaluation cohorts (`DV-GENERALIZATION-COHORTS.json`).

## 3. Grounded Budgets (`S8`, `S32`, `S128`, `S512`) & Selection Pools

- Stratified per-class targets (`8`/`32`/`128`/`512` × `5` DV classes = `40`/`160`/`640`/`2,560`).
- **Shortfall honesty:** Any shortfall is reported verbatim in `DV-SUPERVISION-BUDGETS.json` and never padded with pseudo-labels.
- **Full accounting (`SUPERVISION-LEDGER.json`):** Separately accounts for grounded entity spans, grounded non-entities, validated contrasts, derived negatives, document exposure, additional annotations in accessed documents, and calibration/qualification separation.
- **Selection pools:** `original_synthetic` (`Atlas-C` ref), `random_natural` (`budget_s512_refs.json`), `diverse_natural` (`pool_diverse_refs.json`), `contrastive_natural` (`teaching_records.jsonl`), `redundant_natural` (`pool_redundant_refs.json`), and `mixed_natural_and_synthetic`.
