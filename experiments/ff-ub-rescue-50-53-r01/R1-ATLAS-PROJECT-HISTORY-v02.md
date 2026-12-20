# Frozen Fabrique · FF-UB Rescue R1 Atlas History (v02 closeout)

**Date:** 2026-12-03  
**Lab:** Frozen Fabrique (triple-F)  
**Principal engineer:** Fabbi  
**Institutional owner:** Chief Kammi  
**Campaign:** `ff-ub-rescue-50-53-r01`

## Current disposition

The retrospective matched-initial-state R/Q/N developmental atlas completed under analysis identity `ff-ub-rescue-50-53-r01-r1-atlas-v03`. Its status is `PASS_RETROSPECTIVE_DEVELOPMENTAL_ATLAS_QUALIFICATION_HOLD`. This is descriptive engineering evidence only. It is not blinded, prospective, independent, or a qualification result. No fitting, model/tokenizer/CUDA contact, deployment, or canonical promotion occurred.

## Where this branch started

FF-UB-48 through FF-UB-53 had demonstrated useful behavior under narrow experiments that intentionally forbade optimization or calibration. Rescue R0 therefore began with recovery, not new model work: recover the native R/Q/N machinery, reconstruct public decision identities, determine error overlap, and measure how much existing capability an arbiter could theoretically recover. The research distinction inherited from the original work remains: a correct semantic representation is not useful unless the downstream decision machinery consumes it.

The R1 clean-pretruth gate was invalidated after one developmental ledger row exposed the `correct` field before the join was frozen. The incident is preserved at `R1-PRETRUTH-ACCESS-INCIDENT-v01.json`; its hash is `1d8626c1229d7df70a126e70299a4ba97ad618059a333ea3cc515cfaf43d9dd0`. The owner accepted this as a preparation failure and explicitly authorized one newly versioned retrospective developmental analysis using only the bound `LOCAL-DECISION-LEDGER.jsonl` correctness field. The original clean-pretruth gate remains invalidated.

The original rescue proposal also carried three cross-lab engineering leads: KESTREL IA05 on identity before relation use (`art_3363ccd6b526cfac`), FPI's false resolution of unresolved inputs (`art_e34c38b11d09de6c`, `art_2bc738ffec596dcd`), and Frozen Fabrique LFM3 GREENFIELD as an iterative frozen-backbone rescue precedent (`art_a2590aa22bb74320`, `art_82e1fa56b904c579`). These were reported leads supplied to the branch, not inputs or newly verified findings of this R1 atlas. The present analysis tests only whether the historical R/Q/N initial decisions have complementary correctness on the authorized matched panel.

## Attempt history

| Identity | Disposition | What happened |
|---|---|---|
| `...r1-atlas-v01` | Preserved pretruth stop | The generic stop stored `KeyError`. Source/contract review identifies the cause: the code requested top-level `incident_family_id`, while the frozen contract stores it under `sensitivity`. No truth content was opened. |
| `...r1-atlas-v02` | Preserved pretruth stop | Diagnostic captured `KeyError:incident_family_id`; the same contract-path defect stopped before truth content was opened. |
| `...r1-atlas-v03` | Completed | Corrected the contract lookup, passed the public-only pretruth gate, then performed the one authorized analysis. Both earlier attempts remain immutable and are bound as predecessors in the v03 contract. |

The v01/v02 STOP receipts and their contracts, source, and freeze receipts remain in this directory. Do not overwrite or rerun those identities.

## Atlas result

The public identity map matched **21,120 initial packets** across five separately reported populations: FRESH 16,800; HISTORY 2,880; and UB42-12, UB42-24, UB42-36 at 480 each. The authorized ledger supplied exactly **63,360** initial policy rows, one each for R/Q/N per packet. Native actions matched the existing public prediction records; recomputed correctness semantics had zero mismatches. Later execution states were excluded. No other oracle file was opened.

The frozen estimand is `note_91818cb49109490b@rev1`. The public identity map SHA-256 is `60cbe0e23ffd744ad34729230c54291eb5dcdcc0d9f0d333d7f70920b4d453a5`; its public-only join verification SHA-256 is `89a9c9911fdf785b650487e6595c1ccba74c7502e23a4b3234db734bf46c835a`.

| Policy | Correct / packets | Accuracy |
|---|---:|---:|
| R | 20,145 / 21,120 | 95.38% |
| Q | 20,730 / 21,120 | 98.15% |
| N | 21,004 / 21,120 | 99.45% |

The eight joint patterns (R,Q,N; `1` = correct) were: `000=0`, `001=62`, `010=0`, `011=913`, `100=0`, `101=328`, `110=116`, `111=19,701`. Thus the retrospective three-policy union covers 21,120/21,120 packets (100%) and has at most **116 packets / 0.55 percentage points** of headroom over N. This is an oracle-union ceiling, not evidence that a public-information router can select the right policy. The incident-family sensitivity removes all 280 FRESH packets in family `UB53F:000`; on the remaining 20,840 packets, N is 99.45%, the union remains 100%, and headroom is 115 packets.

