# SUBSTRATE-00 · Failure and supersession ledger

This ledger preserves setup and harness failures without treating them as candidate-engine results. Partial run directories remain intact.

| Run | Disposition | Failure / note | Interpretation |
|---|---|---|---|
| `substrate00-1796375626` | Failed harness attempt | GraphQLite `get_node` returns a nested node/properties object; the first adapter assumed `payload` was at the top level. | Adapter result-shape assumption was wrong. No GraphQLite storage failure established. Partial files retained. |
| `substrate00-1796375686` | Failed harness retry | Same GraphQLite adapter parsing mismatch while diagnosing the returned shape. | Same harness issue; no engine conclusion. Partial files retained. |
| `substrate00-1796375726` | Failed harness attempt | The first MenteDB adapter path applied the CAS/rollback expectation as if the native API supported an atomic transaction across node, edge and current-head state. It does not expose that operation. | Harness contract was corrected to record these capabilities as unsupported, rather than to label the engine run as a data corruption failure. Partial files retained. |
| `substrate00-1796375776` | Preliminary successful run | Earlier instrument and adapter version. | Superseded by later runs after traversal direction and verification coverage were corrected. Preserve, do not use as final numbers. |
| `substrate00-1796375937` | Preliminary successful run | Earlier version before final postconditions and search-mode separation. | Superseded by `substrate00-1796376105`; preserve, do not use as final numbers. |
| `substrate00-1796376105` | Final bounded probe | All four lanes completed and emitted a hashed JSON report. | Final report for this synthetic probe. Not product qualification. |

The three failed-attempt diagnoses above were recorded from the execution session; the initial partial-run directories did not emit standalone failure reports at the time. This ledger is the later append-only explanation. No partial directory was overwritten to make a run appear successful.

## Research registration attempts

| Attempt | Disposition | Evidence |
|---|---|---|
| `persistence-economics-20261204-final` | Client validation rejected unsupported artifact class `report`; no record created. | `REGISTRATION-FAILURE-RECEIPT.md`; separate failed run record `research:run:substrate-00:registration-contract-failed-20261204-v01:a001`. |
| `persistence-economics-20261204-final-v02` | Create-only request-ID conflict after resubmitting changed normalized input at the same manifest path; read-back found no run record. | `REGISTRATION-CONFLICT-RECEIPT.md`; separate failed run record `research:run:substrate-00:registration-request-conflict-20261204-v02:a001`. |

The corrected final result is submitted under a new manifest path and identity. Registration is metadata-only; it does not certify the benchmark or alter its result.
