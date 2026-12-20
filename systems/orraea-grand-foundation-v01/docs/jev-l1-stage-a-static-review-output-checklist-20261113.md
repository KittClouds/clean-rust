# JEV-L1 Stage A: static review and output-only checklist

**2026-11-13 · Desk review only.** No fixture execution, checkpoint, model, real-data access, or host-setting change was performed. The 38-vector manifest is a plan; no Stage A PASS is claimed. This checklist is for checking outputs and executor receipts after a separately authorized run; it does not open inputs or grant execution.

## Bound candidate

- Manifest: `experiments/jev-l1-stage-a-source-v02/manifest.json`, SHA-256 `c92abc970c327a6b9795052f3372fc6f0d99ab4e7462199cfe28e8bdf05636c6`.
- Runner: `experiments/jev-l1-stage-a-source-v02/run_fixtures.py`, SHA-256 `60c337973e8b78e192f0206ecaf51cbbbfe241fc2f9243c859963a4149618d8b`.
- Dependencies: preserved v01 `instrument.py` and `reference.py` and the manifest-bound original `probe.py`; Chief checks their identities against the manifest and staged payload. Protocol v01/v02/v03 are the manifest references, not a run grant.
- Split: first 64 hash-sorted histories are development and the remaining 128 held out; **all 192 are excluded** from Stage A.

## Static findings

1. The scorer matrix has two views × (two intact + ten reciprocal-mask + two midpoint scores) = 28 head vectors. Four independent functional-reference, four original-class and two permutation scores bring the planned total to **38**. `Budget.call` charges each listed scoring invocation before the call; code review is not proof of runtime count.
2. The original head class is extracted from hash-checked source via AST, rather than importing the full module. Synthetic heads use CPU tensors. Both are implementation choices; `CUDA_VISIBLE_DEVICES` and CPU tensor assertions do not enforce isolation or the resource limits.
3. **Candidate-join coverage gap:** the reciprocal batched four-candidate swap passes `keys[view][0]` as both donor and recipient for the whole tensor (`run_fixtures.py:139-143`). The loop at lines 128–129 only checks each key against itself; the negative at lines 170–171 calls the join validator directly. This does not demonstrate that an incorrectly ordered donor among candidates 1–3 is rejected by the batched replacement path. Treat per-candidate donor identity integrity as **not established**, even if all current grouped checks pass.
4. **Output-observability gap:** a successful output records grouped `PASS` strings, total/bucket counts and seed, but no per-fixture outcomes, raw-logit maximum residuals, contrast residual, masks, or candidate-level join evidence (`run_fixtures.py:184-205`). Therefore output alone can establish only that the program asserted the grouped checks; it cannot independently recompute the numerical tolerances or prove coverage of each manifest fixture. An output-only reviewer must mark those detailed assertions unverified unless an independently authorized richer fixture/replay artifact supplies them.
5. The declared maximum of 4,096 vectors is guarded only where scoring is routed through `Budget.call`; a source review of the current calls supports the planned count, but OS resource enforcement and a test of the counter boundary are not evidenced by a resulting grouped PASS. Random controls are a single frozen draw per basis, not a sample of random subspaces.

These are source-level observations, not observed runtime failures. Preserve the v02 staged bytes; a correction, if authorized, belongs in a new source identity with new hashes. Chief should decide whether the join and output-evidence gaps must be closed before Stage A or whether a narrower synthetic smoke is acceptable; neither outcome establishes L1 scientific localization.

## Documented executor evidence

Chief's [freeze review](jev-l1-chief-freeze-review-20261112.md) records the staged CPU-only wheels, offline Python payload, signed native runtime supplement, and no Stage A execution. It says the existing Library CPU fixture receipt does not establish this run's network, GPU, aggregate CPU, memory, or scratch controls. A Hyper-V guest provisioning script is prepared but was not executed in that record; guest OS identities, worker, scratch quota, CPU-time enforcement and loaded native closure remain to be qualified.

The [Library end-state acceptance](../program-infrastructure/kammi-ledger/acceptance/endstate/qualified-20260927T174510740676Z/ENDSTATE-ACCEPTANCE-v1.md) explicitly limits its qualified boundary to trusted local workers and logical GPU leases; it does not attest a hostile-code sandbox or these JEV resource controls. The review located **no executor receipt proving all Stage A controls together**. This does not prove no suitable executor exists elsewhere. Chief owns executor discovery, exact runtime binding, authorization and resource enforcement.

## Output-only verification checklist

The following checks use only the granted output inventory, staged-input identity receipts, and executor/custody records. They do not open any panel, checkpoint, feature or raw model input.

1. Confirm Chief's exact scoped authorization precedes launch and binds this manifest, source/runtime closure, synthetic inputs, create-only destinations and executor. Confirm a qualified CPU-only environment, no GPU/network/protected-input access, process-tree CPU limit ≤7,200 seconds, memory ≤4 GiB, scratch/output ≤1 GiB, and external exit/resource records. Missing enforcement evidence is `EXECUTOR_NOT_QUALIFIED`, not a fixture failure or pass.
2. Check the external attempt/exit record and complete stdout/stderr. A startup/import failure can occur before `fixture-results.json` exists; missing output, process kill, timeout, resource breach or unrecorded exit is `NO_VALID_FIXTURE_RESULT`. Do not infer success from a quiet log or directory existence.
3. Read the create-only `fixture-results.json`; require schema `jev-l1-stage-a-fixtures-v02`, seed `20261112`, status `PASS`, exit code 0, no error, and exactly these seven grouped fields all equal to `PASS`: `pca_and_reconstruction`, `alignment_and_drift`, `matrix_and_reference`, `permutation_and_negative_joins`, `affine_and_contrast`, `mask_and_nonfinite_negatives`, `intervals_and_gate`.
4. Require `head_vectors = 38` and `vectors_by_fixture` exactly `matrix: 28`, `independent-parity: 4`, `original-head-parity: 4`, `candidate-permutation: 2`; sum 38 ≤4,096. A partial count or a missing bucket is not a completed matrix.
5. Compare output and executor records with the create-only inventory: new attempt directory and one `fixture-results.json`; separately created stdout, stderr and resource/exit record. Preserve failed attempts. Validate reported identities and source bindings through Chief; do not ask the lab to operate or repair custody machinery.
6. Record the limits of the output: grouped assertions do **not** expose the actual maximum 1e-5 logit or 4e-5 contrast residual, individual mask/control results, or four-candidate join provenance. Even if the output says PASS, mark **candidate-level join integrity** and **independent numeric residual verification** as `NOT_ESTABLISHED` under this v02 output schema. Do not upgrade Stage A, a protocol freeze, or Stage B on that basis without the relevant independent evidence and the applicable decision.

Any unexpected source/runtime identity, output outside the bound scope, missing negative test evidence, or mismatch in accounting stops acceptance. Report the precise failure and affected artifact rather than modifying a sealed attempt or re-running with changed conditions.