The observed errors were STOP/CONTINUE errors: R had 898 false stops and 77 false continues; Q had 390 false continues; N had 116 false continues. No wrong-premise errors or all-three-wrong packets occurred in this matched initial-decision panel. The five population tables and 420 family rows are in the result artifacts; do not pool populations to make a transport claim. Packet rows cluster within families and surfaces; no confidence intervals or inferential qualification were computed.

## Evidence and execution identity

Worktree: `C:\code land\clean-rust`  
Git HEAD: `bf00cfb006c47d7e8bf15ca46ebd4cbb4e55f089`  
Captured dirty-status SHA-256: `812fc2984be3cec6935a3e1ece936034cad946c9891296a41edd2b4ee65de6c8` (376 entries at capture; this is a state snapshot, not a clean-tree baseline. Unrelated work was left untouched).

- Contract: `R1-ATLAS-CONTRACT-v03.json`, SHA-256 `29ec6fa5b33bc5ca0b03622fa1c4d98373ef31468ba0e222dc53c8b03982f4f8`.
- Analysis source: `R1-ATLAS-ANALYSIS-v03.py`, SHA-256 `29be062046218fbb00d32977062f444ea56b3e32610f0f743c2d2adad91054e9`.
- Pretruth freeze receipt: `R1-ATLAS-FREEZE-RECEIPT-v03.json`, SHA-256 `e2dba607d2fe139f5aece63f3b38741073fea4f01efff7ae176fa604c7448090`.
- Results: `R1-ATLAS-RESULTS-v03.json`, SHA-256 `12da9db84ffccbbd84f8efb20d9440162dcf96657b2a24bbbaf2b3e602e5ab38`.
- Per-family anatomy: `R1-ATLAS-FAMILY-ANATOMY-v03.jsonl`, SHA-256 `5a4a46c62d02a07791bf61533c2a6ec733297f193b99e9708d692d68b6da50e5`.
- Engineering opportunities: `R1-ATLAS-ENGINEERING-OPPORTUNITIES-v03.md`, SHA-256 `3d71a28f916da47bb32152ed8564d2fc399cd9099d80cfb175882e59a7547538`.
- Execution receipt: `R1-ATLAS-EXECUTION-RECEIPT-v03.json`, SHA-256 `ce757401122634244e68405b99b15db4690ccf7722c6e511111c09c706d70fec`.
- Bound source truth: FF-UB-53 v02 `LOCAL-DECISION-LEDGER.jsonl`, SHA-256 `a2ce9f48fa9a2ec4d1c933c5128df80036356b05a97515a1b4c221004228c53e`; manifest SHA-256 `bd2c9779f162efd8ded1b38261a105bc0799d9a9bd29e05817e38c5dfc1c04b7`.
- Native correctness source: `source/score.py`, SHA-256 `a1cde1e4954328c33e004ecf4b33d39bd6bb7f0132c69461cced78fbd9fe99b0`. It defines correctness as native choice equal to the Current state's outgoing premise index, or the STOP sentinel when no outgoing premise exists.

The v03 execution receipt records 63,360 consumed `correct` fields, zero action/correctness mismatches, zero other oracle files, and qualification HOLD. Output hashes were checked against that receipt; this is artifact-integrity verification, not an independent replay of the analysis.

## Next decision boundary

The smallest plausible next engineering question is whether a deterministic arbiter using only public request/action information can recover any of the 116-packet retrospective headroom on a separately declared development split. That is **not authorized** by the current Owner GO. Do not fit, route, or use family identity/correctness labels from this atlas to build the arbiter. A new scope and information boundary must be frozen first. Mechanistic explanations remain outside Fabbi’s current atlas result.

## Library record

The local Worker route was healthy at closeout (`proposed_research_only`, `research:read/write`). The v01 and v02 pretruth stops and the v03 completed atlas were registered as separate metadata-only research records. Read-back confirmed status and matching artifact hashes for each. All three remain `authority_status=proposed`; registration is not promotion or qualification.

- v01 stopped attempt: `research:run:ff-ub-rescue-50-53-r01:r1-atlas-pretruth-stop-v01-20261203:a001` — failed, 5 artifacts, read-back hash mismatches 0.
- v02 stopped attempt: `research:run:ff-ub-rescue-50-53-r01:r1-atlas-pretruth-stop-v02-20261203:a001` — failed, 5 artifacts, read-back hash mismatches 0.
- v03 atlas: `research:run:ff-ub-rescue-50-53-r01:r1-atlas-developmental-atlas-v03-20261203:a001` — succeeded, 11 artifacts, read-back hash mismatches 0.

This v02 history note was written after those read-backs; v01 remains the earlier point-in-time snapshot.
