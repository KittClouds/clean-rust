# CV Resource-Cap Deviation V01

**Campaign:** MONOLITH-IV-G3C-CONVERGENCE  
**Classification:** Append-only operational deviation  
**Recorded after:** 48 valid CV-04A timing cells and CV-04A analysis V02  
**Disposition:** No further experimental build or measurement in this attempt

## Observed aggregate state

At the stop review, the D: campaign output directory contained **1,465,160,773 bytes**, against the declared **1,073,741,824-byte (1 GiB) diagnostic-output-growth ceiling**. The aggregate overrun is **391,418,949 bytes**. Eight retained `*.p2-headers.ig01m.bin` sidecars are each 180,683,061 bytes; the earlier and final-source evidence copies remain preserved. No artifact has been deleted or relocated to disguise the growth.

The cumulative supervisor ledger recorded 134 child invocations and **2,192.4976 supervised active seconds** of the 5,400-second ceiling. Maximum sampled Windows Job Object commit was **631,881,728 bytes** of 4 GiB. Maximum sampled campaign disk growth was **1,922,462,004 bytes** of 8 GiB. Those three measures were below their stated limits.

## Detection defect and response

The runner's output-stop check measures output-directory growth **since the current child invocation began** (`current output bytes - output_bytes_before`). It does not compare the aggregate output directory against the campaign-start baseline. The ledger confirms the first invocation began with zero output bytes, while the cumulative directory later exceeded 1 GiB. Because the per-invocation growth never crossed 1 GiB, the runner did not stop the campaign. This was a monitoring defect, not evidence that the aggregate ceiling was met.

The overrun was discovered during the post-factorial readiness review. The four-arm principal factorial, cost observatory, allocation qualification and native timing were already complete. No further build, test executable, timing run, or rescue measurement was launched after discovery. The CV-03 source worktree and frozen exploratory protocol were retained as explicitly unbuilt, unmeasured research material; neither is represented as a result.

## Experimental effects

- Preserve all existing source trees, output artifacts, failed LONGPROSE startup logs, recovery addendum, and the 134-row resource ledger.
- Keep CV0-S and CV-03 microbatch execution unmeasured. Do not infer their performance from source inspection or the existing observatory.
- Do not repeat valid factorial cells. A continuation would need a corrected aggregate monitor and a new append-only execution binding before any further experimental process is launched.
- Treat this as a genuine containment deviation and an incomplete conditional-rescue responsibility. It does not invalidate already completed exactness and primary-timing observations, but it limits completion of the entire Convergence commission.

