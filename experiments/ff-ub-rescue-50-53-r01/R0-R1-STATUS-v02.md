# FF-UB Rescue R0/R1 status

**As of:** 2026-12-03  
**Principal engineer:** Fabbi  
**Disposition:** R0 recovery complete for the current bounded packet. R1 remains blocked.

## R0 verified

The authoritative local releases FF-UB-48 v02, 49 v01, 50 v01, 51 v01, 52 v01, and 53 v02 all passed byte-level manifest verification. The audit checked every manifest-listed file, bound each `RUN-MANIFEST.json` through its `RELEASE-IDENTITY.json`, and compared the complete directory census. Result: 442/442 listed files matched; 0 missing, mismatched, or unexpected paths; 1,868,689,066 payload bytes. The complete receipt is `RECOVERY-INVENTORY-v01.json`; its source verifier is `Verify-ReleaseInventories.ps1`.

FF-UB-53 v02 is the recovered R/Q/N release. Exact equations and source identities are in `NATIVE-POLICY-CONTRACT-v01.md`. Preserved replay pointers are in `REPLAY-POINTERS-v01.json`; this rescue did not rerun or rescore them. FF-UB-53's prior failed v01 precontact attempt remains a distinct failure and is not substituted for authoritative v02.

## Public identity join

`RQN-PUBLIC-INITIAL-IDENTITY-MAP-v02.jsonl` contains the identity mapping for every initial-state R/Q/N packet in the public fresh and historical populations. The independent counters in `RQN-PUBLIC-JOIN-VERIFICATION-v02.json` report 21,120/21,120 fully aligned rows: FRESH 16,800; HISTORY 2,880; UB42-12, UB42-24, and UB42-36 480 each. Missing/extra menus and requests, duplicate public/menu/request/catalog IDs, candidate-set mismatches, ambiguous mappings, feature mapping errors, and score-vector alignment errors were all zero. The source candidate order is retained; STOP is a separate sentinel at index (n). This is identity and vector-shape verification only: no accuracy, correctness, oracle union, or execution success was calculated.

## R1 block and truth firewall

During an earlier pretruth probe, one row of `LOCAL-DECISION-LEDGER.jsonl` was inadvertently read. The event is disclosed in `R1-PRETRUTH-ACCESS-INCIDENT-v01.json`. No label value was reused; no other truth artifact was opened for this map; original FF-UB releases were not modified. This invalidates the originally intended clean pretruth status. The FF-UB-53 scoring receipt records `oracle_opened_after_commit=true` and `protected_evaluation=CLOSED`; neither that history nor file presence establishes current R1 row-level developmental-use authority.

Do not open `EVAL-ORACLE.jsonl`, `REGRESSION-ORACLE.jsonl`, `LOCAL-DECISION-LEDGER.jsonl`, `FAMILY-SUCCESS.jsonl`, `EXECUTION-ERRORS.jsonl`, or `METRICS.json`. R1 stays blocked pending incident disposition and explicit authorized truth use. The frozen estimand is Notebook `note_91818cb49109490b`, revision 1. It calls for matched initial-state correctness and the R/Q/N joint table; full executions and first divergence remain a separate analysis. Do not splice trajectories.

## Not performed

No fitting, new encoder extraction, tokenizer/model/CUDA contact, protected evaluation, deployment, or canonical promotion occurred in this recovery packet. E4-01, Applicability v1, and the evidence-span proposal were not advanced here.
