# ORRÆNIX Workbench R02 · Proposed Run Metadata

campaign: `ff-ub-greenfield-ii-chimera-v01`  
run: `chimera-identity-resolution-v02`  
attempt: `identity-resolution-v02`  
status: `completed`  
authority: `proposed`  
retention: `metadata-only`  
review_kind: `single-agent engineering with post-run code-path audit; no independent human review`  
produced_by: `Fabbi / Codex engineering agent`

## Summary

CPU-only Second Light synthetic development run. Deterministic public-text matching plus typed, source-linked graph support and candidate-conditioned raw G-reasoner ranking selected the Acme occurrence linked to Paris; the alternative identity remained recorded. The selected identity was fed back into graph reasoning and passed exact direct-reference parity. Independent post-run audit passed 14 checks. The 15-case synthetic suite passed. Qualification remains HOLD; one synthetic fixture does not establish general accuracy.

## Client-computed artifact identities

| Artifact path | Bytes | SHA-256 |
|---|---:|---|
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/RESULT-SUMMARY.md` | 2208 | `3cd4415588c67dd000e887ddf6a60a14b0347a00c0484a1288202e26e0597905` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/ATTEMPT-01-START.json` | 9609 | `284d178bc29bde86b979d647293bfe3d361c9b4005a3e53e762c179894ff6731` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/ATTEMPT-01-RESULT.json` | 9528 | `3bd6014705342d82130ed411d88fc8094344bf5621494fada1f91dd9a5b24dac` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/EXECUTION-IDENTITY.json` | 6757 | `513b42db4ce69c9dbb752efa14789b556595d4740588338d773232e4e2ab94bc` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/result.json` | 36071 | `498075f12e6df302e1066f5078d7c47ce0e2b041c4ed48b7298133b18aef847f` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/result.jointie-stage.json` | 8926 | `8e58d1b75e02a6296f53a4ac9fc97757ebd17eec0fd06fb794db4bc4cfdc74a3` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/IDENTITY-AUDIT.json` | 4863 | `f02e46c3b52c6d12e2ab0e8714cce1f779d8dba97d5496937bfb2f68f3194cac` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/TEST-RESULTS.json` | 1329 | `3937b566b340124ea8fc5896441d0b64eb421d78860cda469443a960ef2902e2` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v02/RESOURCE-LEDGER.jsonl` | 1886 | `cbed49dbcb6c4c3b4f348f7cc2c5261f6eefb146d4fb81210ea5ac978358a792` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/runs/identity-resolution-v01/STRESS-RESULTS.json` | 13924 | `0a4096d7b3fa71e316882772f4b3bad5ff252beeb077d613298239adef1cb6f3` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/examples/first-light-identity-selection-v10.json` | 758 | `4fdefdf805bbbe56d1909e7ba2282fdd7a1432f138338d53dd0f5181253b04dd` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/python/chimera_neural/identity_resolver.py` | 19652 | `06dda2efbe6a7ec614fb54e63284a0eedea1d7bfee024c11302d501d9c1a7788` |
| `experiments/ff-ub-greenfield-ii-chimera-v01/scripts/audit_identity_resolution_v01.py` | 8393 | `1cc198ea9dcf2ff54bb8336e4b3933fd0d7e48522beefdcc6acf2e8c4092970f` |

Result and source identities are bound in `EXECUTION-IDENTITY.json`. The expected-occurrence sidecar was read only after inference by the post-run audit.
