# JEV-L1 Stage B Chief admission review v02

November 22, 2026 · Chief Kammi  
**Disposition** `STAGE_B_ADMISSION_WITHHELD`  
**Freeze decision** Preserve the v02 component evidence and exact submitted identities. The native execution candidate still has a checkpoint compatibility defect and unclosed admission bindings.

This is the successor to [Chief's v01 review](jev-l1-stage-b-chief-admission-review-v01-20261122.md) and retains the [original packet](jev-l1-stage-b-admission-packet-v01-20261122.md) at SHA-256 `765833174a9c14af38c756789c82f7e5c0520165b99deb1eba900cec4125d2a1`. The v02 submission reused several v01 filenames with new bytes. The v01 packet remains an unchanged historical manifest. Its superseded member hashes must still be used when identifying v01 evidence.

## Verified v02 submission

The matrix now derives its donor and recipient keys and feature hashes separately, compares them before the swap, and seals the join table. Scoring checks the sealed join table against an explicit target digest and ordered candidate identities. The blinded-form verifier now checks actual UTF-8 surface digests and rejects duplicate IDs and JSON keys. These changes address the specific component defects found in the v01 review. [Matrix join](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_instrument_v01.py#L482) · [Target join verifier](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_analyze_and_replay_v01.py#L80) · [Blinded verifier](../experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/verify_adjudication_v01.py#L142)

The saved receipt records **10/10 negative checks passing** and a synthetic replay pass. The cumulative ledger is **748 fixture evaluations**, with **3,348** remaining under the 4,096 fixture cap. The planned **1,310,720** development and **2,621,440** held-out evaluations give **3,932,908** total projected against **3,936,256**. The saved preflight refused at **6,461 MiB** free versus **8,704 MiB** required, before starting the Job Object. The latest desk query also showed headroom below the floor. Recheck it when the admitted launch is ready. No GPU workload was terminated during this review. [Synthetic receipt](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage-b-resource-and-selftest-qualification-v01.json) · [Native preflight receipt](D:/codex-runs/jev-l1-stage-b-preflight-v01/attempt-01/logs-v01/launch-record-v01.json)

| Submitted member | SHA-256 |
| --- | --- |
| Blinded form, unchanged | `12ff9b5a64ba8b53df80c1a3b7e4d35b79a02c5d2f939fac98a8a562c37fd2e7` |
| Adjudication verifier | `763863a0cbaf699f7748449fbcc269ef5a32612a2805de9b909213108efb9132` |
| Instrument | `aece7c932ef79e30b16ff8543654f9c53ff0fdee1a166ebc95fa0e9d0d64af56` |
| Analyzer and replay | `c6fde32025206d3fc98b0bb686c87a61b47b91801d20e3f6f60f561b98f31b98` |
| Native driver | `9276daa4e501dc850fc0d93a2a049615e3cadc8423bfd6d85fb13e7a0fc0eac0` |
| Native launcher | `f872bb8e5b9db5e6894737a88021dc7f24ed8701a9d31443ed9cbba6930d6d58` |
| Qualification script | `1ca7d4e2faca548e3e41f72ce47c5be30318d70629e4c93f19330621ecfca033` |
| Synthetic qualification receipt | `c419c5afc02a3daf9934501c49917b75fe4643efc838228ad8a4844ba44c8319` |
| Native preflight receipt | `cb6e30030d01b9c096c3e400b8ba5a2fb86b868985c441407c22c19030fde925` |

## Conditions for native execution

1. **Read the frozen checkpoint schema.** The driver extracts `head_state_dict` if present and otherwise treats the payload as a state dict. The frozen R3 branch checkpoint writer stores model tensors under `head_state`. The real evaluation path will consequently pass payload metadata to a strict state-dict loader. The corrected entry point must select `head_state`, validate the bound branch/seed/step metadata, and reject schema mismatches before forwarding. This finding comes from the source contracts. The actual checkpoint files were left unopened. [Native load](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/run_stage_b_native_v01.py#L122) · [R3 checkpoint writer](../experiments/jev-information-density-v08q-r3-selectivity/source/run_r3_confirmatory_training_v01.py#L227)
2. **Bind the actual authority and input delivery.** The native driver checks that the grant path is a file, while the launcher logs the current hashes of four corrected code files without checking expected digests for those files. It reads caller-supplied development manifests and prebuilt feature arrays without binding their hashes to admitted population and extraction receipts. The staged packet must verify the actual scoped grant and exact corrected source, and admit the ordered feature bytes, their independent extraction repeat, and the separate target join. Use the existing freshness and extraction design. The native launcher needs to enforce the applicable runtime and storage limits and provide a protected post-seal scoring path. Its current scratch check measures bytes after exit. The prediction process receives the scoring path under the same Windows identity, so child-process ordering alone does not enforce a target-access boundary. [Driver admission and inputs](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/run_stage_b_native_v01.py#L171) · [Launcher hash checks](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/Run-StageBNative-v01.ps1#L84) · [Post-exit scratch accounting](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/Run-StageBNative-v01.ps1#L306)
3. **Commit the blind judgments.** The exact 24-item form stays available as a form-only handoff for an eligible independent reviewer. The reviewer must commit the judgments and form identity before custody uses the separate key. An unfavorable judgment preserves `CANDIDATE_IDENTITIES_UNAVAILABLE`. No reviewer receipt or scoped form-only delivery was evidenced in this review. [Blinded form](../experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/blinded-adjudication-form-v01.json)

Preserve the original scientific design and Stage A acceptance. A corrected native binding, committed independent judgments, and immediate resource admission can be reviewed together. This review left all checkpoints, protected populations, and the answer key unopened and performed no fixture runs. JEV remains the first active science lane and QPS the second.
