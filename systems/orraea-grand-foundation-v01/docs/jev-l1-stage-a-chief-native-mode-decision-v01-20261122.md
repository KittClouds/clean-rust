# JEV-L1 Stage A native execution decision

November 22, 2026 · Chief Kammi

**Disposition** `JEV_L1_STAGE_A_NATIVE_MODE_ACCEPTED`  
**Synthetic instrumentation feasibility** `PASS`  
**Scope** Completed JEV-L1 Stage A v04 native fixture attempts on November 22, 2026

I accept attempt 02 as the Stage A synthetic feasibility record, corroborated by the byte-identical fixture output from attempt 01. This decision closes Stage A and retires the Hyper-V execution route for this stage. Preserve the prior VM and attempt records as provenance. Neither a native nor a VM fixture repeat is needed for this closeout.

This is a decision on scope and evidence recorded after execution. The historical execution records retain their original authorization statements. Stage B and held-out execution require separate admission. This decision carries no access to real checkpoints, backbone weights, R3 evaluation material, or L1 development or held-out populations. It records synthetic instrument behavior and leaves the mechanistic question open.

## Evidence

Both outputs match SHA-256 `c7dd7525c4326865ca76ca4fbf6138e8075524d3154fa59a0c497cbfe19b86ad`. The record and saved verifier output agree on **38 four-candidate vectors**, **seven passing check groups**, and **23 validated residual records**. The verifier recomputed the contrast-identity residual at `6.891787052154541e-08`, below the `4e-5` tolerance. Both the attempt 02 runner and verifier exited zero. Chief rehashed the outputs, nine bound source members, and three verifier files and checked the saved result and verifier record without executing the fixture. Attempt 01's postprocessing failure remains on record. [Attempt 01](D:/codex-runs/jev-l1-stage-a-native-v01/attempt-01/fixture-results.json) · [Attempt 02](D:/codex-runs/jev-l1-stage-a-native-v01/attempt-02/fixture-results.json) · [Resource and verification receipt](D:/codex-runs/jev-l1-stage-a-native-v01/logs-attempt-02/resource-and-exit-record.json) · [Saved verifier summary](D:/codex-runs/jev-l1-stage-a-native-v01/logs-attempt-02/verifier-v03-stdout.log)

The accepted result covers 38 distinct planned vectors. The all-in budget counts both physical executions, or **76 evaluations** against the 4,096 fixture ceiling. The unused arithmetic reserve is **4,020**. The global ceiling remains **3,936,256** and this reserve carries no instruction to run more fixtures. [Original mode request](jev-l1-stage-a-execution-mode-amendment-v01-20261122.md) · [Prospective budget rule](jev-l1-prospective-localization-v02-clarification.md)

## Actual execution boundary

| Control | Attempt 02 evidence |
| --- | --- |
| Runtime | An unelevated native Windows process used the staged CPU-only PyTorch runtime with CUDA hidden by configuration. |
| Enforced by the Job Object | 7,200 seconds of job CPU time, 4 GiB job memory, and process-tree termination. The receipt reports two processes and zero active processes at exit. |
| Measured | 4.812 seconds wall time, 4.6875 seconds job CPU time, and 696.09 MiB peak job memory. Create-only output and scratch totaled 23,333 bytes at post-run inspection against the 1 GiB budget. There was no filesystem quota. |
| Source integrity | Before/after hashes matched for the staged source and bound records. The hashes establish byte integrity at those checks. Filesystem-level read-only enforcement was not demonstrated. |
| Network and host isolation | The host outbound firewall was unapplied. The runner reports zero external calls. The execution did not establish network denial or VM-equivalent isolation. |
| Inputs | The accepted receipt records synthetic fixtures only. No checkpoints, LFM weights, R3 examples or targets, or L1 population were accessed. |

## History and population identities for Stage B

The proposed Stage B preparation may proceed through its existing metadata and readiness work. Use the following distinction in any admission binding.

1. **R3 training histories are checkpoint lineages.** The eligible roster consists of the 192 balanced R3 histories from training entries root `8ebb5d9c0bbe2d66aaab14381be4e2a6c753d12bdab8e058f41ff7c9f6a21674`. The 24 bridge histories are outside that roster. Apply the normative v01 seed-hash split. The first 64 supply potential development checkpoint pairs and the remaining 128 are reserved for held-out. Exact seed enumeration and both step-120 branch checkpoint hashes for each selected development history still require binding before checkpoint access.
2. **The original R3 evaluation population is the sealed evaluation panel.** Its seal is `71dc846afa773e06cbe0f8a43b6664f3b51299c10c798e57cf224b64bbcafa05`. It contains 2,000 neighborhoods and 4,000 evaluation rows. Its rows, targets, and panel-derived features are excluded as L1 inputs. The R3 scoring matrix crossed checkpoint histories with this panel, which accounts for the repeated reference to 192 histories. Only authorized metadata may be used to establish exclusion.
3. **L1 development uses a new population.** The existing plan proposes up to 640 fresh development neighborhoods evaluated only with the 64 development history pairs. This decision binds the parent identities for disambiguation and does not attest that the seed table, selected checkpoint pairs, or fresh cohort have been admitted.

[Normative history split](jev-l1-prospective-localization-v01.md) · [R3 training completion metadata](D:/codex-runs/jev-information-density-v08q-r3-selectivity-v03/evaluation-adapter-resumed-training-v02/completion-receipt.json) · [R3 panel-opening receipt](D:/codex-runs/jev-information-density-v08q-r3-selectivity-v03/evaluation-v01/panel-opening-receipt.json) · [Stage B preparation](jev-l1-stage-b-development-preparation-v01-20261122.md)
