# ORRÆNIX Workbench R02 · Proposed Run Metadata

campaign: `ff-ub-greenfield-ii-chimera-v01`  
run: `chimera-identity-resolution-v04-cue-guard`  
attempt: `identity-resolution-v04-cue-guard`  
status: `completed`  
authority: `proposed`  
retention: `metadata-only`  
review_kind: `single-agent synthetic engineering checks; no independent human review`  
produced_by: `Fabbi / Codex engineering agent`

## Summary

CPU-only synthetic regression after tightening predicate-specific text cues. Bare `in` is no longer sufficient for `located_in` or `lives_in`. The 15-case stress suite and four targeted cue/fusion checks pass. The preserved v01 source snapshot matches the earlier resolver hash. The first cue-helper attempt failed on a missing fixture-builder field and is retained; corrected attempt 02 passed. No model, tokenizer, CUDA, truth corpus, fitting, or protected data contact. Qualification HOLD. A model-backed explicit-relation/distractor confirmation remains gated because available host memory is below 8 GiB.

## Client-computed artifact identities

| Artifact path | Bytes | SHA-256 |
|---|---:|---|
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/RESULT-SUMMARY.md` | 1464 | `72e9f3f1121d58e6484044fa7b5d8e6c825d6acd9d0fa7b70be38749ac97a2bc` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/ATTEMPT-02-RESULT.json` | 7673 | `ae5452ebef888bae1c6151584930c55055a924341c2070243c1918847302fcb6` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/EXECUTION-IDENTITY.json` | 5958 | `5c0a8109d6b84bd600bd7001c4f4ce30a7c297a01f81d3e8489410db9a3fcf3a` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/TEST-RESULTS.json` | 1600 | `cb22c26e9e763bd911f87dc26e026aae6032022d11bdb5049ef1d0ccaba15da5` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/RESOURCE-LEDGER.jsonl` | 772 | `eb12b8886483b4de57dee0ec3965eb9f767d6a78dc361c5cabbf4a25ffa73eda` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/STRESS-RESULTS.json` | 13923 | `6ae8515af9f8349baf92a18e109dee6334a14ba051fcb8c994699cc897b3b897` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/CUE-REGRESSION-RESULTS-ATTEMPT-02.json` | 3179 | `f10c20947e8c9481384ce7f3fbb6941142742d63dd113ffb0b387ce2bf4df1dc` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v04/CUE-REGRESSION-ATTEMPT-01-FAILURE.json` | 987 | `4cf072b59f741ce4b9f69cf314e078269410df2c376e86de4b4069c84dc398f0` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/python/chimera_neural/identity_resolver.py` | 19807 | `4e270b5e401ea64d8ecc5a1ed3132c2f1475f8a8c15ed5850ed93d5401676705` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/source-snapshots/identity-resolution-v01/identity_resolver.py` | 19652 | `06dda2efbe6a7ec614fb54e63284a0eedea1d7bfee024c11302d501d9c1a7788` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/scripts/run_identity_cue_regression_v01.py` | 7076 | `f0f14d5bd8032c2e2da789370fa251a8a35ec8e92240d19820566f7e87dad522` |
