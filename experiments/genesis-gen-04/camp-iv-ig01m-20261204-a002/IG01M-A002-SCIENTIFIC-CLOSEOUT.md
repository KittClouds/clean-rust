# GENESIS Camp IV · IG-01M a002 scientific closeout

**Disposition:** `INSTRUMENT_QUALIFICATION_FAILED__M_QC_STOP__NO_DEPENDENT_SCIENCE`

**Attempt:** `genesis-camp-iv-ig01m-20261204-a002`  
**Status:** failed at M-QC; proposed development evidence; AI-only review.

## Outcome

The isolated diagnostic source was repaired through the three compile-only repair cycles authorized by the Owner. Four locked offline R0 compile checks were launched inside the enforced 4 GiB Job Object. All four failed. The last check ended with E0308 in the posting control: the exact f32 bit-pattern vector now uses `u64`, while its accumulator map remains keyed by `u32`. The affected log and every earlier failure are retained.

The repair-cycle allowance is exhausted. Under the Owner's explicit stop rule, no further compile repair, synthetic qualification, observation acceptance, or developmental workload ran. The a002 M-QS and M-QA gates remain unstarted.

## Instrument and science status

- R1 `DensePos` import and R2 versioned serialization adapter are present in the isolated copy; their runtime controls did not execute.
- R3's lifetime-preserving occurrence helper was retained; its value, order, multiplicity, error, and callback properties remain unverified in this attempt.
- All 13 required synthetic measurement controls are `not_executed` in the qualification matrix.
- M1–M6, all developmental constructions, all queries, and golden verification are unstarted.
- No scientific hypothesis was rejected and no scientific measurement result is claimed.

## Resources and preservation

The four supervised compile checks used 66.447 seconds cumulatively. Peak Job Object commit was 438,837,248 bytes against 4 GiB. Peak tracked temporary disk use was below 614 MB against 8 GiB; diagnostic output remained below 2 MB against 1 GiB. No release build or runtime control was run.

The a002 capped I:/J: volumes remain attached and preserved. The earlier a001 G:/H: volumes and all a001 artifacts remain untouched. Parent source, frozen kernels, Phoenix, production, and active research lanes were not modified.

## Gate disposition

M-QC: **failed**. M-QS: **not run**. M-QA: **not run**. Dependent scientific workload: **blocked**. The next permitted action is a new explicit Owner amendment for additional compiler repair; absent that, this a002 attempt is closed.
