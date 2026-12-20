# GF-05R negative-data ledger v01

Failures remain visible with separate correction lineage; none is reported as a scientific counterexample unless the control itself supports that claim.

| Attempt/control | Observation | Disposition |
|---|---|---|
| a001 population binding | Source JSON contained 62 actions per main role, while the first manifest declared 64. | Metadata defect. Preserve a001 and its receipt. V02 records verified counts with identical frozen input hashes; a002 is the corrected binding. |
| Initial copied-workspace test | Three inherited tests could not open missing `data/gf05-frozen` fixtures. | Incomplete isolated copy, not GF-05 failure. Exact 25 fixtures copied; hashes matched. |
| Second copied-workspace test | Two tests could not find root V03 manifests. | Incomplete isolated copy, not GF-05 failure. Four exact manifests copied; hashes matched. |
| New frontier unit test | Inverted total-key predicate admitted worse keys and produced exact ranking mismatches. | Implementation defect. Corrected; focused tests and the final full suite pass. Preserve this correction lineage. |
| Resource launch attempt 1 | Start-Process could not find runner because the script used an underscore binary name. | Runner never started; no scientific observation. Script corrected. |
| Resource launch attempt 2 | Workspace path with spaces was split, and runner exited before reading fixtures. | Preserve the failed process/resource receipt. Explicitly quote the argument and rerun; final a002 receipt is separate. |
| FixedCapacityRescan | STRESS repeatedly full-rescans at smaller capacities; e.g. M=10 had 20 overflow rebases and 22 refills. | Negative economic result for this schedule, not a correctness failure. Exact outputs matched. |
| RisingBoundaryFrontier M=10 | Twenty boundary raises and 22 exact refills on STRESS; lower index bytes but high reacquisition cost. | Economic limitation. Raising is not free under future deletions. |
| RisingBoundaryFrontier M=4096 | 7,168 hash table slots were reserved and output ordering dominated measured path time. | Larger capacity did not improve total cost in this schedule. |
| Reclamation cleanup | Uncommitted payloads were removed; orphan manifests/staging files and committed history remained. | Conservative lifecycle limitation; no full retirement/reclamation claim. |
| Process interruption | Six process-exit hooks recovered to a prior or committed valid head. | Not OS crash, power-loss, filesystem durability or hardware-cache evidence. |
| Disclosure gate | Synthetic lock ordering prevented revoke from passing an in-progress delivery. | No real ORRÆNIX authorization or external TOCTOU resolution claim. |
| Real source census / device I/O / cold cache | Not measured or unavailable in this synthetic work. | Explicitly unresolved; no negative scientific inference. |

See `results/attempts/` for preserved a001, launch failures and their receipts. The input population bytes used by a002 were not modified after freeze.
