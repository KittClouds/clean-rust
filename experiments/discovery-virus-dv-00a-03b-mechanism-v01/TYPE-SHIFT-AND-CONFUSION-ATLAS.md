# Type Shift & Confusion Atlas (`Stage M6/M7 · GA-G3 / GA-G4`)

**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json) (`m4_bc3_best_detail`)

## 1. Overall Conditional Typing Competence (`GA_MECHANISM_FRESH`)

- **Frozen parent (`M0_FROZEN_T11_CAL080`):** Identifiable admitted type accuracy `= 0.5909` (`joint_F1 = 0.2907`).
- **Matched multiclass refit (`M1_JOINT_REFIT_ARGMAX`):** Identifiable type accuracy `= 0.9540`, `joint_F1 = 0.5551` (harmed by low exact span precision `0.6077`).
- **Mechanism target (`M4_BALANCED_BC3`):** Identifiable type accuracy **`0.9412`** (passes `GA-G4 >= 0.60`), **`joint_F1 = 0.6998`** (passes `GA-G3 > 0.5551`). All-admitted accuracy (including `GM08`/`GM09`/`GM10` non-identifiable or ambiguous cases where gold types are intentionally masked or outside ontology) is `0.7941` (`563 / 709`, vs `M0 = 0.7353`, `150 / 204`).

## 2. Per-Family Breakdown for `M4_BALANCED_BC3` (`12` Families, `GM11` Empty)

| Family | Gold | Accessible (`P6`) | Exact TP | Joint TP | Key Mechanism Observation |
|---|---:|---:|---:|---:|---|
| `GM01_case_independent_admission` | `72` | `36` | `27` | `27` | `75%` accessible lowercase admission; `100%` conditional typing |
| `GM02_ordinary_word_names` | `36` | `0` | `0` | `0` | Frozen `P6` sensing gap (`0/36` proposed) |
| `GM03_nested_vs_partial` | `144` | `144` | `144` | `144` | `100%` valid nesting preserved (`BC3`) |
| `GM04_unfamiliar_contextual_markers` | `72` | `72` | `63` | `63` | `87.5%` admission under unseen frames; `100%` typing (`63/63`) |
| `GM05_context_dependent_type_shift` | `72` | `72` | `47` | `47` | Context shifts resolve type cleanly when admitted (`47/47`) |
| `GM06_joint_surface_context_novelty` | `72` | `72` | `72` | `71` | Zero-overlap novel surfaces: `72/72` exact, `71/72` joint typed |
| `GM07_conflicting_evidence` | `72` | `72` | `72` | `72` | `100%` exact & joint reconciliation |
| `GM08_entity_known_type_unknown` | `72` | `72` | `72` | `24` | Admitted `72/72` without type veto |
| `GM09_out_of_ontology` | `72` | `72` | `72` | `47` | All `72` admitted; **`8/72`** flagged `ENTITY_OUT_OF_ONTOLOGY` |
| `GM10_ambiguous_public_twins` | `72` | `72` | `72` | `28` | Admitted `72/72`; **`15/72`** across `GA_FRESH` typed `ENTITY_TYPE_UNKNOWN` (`0` in `GM10` slice itself!) |
| `GM12_mixed_recognition_environments` | `72` | `72` | `68` | `40` | Mixed-regime transfer (`68/72` exact) |

**Residuals:** In `GM04` and `GM05`, unseen syntactic markers caused **`9/72` (`12.5%`)** and **`25/72` (`34.7%`)** admission misses respectively, even though conditional typing reached `100%` on admitted mentions (`63/63`, `47/47`). Meanwhile `GM09_out_of_ontology` flagged only `8/72` via current OOD/coverage support guard (`ooo_admitted_count = 72`), leaving closed-set label force on `47/72`.
