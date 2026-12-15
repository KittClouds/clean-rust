# Phase A disposition

Status: **PARTIAL**

## Completed

- Live listener and binary identity captured without restarting, reconfiguring or writing to the running service.
- Scheduled task, launch script, launch switches, health state and generation identity recorded.
- Live resource point-in-time observation captured (`reports/RESOURCE-CENSUS-V01.md`, corrected after review).
- Five retained generations inspected by manifest metadata.
- Idle unload refusal traced to the implementation and classified as a conservative serving-engine guard (`reports/UNLOAD-REFUSAL-FINDING-V01.md`).
- Parity checker revised (V02): `generation_id` recorded but not compared; strict `score_bits`; 11 of 11 self-test cases pass (`receipts/PARITY-CHECKER-SELFTEST-V02.json`). V01 and its self-test are retained.

## Findings that qualify the work so far

- **Self-trigger.** This folder is inside the live gateway's watched `experiments` root. Every Phase A write was indexed and caused live publications; one publication pruned a generation used as evidence. Phase A was not fully read-only toward the live system. See `reports/WATCHED-ROOT-SELF-TRIGGER-FINDING-V01.md`.
- **Report corrected.** The resource report's working set, span and WILD-02 figures did not match its receipt. Corrected; the conclusion is unchanged.
- **Withdrawn claim.** An earlier version of this file listed "initial source-level responsibility findings and measured backlog identified" as completed. No census or backlog file exists, so the claim is withdrawn. The source reading done for the unload finding is the only responsibility evidence so far.

## Still required before Phase A completion

- Move bulky or frequent writes outside all watched roots, and configure the copy not to watch `experiments`.
- Complete route and tool census with consumer mapping and explicit UNKNOWN classifications (D-A2).
- Recover exact source provenance for the deployed binary. The file name and local source revision do not prove the build relationship.
- Prepare the isolated installation copy and establish its separate endpoint/data/store/model configuration.
- Map the gateway's actual response format to the parity checker's receipt schema.
- Replace or supplement the synthetic query strings with queries drawn from the indexed corpus, so parity is not tested on empty results.
- Run the copied incumbent at least three times and measure cold, idle, warm and publication states.
- Determine incremental-publication versus full-rebuild parity on the copied installation.
- Write the Phase B backlog (D-A6).
- Complete Library registration and exact readback.

The live service has not been restarted or reconfigured. The work is not eligible for a Phase B decision until the outstanding parity and baseline gates are met.

## Relocation follow-up

The Phase A directory now resides at the repository root outside the live gateway watch roots. The resulting removal batch has settled, and a read-only query found zero Phase A paths in the live library artifact table. Its one final generation publication and pruning event are preserved in the watched-root finding. The isolated installation copy and three-run baseline remain outstanding.
