# ORRÆNIX Workbench R02 · Proposed Run Metadata

campaign: `ff-ub-greenfield-ii-chimera-v01`  
run: `chimera-identity-resolution-v03`  
attempt: `identity-resolution-v03`  
status: `completed`  
authority: `proposed`  
retention: `metadata-only`  
review_kind: `single-agent engineering and post-run semantic review; no independent human review`  
produced_by: `Fabbi / Codex engineering agent`

## Summary

CPU-only context-swap development run with two Acme candidates and Paris/London location nodes. The public-text matcher selected from a broad `in` cue, but JointIE emitted no `located_in` claim and raw GFM ranked London above Paris. The fusion organ safely returned `DEFERRED / TEXT_ONLY_SUPPORT`, retained both hypotheses, and kept the union-start computation. The declared positive-selection sidecar audit failed 10/16; review found its expected Acme-to-Paris mapping unsupported by the sentence's ambiguous attachment. Preserve both the audit failure and the result. This run is a useful safe-defer/false-positive-control observation, not an accuracy estimate. Qualification remains HOLD.

## Client-computed artifact identities

| Artifact path | Bytes | SHA-256 |
|---|---:|---|
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/RESULT-SUMMARY.md` | 2398 | `a7a485d87858b65776c7672bbe2bec04d7d093b8eed819349346be0b705e1603` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/ATTEMPT-01-START.json` | 9684 | `016cc231218baad6e93e10f2653f3d9bf45f20b715c647002ece60d55ce48476` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/ATTEMPT-01-RESULT.json` | 9091 | `420cd22e8be582211d075bd769e5f3d41174d775ffe78ae61ea65703cfcc1c48` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/EXECUTION-IDENTITY.json` | 6789 | `f2d0601fa4b34a2926c2c4b0cd3d8e0095de727ed15925adc67376d1b6192c61` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/result.json` | 36389 | `550b8673efa1c9ffe60b24fe35e8c0c1ceb6360e198dadf3c25916de8b9463f2` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/result.jointie-stage.json` | 7701 | `b6bf848d002282e017f705e79a0c0974cee52a39f5b7e04016026a8ef9089b88` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/IDENTITY-AUDIT.json` | 4875 | `be3ddda84921d2ca8df0f10411870a00e1fb29ae2b9d3a80c45980ac6b65265a` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/TEST-RESULTS.json` | 1448 | `aa5d078466e99888d6e8a4786623b32d6db3630c31ee5385257d5253ce5ae706` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/RESOURCE-LEDGER.jsonl` | 1450 | `fd3a87634e7dca30e25a560990ac54975513cf2f90095536ebd1c0b3537408e2` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v03/DEVELOPMENT-TRUTH-SIDECAR.json` | 766 | `2f45cbad4515ac0746b5f33e556ae5add9883a7b929be5a91040c954e66e50f5` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/examples/first-light-identity-context-swap-v11.json` | 798 | `cc59847e1fd97fbc0f19465685915d195553ff32662a43814099779c19faf875` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/python/chimera_neural/identity_resolver.py` | 19652 | `06dda2efbe6a7ec614fb54e63284a0eedea1d7bfee024c11302d501d9c1a7788` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/scripts/audit_identity_resolution_v02.py` | 10112 | `2f013445809f1fee97bedb25bcb0a4cbac228117e19ba8ba4ad46195d7d28733` |

Runtime versions, including `gliner2`, were captured in preflight. Exact model/source identities are bound by `EXECUTION-IDENTITY.json`.
