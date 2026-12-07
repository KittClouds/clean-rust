# Annotation Authority Policy (`ANNOTATION-AUTHORITY-POLICY`)

1. **Primary Authority (`source_corpus`):** Human-annotated spans from admitted corpora (`Few-NERD`, `GUM V12.2.0`, `WNUT 2017`, `LitBank`, `CrossNER`, `MultiCoNER V2 English`). Retained verbatim with native label, coordinate origin (`ORIGINAL_SOURCE_BYTES` or `RECONSTRUCTED_TOKEN_BYTES`), and original split.
2. **Derived Contrastive Authority (`deterministic_contract_derived`):** Deterministic negatives, partial boundaries, and structural contrasts derived strictly within `COMPLETE_WITHIN_DECLARED_SCOPE` documents, carrying explicit `derivation_rule` and `coverage_justification`.
3. **Prohibited Authority (`model_generated_teacher`):** Zero LLM, pretrained NER, or teacher-model pseudo-labels are admitted into `Atlas-A`, `Atlas-B`, or Discovery Virus acquisition views.
4. **Honest Uncertainty:** Cases where native annotation scope omits common nominals (e.g., `Few-NERD`, `WNUT17`, `CrossNER`, `MultiCoNER`) leave unannotated common noun phrases as `UNANNOTATED`, never `NON_ENTITY`. Out-of-ontology entities (e.g., `Disease`, `Time`, `Abstract`) map to `ENTITY_OUT_OF_ONTOLOGY`, never `NON_ENTITY`.
