# GF-07 reference-independence audit · V01

| Candidate/evidence | Independent element | Shared element / limitation | Strength |
|---|---|---|---|
| GF-01 Rust BFS | Reported Python closure and exact-number oracle | Same historical fixtures and source contract; replay not repeated here | Historical cross-implementation report only. |
| GF-02 structures | Historical reference/parity receipts summarized by Scientist review | Underlying fixture generation and policy contracts shared; review revision requested by owner is unavailable | Documentary reconciliation; no GF-07 native reexecution. |
| GF-03 geometry | Python mathematical controls; 81 separately compared top-k results | Same frozen populations and numerical contracts; only 81 of 108 native outputs independently compared | Narrow historical independent evidence. |
| GF-04 V03 | NumPy int64 scores, Python arbitrary-precision inequalities and separate packed-bit decode | Same original fixture/bitplane bytes; shared upstream generated representations | Full verifier replay, exact receipt equality; not independent source generation. |
| GF-06 90 receipts | Frozen independent Python BFS/score/ranking/witness/digest verifier rerun | Same historical frozen binary files and schema; compiler/runtime remain shared | Exact output parity of all 90 receipts. |
| GF-06 fresh controls | New Python oracle independently computes graph reachability, score, order, witness and query digest | It consumes the same newly frozen raw fixture file by declared format, not Rust's parsed objects | 6/6 outputs matched for 2 synthetic generations and 3 strategies. |

## Claims excluded

No common-mode proof is claimed for the GF-06 parser because the reference reads its binary fixture independently but uses the same field schema. No hardware/compiler diversity, formal proof, source-code mutation testing, archive-wide source enumeration, production authorization test, or independent Scientist 1 review is complete. Therefore the audit banks contracts and bounded organs at their evidence strength, not as universally qualified mechanisms.
