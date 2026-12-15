# GF-05 Negative-Data Ledger v01

Failures are preserved under distinct identities. Corrected attempts do not erase them.

| Attempt | Observation | Disposition |
|---|---|---|
| V01 / a001 | Frozen decrease carried before=0 and after=0; mutation admission refused; no outputs. | Invalid fixture; preserved with original V01 population archive. |
| V02 / a002 | Shared population loader demanded storage fields on graph/ranking/dependency records; precondition failed. | Loader defect, not a scientific result. |
| V02 / a003 verifier A001 | Python accounting assumed Arc slice entry size 8 bytes rather than the target's 16. | Verifier defect; native output unchanged. |
| V02 / a003 verifier A002 | Python unpacked continuity/disclosure tuple in reverse order. | Verifier defect; native output unchanged. |
| V02 / a003 analysis A001 | Derived feature binding assertion failed. | Analysis/verifier defect; terminal analysis rerun under corrected binding. |
| V02 / a003 workspace test A004 | Compilation remained active without diagnostics/target writes for over six minutes; tests did not begin. | Interrupted compile, not a test failure. Retry with incremental off passed. |
| V03 / a004 | Storage evaluator read the V02 manifest while running V03; independent final hash check failed. | Invalid evaluation binding; preserved verifier failure and exact used manifests. |
| V02 population | Storage edits were labeled clustered but were spread across payload, so locality contrast was not valid. | Population-design defect; superseded by fresh V03 hotset/dispersed pairing. |
| DEV-trained repair selector | Held-out regret rose to 13.46 ms on SELECT and 64.50 ms on STRESS. | Adverse economic result; selector not admitted. |
| 64 KiB COW | DEV retained full modeled payload and ran slower than full copy; some other roles also slowed. | Page-size/locality limitation retained. |
| Original math scratch | Exact names/hashes not recovered after partial authorized searches. | NOT RECOVERED; native controls are not claimed as replay. |

Other failed and passing logs, raw fixtures, manifests, verifier receipts, code corrections and command lineage remain in results/. The first Cargo command also encountered two binaries and was rerun with an explicit binary name. These are engineering/provenance defects, not scientific counterexamples. No failure was silently dropped.
