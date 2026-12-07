# Operational Relationship Atlas (`Stage B1: AQ0–AQ7`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Source Receipts:** `receipts/DA-REG-SCREENING-SUMMARY.json`, `receipts/EVALUATOR-PERTURBATION-RECEIPT.json`, `receipts/ALL-CANDIDATE-EXECUTION-RECEIPT.json`
- **Target-Blind Firewall:** All relationships are acquired exclusively from raw `OperationalDocument` structs (text, sentence/paragraph spans, `P6` candidate spans, frozen `DVRVGEN2` Pass-1 outputs) without access to gold spans, gold types, gold coreference clusters, or source labels.

## 1. DA-REG Operational Relationship Census (`326` Docs, `200,783` P6 Candidates)

| Rule | Origin(s) | Authority Class | Directed Edges (`DA-REG`) | Notes |
| :--- | :--- | :--- | ---: | :--- |
| `AQ0_EXACT_SURFACE` | `ExactSurfaceMatch` | `OP_DETERMINISTIC_EXACT_SURFACE` | 130,528 | Byte-identical non-stopword spans (allows all-caps acronyms such as `WHO`) |
| `AQ1_CASE_NORMALIZED` | `CaseFoldedSurfaceMatch` | `OP_DETERMINISTIC_NORMALIZED_SURFACE` | 6,162 | Case-folded matches where raw bytes differ |
| `AQ2_EXPLICIT_ALIAS` | `ParentheticalAliasPattern`, `AcronymInitialismPattern`, `SurnameSuffixPattern` | `OP_DETERMINISTIC_PATTERN_ALIAS` | 55,996 | Deterministic parenthetical definitions, acronyms, and surname-to-full-name bindings |
| `AQ3_INTRO_DEFINITION` | `AppositiveCopularPattern` | `OP_DETERMINISTIC_SYNTACTIC_CUE` | 20,334 | Same-sentence appositive and copular intro patterns |
| `AQ4_STRUCTURAL_CONTAINMENT` | `SpanContainmentGeometry` | `OP_DETERMINISTIC_SPAN_GEOMETRY` | 271,893 | Strict byte-span containment; recorded for geometry awareness and excluded from witness corroboration |
| `AQ5_SUPER_ENTITY_RELATION` | `SuperEntityHeadCompatibility` | `OP_DETERMINISTIC_SPAN_GEOMETRY` | 38,720 | Non-overlapping multi-token capitalized phrases sharing head/subphrase structure |
| `AQ6_REPEATED_CONTEXTUAL_COMPAT` | `ContextualWindowOverlap` | `OP_DETERMINISTIC_CONTEXT_HEURISTIC` | 18,628 | Non-overlapping spans sharing head token and `+/-2` token context |
| `AQ7_COMPETING_CONTRADICTORY` | `FrozenPredictionConflictDetector` | `OP_CONFLICT_SIGNAL` | 7,072 | Linked non-overlapping mentions with conflicting frozen Pass-1 `EntityTyped`/`EntityOutOfOntology` predictions |
| **Summary Totals** | — | — | **277,440 non-overlapping / 138,720 causal** | **100% deterministic, zero gold/LLM edges** |

## 2. Perturbation Invariance & Authority Verification

- Mutating all evaluator-only gold spans, mapped entity types, coreference cluster IDs, supervision masks, and source IDs leaves the acquired relationship graphs, register states, and operational predictions **bit-for-bit identical**:
  - `DA-REG` SHA-256 before/after: `24015985d8ed9fa76697f8e9324293f55e517af4a2702d24c716c9a51146479f`
  - `DA-SELECT` (`160` clean docs) SHA-256 before/after: `9f926bed0d1eb40bc3791765c9df35b22d8b23f625db5aaa8d448dd67694b82e`
- All `1,285` Re² `M1_LLM_ASSISTED` edges remain stripped and isolated from operational execution.
