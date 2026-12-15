# JEV-L1 Stage B admission review v04

November 22, 2026

**Disposition** `STAGE_B_ADMISSION_WITHHELD`

The v02 submission advances native phase orchestration and consumes the scoped 24/24 blind-comparison receipt without loading the judgments or key. The four submitted v02 hashes and the two v01 launcher and driver hashes match. The 8/8 receipt supports its tested paths, including the exhausted-ledger precheck and an absent-path custody probe. Current RTX 3080 headroom was **6,488 MiB** against **8,704 MiB** required. [Submitted receipt](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage-b-v02-boundary-closure-receipt-v01.json) · [Prior decision](jev-l1-stage-b-chief-admission-review-v03-20261122.md)

| Submitted v02 artifact | Verified SHA-256 |
| --- | --- |
| Launcher | `1c2f2773bc07338aaaf1d2b607d1ceade9a25d7fdee32c84072bd4b181090785` |
| Python driver | `0130e206d15896f8be833e8bfb54dbb2aaf55617859fd278654edf569fe5baa0` |
| Test source | `8b1be9040d422e2b880b06b1fad8a6e4a1bd2952385c5fa043feeff2ee4d087d` |
| Boundary receipt | `b76910275714ef1a8e645b08f4f157c3fad838c098b7ad960004d180f20d3303` |

## Checks required for admission

1. **Bind real authority before prep starts.** For the three prep phases the launcher accepts an `AUTHORIZED` status plus a hash map. It compares supplied entries but requires no exact set, phase binding, or trusted grant provenance. Prep needs verified custody delivery bound to the admitted operation, its inputs, and its destinations. The freshness plan currently calls for the target-free R3 panel manifest. The existing protocol excludes R3 panel exposure in the development path. Supply the five-field exclusion projection through custody or bind the precise projection read separately under that authority before any source read. [Launcher precheck](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/Run-StageBNative-v02.ps1#L124) · [Prospective scope](jev-l1-freeze-readiness-and-development-request-v03.md#L46)
2. **Verify effective target custody.** The probe is optional and returns a benign result for an absent file. The saved tests exercised an absent file and a readable test file. The launcher accepts an arbitrary custody directory and starts its children under the invocation account. Bind the producer, predictor, and scorer to the approved custody delivery paths and effective identities. Use a custodian-confirmed existing benign canary with the applicable permissions to verify predictor denial. Preserve a separate post-seal target release. Scoring must retain the original v02 grant digest in the receipt. The current wrapper passes a temporary v01 grant view to the scorer, which records that temporary file's digest. [Prediction probe](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/run_stage_b_native_v02.py#L69) · [Score adapter](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/run_stage_b_native_v02.py#L224)
3. **Apply and verify limits across the complete flight.** The extractor checks free VRAM before model load but has no 8 GiB allocator cap. The resource record currently describes that cap for both GPU phases. The Job Object uses a per-job user CPU time limit, while the ledger charges user plus kernel time after each process exits. The launcher starts the child before assignment. The caller selects the ledger root, and there is no single-flight lock or durable debit before execution. Scratch measurement covers that root alone, although some phase outputs can be directed elsewhere. Bind one protected flight root, serialize admission and accounting, account for interrupted attempts, assign children before work starts, and cover the approved output roots. The declared network and scratch limitations still require explicit acceptance. [Extraction preflight](../experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/extract_stage_b_dev_features_v02.py#L97) · [Job launch](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/Run-StageBNative-v02.ps1#L297) · [Ledger](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/Run-StageBNative-v02.ps1#L414)

The next qualification can use zero head vectors. Verify the actual custody launch path, phase refusal, existing-canary denial, accounting across restart and overlapping requests, and both GPU phase limit settings. Keep the original v02 receipt as component evidence. Stage B admission and the separate post-seal score grant remain pending.

This review performed hash and source checks and a read-only VRAM query. No models, checkpoints, scoring targets, R3 rows, or held-out inputs were opened. No processes were stopped. The fixture ledger remains **1,068 / 4,096**, with **3,028** reserved.
