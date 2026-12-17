Campaign: ff-ub-greenfield-ii-chimera-v01  
Run: ff-ub-greenfield-ii-chimera-v01-identity-resolution-v05-resolver-v03  
Attempt: identity-resolution-v05-a002  
Status: completed  
Authority: proposed  
Retention: metadata-only  
Review kind: AI-only engineering checks and independent code-path audit  
Reviewers: none  
Produced by: Fabbi, Frozen Fabrique principal engineer agent

Summary: Resolver v03 now requires exact source/revision/span evidence for both graph-claim endpoints. Same-sentence graph-only claims defer unless exact public text supports the same predicate-target pair. Exact-endpoint cross-sentence bridges remain possible with an agreeing candidate-conditioned raw G-reasoner rank. Eight targeted checks, the retained 15-case synthetic suite, and a seven-check independent replay audit passed. Read-only replay of the preserved v02 model result changed an ambiguous same-sentence `located_in` selection to defer and retained both candidates. First Light's pure adapter self-test passed after adding a no-install Windows-native resource fallback for missing psutil. No new model inference, truth access, CUDA, fitting, or qualification occurred. Latest host available memory remained below the 8 GiB model floor. Qualification: HOLD.

Related run: `identity-resolution-v04` (synthetic cue guard); preserved comparator: `runs/identity-resolution-v02/result.json`, SHA-256 `498075f12e6df302e1066f5078d7c47ce0e2b041c4ed48b7298133b18aef847f`.

Client-computed artifact identities:

| Artifact path | Bytes | SHA-256 |
|---|---:|---|
| `runs/identity-resolution-v05/RESULT-SUMMARY.md` | 4268 | `caa54d4a0ca46d62025335828255c51d7e4f0417b8b8021013406fbfc669ce06` |
| `runs/identity-resolution-v05/IDENTITY-RESOLUTION-EXECUTION-CONTRACT.md` | 2961 | `753bbf71f0d53566053f8939351fd37de081469c345a1eacdc05cbac48fb762d` |
| `runs/identity-resolution-v05/TEST-RESULTS.json` | 3772 | `021d0a9205d987bc46e6e3f7d23afd997da9e870706c2f6d137a9545de046aab` |
| `runs/identity-resolution-v05/IDENTITY-AUDIT.json` | 1528 | `7ba1b5fa8db710aa522776b492f993e8568ebb22f7e9755646f68c9950b1a5a4` |
| `runs/identity-resolution-v05/FIRST-LIGHT-ADAPTER-SELFTEST.json` | 1213 | `ed54b36f7edf4157e29bf44ecf27e783efaeb35576a323843ae7ae85bc592f3e` |
| `runs/identity-resolution-v05/ATTEMPT-01-ENTRYPOINT-FAILURE.json` | 549 | `d568666d17c172ab4be85db2c328458835871c70363b0f3e4177905ca2738266` |
| `runs/identity-resolution-v05/RESOURCE-LEDGER.jsonl` | 1610 | `6df16616b7c30039dd8a59451ea3fdb6418ae0a8b6c0e1fb0a279bcfcc4b8a63` |
| `python/chimera_neural/identity_resolver.py` | 24128 | `2f95bf496ae602cd2db62cfb12548b9107a86020d867c9df71038002edecdb31` |
| `python/chimera_neural/resource_metrics.py` | 4611 | `1938a5476599df4c0d04d88c91046f0f908c0bb486f0a7a7066ba48eecb514dd` |
| `python/chimera_neural/first_light.py` | 42551 | `523a4ab0fe7c18bffdf5aa03c0b944360769226ed6af55142681def14245bec5` |
| `scripts/run_identity_resolution_regressions_v03.py` | 18524 | `619cc076ba1a97b946d45f76b4f7c5dd28b1eaefd6445690b08511f4d72c854d` |
| `scripts/audit_identity_resolution_v03.py` | 6508 | `b3b1404b62a587b070e18711b649efaf80d5d1562929d290fd45de4acff378c8` |
| `scripts/run_first_light_adapter_selftest_v01.py` | 1894 | `0f64984c059efa9dcd3c385196852c016ad5885421ad0629d6233835098c4a04` |

The local `EXECUTION-IDENTITY.json` also records the worktree path, repository HEAD, targeted dirty-tree state, source identities, replay input, and runtime/resource boundaries. Registration through ORRÆNIX Workbench R02 is proposed evidence only; it is not verification of the experiment, qualification, or promotion.

