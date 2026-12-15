# BC1-03 Failure Ledger

Failures and superseded measurements remain append-only; only v04 is the final release qualification candidate.

| Attempt | Disposition | Cause / resolution |
|---|---|---|
| v01 | Incomplete; preserved, not counted | Process census treated Windows `conhost.exe` as an application child after workload/admission. Independent follow-up identified the OS console host inside the gateway Job Object. The run lacked final idle recovery and clean-EOF measurements. No retry was silently substituted. |
| v02 | Incomplete; preserved, not counted | Workload completed, but sampler yielded 28 samples per five-second window, below the frozen minimum 40. Thread census on each 100 ms sample slowed cadence. v03 changed census cadence only and retained periodic process/job sampling. |
| v03 | Three complete measured runs; superseded | Protocol audit found a valid optional MCP `clientInfo.description` and standard `_meta` fields were rejected. Gateway was corrected, requiring a new frozen candidate and three fresh runs. v03 data remain historical and are not attributed to v04. |
| Missing-payload diagnostic | Refused; scoped pass with diagnostic issue | A deliberately damaged fixture with revision metadata but missing payload was refused as `NOT_FOUND`. Message text says the revision does not exist, so it does not distinguish missing payload from missing revision. No bytes were issued; improve error specificity only in a future version. |

## v04 outcome

The frozen v04 candidate passed three fresh runs. Integrity, authorization, protocol, recovery, and the enforced 256 MiB Job Object ceiling had no margin-of-error waiver. All memory targets passed with substantial headroom. No latency target was registered, so speed variation is descriptive and never converted into a failure. No v04 speed or size failure was ignored as noise because none was near a threshold.

## Preserved boundaries

- No power-loss guarantee; process-interruption behavior only.
- MCP check covers local stdio and the pinned lifecycle/tools surface only.
- No hostile local OS principal or multi-user isolation qualification.
- No live Kammi credentials, production data, external endpoint, retrieval engine, model runtime or Camp II component.
- Instrumented allocator probe is separate and does not represent release OS commit.
- The first diagnostic setup that removed an immutability trigger was rejected at startup as expected; final missing-payload refusal used a corrected damaged fixture and is separately receipted.


| Post-run closeout check | Artifact-retention deviation | The verification test command built with `test-fault-injection`, replacing release outputs at the shared target path. A no-test-feature release rebuild restored normal executables, but their hashes do not match the v04 measured hashes. The v04 freeze and three run package retain the measured hashes; the exact measured executable files are no longer available for byte-identical replay. All 24 pinned source hashes and the parent manifest verify. Current rebuilt files are explicitly unmeasured and are not used to reinterpret v04 results. |
