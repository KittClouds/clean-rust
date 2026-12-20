# Supervision and Annotation Authority Contract (`DV-WM-01D`)

## 1. Per-Source Supervision Masks
All supervision extraction obeys `LA-02` (`SUPERVISION-MASK-CONTRACT.json`) and `DV-BANKV2-00 V01.2` (`CRAFT-CONCEPT-AUTHORITY-AUDIT.json`), recording `(observation_id, document_component_id, target_responsibility, annotation_authority, target_available, target_value, negative_authority, unknown_mask, source_exposure, fold_identity)` per record:

| Corpus | `M_entity` | `M_type` (`K=4` DV) | `M_identity` | `M_boundary` | `M_discourse` | Mandatory Exclusions & Caveats |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **`Re-DocRED`** (`H2`, `456 ACQ / 154 CAL / 154 SEL`) | Partial (salient) | `true` (except `MISC -> OOO`) | `true` | `true` | Annotated semantic & identity | `PARTIALLY_ANNOTATED`: unannotated spans/relations remain `unknown_mask = true` unless explicit negative contract holds; `TIME`/`NUM` masked; `Re2 M1_LLM_ASSISTED` stripped; `Base-unseen` wrt `DVRVGEN2` |
| **`CRAFT v5.0.2`** (`H1`, `19 ACQ / 9 CAL / 6 SEL`) | Biomedical/nominal concept (`50,695` obs) + `0` `K=4` NE | **`false` (`0` DV `K=4` positive labels)** | `true` (`60,228` coref + concept clusters) | `true` (nesting) | `IDENTITY`, `APPOSITION`, `CONTAINMENT` | Never promote nominal biomedical (`SO`/`CL`) or OOO (`PR`/`CHEBI`/`NCBITaxon`) or coref-only spans to `DV K=4` named-entity positives; `Base-unseen` wrt `DVRVGEN2` |
| **`GUM` + `LitBank`** (`H1`, `326 DA-REG`) | `true` | `true` | `true` | `true` | `IDENTITY`, `APPOSITION`, `COPULAR`, `BRIDGING`, `CONTAINMENT` | `EXPOSED_REGRESSION_ONLY` & `Base-exposed` wrt `DVRVGEN2` (`163 GUM + 70 LitBank` in `DV7` acq); diagnostic regression/sanity checks only, NEVER primary Phase D fitting |

## 2. Responsibility-Specific Label Rules
1. **Admission Reliability ($R_e$):** Evaluated on `Re-DocRED` (`M_entity && !TIME/NUM`); unannotated spans strictly masked out of false-positive penalties unless contradicted by explicit span conflict (`partial_annotation_mask`). Evaluated separately on `CRAFT` ONLY for non-`K=4` OOO/concept admission diagnostics, never conflated with `K=4`.
2. **Conditional Typing Reliability ($R_t$):** Evaluated strictly on `Re-DocRED` eligible entities (`M_type == true && mapped_type.is_some()`). Zero `CRAFT` observations enter `R_t`.
3. **Ontology Support Reliability ($R_u$):** Supported (`PER`/`ORG`/`LOC`/`NamedArtifact`) vs verified OOO (`MISC` in `Re-DocRED`; `PR`/`CHEBI`/`NCBITaxon` OOO diagnostics in `CRAFT` clearly stratified).
4. **Relationship Compatibility ($C(x, w)$ & Null-Option Ranking):** Evaluated across `Re-DocRED` and `CRAFT` where `M_identity == true` and both mentions have verified `cluster_id` (`same_entity`, `distinct_same_type`, `containment`, `contradiction`, `unrelated`; mentions lacking `cluster_id` keep `unknown_mask = true` and are never manufactured into hard negatives).
5. **Downstream Task Utility ($Q(h, a)$ & Interpretation $\Delta z$):** Supervised end-to-end against actual `BC1 + U4` post-recognition document outcomes (`r, l, a, f, u`) using Re-DocRED `K=4` + OOO masks and strict CRAFT zero-`K=4`-FP safety guards.
