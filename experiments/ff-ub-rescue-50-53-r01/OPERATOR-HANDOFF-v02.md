# FF-UB Rescue | R0/R1 handoff 02

**To:** Fabbi, Principal Engineer  
**Date:** 2026-12-03  
**Scope:** Existing evidence recovery and public-only R1 join preparation  
**Disposition:** R0 complete for this packet; R1 blocked.

## Result

All six authoritative releases FF-UB-48 v02 through FF-UB-53 v02 passed the independent manifest-to-file audit: 442/442 files, 0 missing, 0 mismatched, 0 unexpected paths, 1,868,689,066 payload bytes. The full per-file result is `RECOVERY-INVENTORY-v01.json`; the compact current inventory is `RECOVERY-INVENTORY-v02.json`. Release roots, replay pointers, and their hashes are in `REPLAY-POINTERS-v01.json`. FF-UB-53 v02 is authoritative; its V01 failed precontact attempt remains preserved and separate.

The native FF-UB-53 policies are now transcribed with source/checkpoint hashes in `NATIVE-POLICY-CONTRACT-v01.md`. R scores each ordered premise under the actual goal and appends a learned scalar STOP score. Q selects a strictly positive current-versus-other entity score contrast while retaining the actual goal. N applies the same contrast after replacing the goal with a deterministic label-blind neutral alias. R's first maximum wins (candidate order precedes STOP); Q/N choose STOP on nonpositive ties and earlier premise on positive ties. This recovers the operator contract; it does not explain its mechanism or establish new performance.

The public identity join mapped **21,120/21,120** initial packets: 16,800 FRESH, 2,880 HISTORY, and 480 each in UB42-12/24/36. Missing/extra keys, duplicate keys, candidate-set mismatches, ambiguous mappings, feature mapping errors, and score-vector alignment errors were all zero. Candidate menus were 12-wide for 20,160 rows, 24-wide for 480 rows, and 36-wide for 480 rows; the verified vectors were respectively 13/25/37 raw R scores including STOP and n/n Q/N contrasts with STOP at index n. The join preserves original semantic Current/Goal identity, exact premise-text hashes, occurrence IDs, candidate order, feature IDs, and STOP as a separate sentinel. It reads no correctness field and computes no accuracy or oracle ceiling. See `RQN-PUBLIC-JOIN-VERIFICATION-v02.json` and `RQN-PUBLIC-INITIAL-IDENTITY-MAP-v02.jsonl`.

## Blocker and authority

One row of `LOCAL-DECISION-LEDGER.jsonl` was inadvertently exposed during the earlier pretruth probe. The event is disclosed in `R1-PRETRUTH-ACCESS-INCIDENT-v01.json`; its label value was not reused, and the original FF-UB release files were not modified. This invalidates the clean pretruth claim. The existing FF-UB-53 scoring receipt records `oracle_opened_after_commit=true` and `protected_evaluation=CLOSED`; it does not grant current developmental use. Notebook `note_91818cb49109490b@rev1` freezes the estimand, but no row-level R1 truth authority or incident disposition is established. R1 remains blocked until both are explicit.

Truth-bearing filenames and hashes are listed as metadata in `RECOVERY-INVENTORY-v02.json`. Do not reopen `LOCAL-DECISION-LEDGER.jsonl`, either oracle, `FAMILY-SUCCESS.jsonl`, `EXECUTION-ERRORS.jsonl`, or `METRICS.json`.

## Next smallest steps

**Fabbi:** retain the release and public-join receipts; review the source equations against `NATIVE-POLICY-CONTRACT-v01.md` and the six preserved replay pointers. Verify source identity before using a replay. Do not rescore or fit as part of this R0/R1 packet.

**Scientist/owner:** disposition the pretruth-access incident and decide whether a specific row-level truth artifact may be used for the frozen developmental estimand. Until that decision and authority are recorded, no R1 correctness table is produced.

No fitting, new encoder extraction, tokenizer/model/CUDA contact, protected evaluation, deployment, or canonical promotion was performed. E4-01, Applicability v1, and evidence-span remain outside this rescue package.
