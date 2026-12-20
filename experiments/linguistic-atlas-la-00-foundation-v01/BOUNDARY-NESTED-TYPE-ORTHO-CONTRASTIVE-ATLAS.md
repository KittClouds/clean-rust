# Boundary, Nested, Type, Orthographic & Contrastive Atlases (Summary Compendium)

Consolidated empirical breakdown across `513,564` canonical observations (`4,583,181` tokens) in `Atlas-A` and `9,500` structured teaching records + `3,500` grounded `NON_ENTITY` intervals in `Atlas-B`.

## 1. Boundary & Nested Entity Atlas (`BOUNDARY-ANNOTATION-ATLAS`, `NESTED-ENTITY-ATLAS`)

- **Span Lengths:** `1` token (`216,877` / `42.23%`), `2` tokens (`167,868` / `32.69%`), `3` tokens (`67,487` / `13.14%`), `4–6` tokens (`49,220` / `9.58%`), `>6` tokens (`12,112` / `2.36%`; `4,959` `ENTITY_TYPED`).
- **Nested Structure:** `27,044` inner mentions contained inside `19,007` outer mentions (`24,901` GUM + `2,143` LitBank; `0` in flat-only Few-NERD, WNUT17, CrossNER, MultiCoNER). `0` discontinuous spans.
- **Boundary Contract Conflicts:** GUM & LitBank include leading determiners (`the streets`, `the Lord Chancellor`) and possessive nesting (`[the cook]` inside `[the cook 's sister]`), whereas Few-NERD, WNUT17, CrossNER, and MultiCoNER exclude leading determiners unless lexically fixed inside titles.

## 2. Type Distribution Atlas (`TYPE-DISTRIBUTION-ATLAS`)

- **DV Dispositions (`513,564`):** `ENTITY_TYPED = 386,271` (`75.21%`), `ENTITY_OUT_OF_ONTOLOGY = 68,406` (`13.32%`), `UNANNOTATED = 57,446` (`11.19%`), `ENTITY_TYPE_UNKNOWN = 1,441` (`0.28%`).
- **DV Classes (`386,271` `ENTITY_TYPED`):** `Place = 141,131` (`36.54%`), `Person = 109,816` (`28.43%`), `Organization = 86,994` (`22.52%`), `NamedArtifact = 48,330` (`12.51%`).
- **Native Taxonomy Breadth:** `154` distinct native labels (`66` Few-NERD, `39` CrossNER, `33` MultiCoNER, `10` GUM, `6` WNUT17, `6` LitBank).

## 3. Orthographic Variation Atlas (`ORTHOGRAPHIC-VARIATION-ATLAS`)

- **All Observations (`513,564`):** `capitalized = 338,087` (`65.83%`), `all_lowercase = 88,943` (`17.32%`), `mixed_case = 56,285` (`10.96%`), `all_uppercase = 27,666` (`5.39%`), `numeric_punct = 2,583` (`0.50%`).
- **`ENTITY_TYPED` Lowercase (`27,268`):** Driven primarily by `MultiCoNER V2 EN` (`24,178`), `Few-NERD` (`1,568`), `GUM` (`894`), `WNUT17` (`407`), `CrossNER` (`221`), `LitBank` (`0`).
- **Vocabulary Tail (`264,553` distinct surfaces):** `201,276` singletons (`76.08%`), `59,445` rare (`2–9` occurrences, `22.47%`), `3,832` common (`>= 10` occurrences, `1.45%`).

## 4. Contrastive Observation Atlas (`CONTRASTIVE-OBSERVATION-ATLAS`)

`Atlas-B` contains `9,500` Knowledgator-inspired structured teaching records plus `3,500` grounded `NON_ENTITY` intervals (zero LLM labels):
- `valid_nested_pair`: `4,000` (natural containment pairs from GUM & LitBank)
- `exact_vs_partial_boundary`: `3,000` (contract-justified non-nested prefix truncations)
- `conflicting_type_contrast`: `1,500` (same lowercase surface carrying >=2 distinct DV types across contexts)
- `entity_vs_common_nominal_same_surface`: `1,000` (same surface as named `ENTITY_TYPED` vs preserved `common_nominal`)
- `gum_grounded_non_entity`: `3,500` (spans completely disjoint from every GUM referring expression)
- `lowercase_entity_surface_transform_v1`: kept explicitly `PROPOSED_UNVALIDATED`.
