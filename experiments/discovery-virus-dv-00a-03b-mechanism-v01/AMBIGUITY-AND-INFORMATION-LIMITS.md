# Ambiguity & Information Limits Report (`GM08 · GM09 · GM10 Twins · GA-H10`)

**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)  
**Cross-Lab Link:** FIREFLY `SBP-06` (`research:artifact:sbp-06:20261202T0514Z:scientist-handoff-md`) & Kestrel `R13 Phase 0` (`art_2e742dcba004698b`)

## 1. Entity Admission Under Type Uncertainty (`GA-H02 = SUPPORTED_WITHIN_SCOPE`)

- On `GM08_entity_known_type_unknown`, `M4_BALANCED_BC3` admits **`72/72` (`100%`)** valid mentions independently of type entropy/margin.
- Across `GA_MECHANISM_FRESH`, `M4_BALANCED_BC3` issues **`15/72` (`20.8%`)** `ENTITY_TYPE_UNKNOWN` deferrals without vetoing entity admission (`explicit_ne_false_admissions = 0`, `exact_span_F1 = 0.8813`).

## 2. Out-of-Ontology (`GM09`) & Ambiguous Public Twins (`GM10`) (`GA-H10 = PARTIALLY_SUPPORTED`)

| Phenomenon (`72` Gold Each) | Admitted (`q >= tau`) | Flagged Abstention / OOO | Finding & Failure Mode |
|---|---:|---:|---|
| `GM09_out_of_ontology` | `72 / 72` | `8 / 72` `ENTITY_OUT_OF_ONTOLOGY` | Closed-set head still emits confident known-type guess for remaining `64` spans when observable support features partially overlap. |
| `GM10_ambiguous_public_twins` | `72 / 72` | **`0 / 72`** (`ambiguous_twins_type_abstained = 0`) | **Honest Negative Result:** At `tau_type = 0.45`, uninformative public-twin contexts trigger strong prior type confidence rather than deferring to `ENTITY_TYPE_UNKNOWN`. |
| `GM10_DISAMBIGUATED_RECOVERY` (`24` docs) | **`24 / 24` (`1.0000`)** | `0 / 0` (expected resolved) | Once informative disambiguating evidence is supplied: `P = 1.0000`, `R = 1.0000`, `exact_F1 = 1.0000`, `joint_F1 = 0.8750` (`21/24` joint TP), `AP = 1.0000`, `Brier = 0.0098`. |

**Conclusion:** While decoupling `q(x)` from type entropy (`GA-H02`) works cleanly and disambiguated twins recover **`24/24`** exact recognition, current OOD/type-abstention thresholds (`GA-H10 = PARTIALLY_SUPPORTED`) fail to defer uninformative `GM10` twins (`0/72`) and must be recalibrated using tighter entropy/support guards before natural-language Atlas deployment.
