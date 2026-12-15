# `dv-discourse-v1` Validated Consumer Interface Contract

**Location on Drive D:** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\`  
**Isolation Proof:** `EVALUATOR-ISOLATION-RECEIPT.json` (`LA2-NC15`, `LA2-NC16` exact SHA-256 perturbation invariance).

## 1. Stream Inventory & Access Rules
| Stream File | Docs | Role | Exposed Supervision |
|---|---:|---|---|
| `da_acq_operational.jsonl` / `da_acq_supervised.jsonl` | `491` | Fresh acquisition (`CRAFT` `31` + `Re-DocRED` `460`) | Operational text/geometry only vs authorized `M_entity/M_type/M_identity/M_boundary/M_discourse` |
| `da_cal_operational.jsonl` / `da_cal_supervised.jsonl` | `164` | Fresh calibration (`CRAFT` `10` + `Re-DocRED` `154`) | Operational vs authorized calibration masks |
| `da_select_operational.jsonl` + `evaluator_only/da_select_evaluator.jsonl` | `164` | Model selection (`CRAFT` `10` + `Re-DocRED` `154`) | Operational stream strips ALL gold fields (`0` label keys); evaluator stream restricted to scoring harness |
| `da_fresh_operational.jsonl` + `evaluator_only/da_fresh_evaluator.jsonl` | `150` | Evaluator-only fresh discourse (`CRAFT` `16` + `Re-DocRED` `134`) | **STRICT EVALUATOR-ONLY:** `da_fresh_operational.jsonl` SHA-256 `4410a9fc606fb40ef23b0260...` verified invariant under annotation perturbation |
| `da_reg_operational.jsonl` + `evaluator_only/da_reg_evaluator.jsonl` | `326` | Exposed historical regression (`GUM` `226` + `LitBank` `100`) | Regression & diagnostic evaluation ONLY; never eligible for fresh admission |

## 2. Fail-Closed Mask Rules for Future `WM-01A` Consumers
1. Never treat unannotated capitalized spans in `Re-DocRED` (`PARTIALLY_ANNOTATED`) or `TIME`/`NUM` (`entity_sup = false`) as non-entity negatives (`LA2-NC12`).
2. Never infer `CONTAINMENT` (`CONTAINS` / `CONTAINED_BY`) as referential `IDENTITY` (`LA2-NC09`).
3. Keep `DA-REG` (`GUM` + `LitBank`) strictly segregated in `EXPOSED_REGRESSION_ONLY` reports separate from untouched `DA-FRESH`.
