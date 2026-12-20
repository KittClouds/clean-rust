# Shared Laboratory Views Specification (Phase D11)

**Design Principle:** All prospective Kinetic Kammi laboratories share immutable canonical documents and observations on Drive D: (`normalized/documents/documents.parquet`, `normalized/annotations/observations.parquet`, `normalized/source-mappings/structural_layers.parquet`) via lightweight reference manifests. **Zero physical corpus copies** are created per organ, and **zero mandatory runtime dependencies** are introduced between the Atlas and production organs.

| Laboratory | Status | Prospective View Surface | Grounded Layers Exposed |
|---|---|---|---|
| **Discovery Virus** | **OPERATIONAL (`LA-00–LA-01`)** | `views/discovery-virus/` | UTF-8 entity spans, `dv_disposition` (`ENTITY_TYPED`, `ENTITY_TYPE_UNKNOWN`, `ENTITY_OUT_OF_ONTOLOGY`, `NON_ENTITY`, `PARTIAL_BOUNDARY`, `UNANNOTATED`), nested pairs, contrastive teaching records, `S8`–`S512` budgets. |
| **Alex** | `DESIGN_ONLY` | `views/alex/` (prospective) | Exact surface forms, orthography/case signatures, lexical frequency strata across documents for surface-accessibility experiments. |
| **Chrysalis** | `DESIGN_ONLY` | `views/chrysalis/` (prospective) | Recognition inventory & consolidation cohorts (`duplicate_family_id`, repeated-surface stability across registers). |
| **GENESIS** | `DESIGN_ONLY` | `views/genesis/` (prospective) | Missing-context investigations pairing local window spans with GUM full-document discourse/coreference layers for offline information-value analysis. |
| **Phoenix** | `DESIGN_ONLY` | `views/phoenix/` (prospective) | GUM `Bridge=`, `coref`, `Discourse=`, `Wiki` linking, and LitBank literary entity-coref structure for relation and semantic composition research. |
| **Memory Ascent** | `DESIGN_ONLY` | `views/memory-ascent/` (prospective) | Multi-paragraph entity continuity chains (`GUM` & `LitBank` document-level entity tracking + provenance). |
| **FIREFLY** | `DESIGN_ONLY` | `views/firefly/` (prospective) | Functional-sufficiency strata contrasting diverse vs. redundant experience pools (`pool_diverse_refs.json` vs. `pool_redundant_refs.json`) and offline structural-layer sufficiency diagnostics. |
| **FPI** | `DESIGN_ONLY` | `views/fpi/` (prospective) | Capability acquisition curves (`S8` → `S512`) and cross-ontology representation alignment (`native_label` ↔ `mapped_label`). |
| **Neural Armor** | `DESIGN_ONLY` | `views/neural-armor/` (prospective) | Ambiguity & calibration reliability strata (`ENTITY_TYPE_UNKNOWN`, conflicting-type polysemy pairs, boundary ambiguity). |
