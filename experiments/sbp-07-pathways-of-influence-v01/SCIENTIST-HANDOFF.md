# Operator Handoff (`FIREFLY IX / SBP-07` -> Scientist 1)

- **Campaign:** `sbp-07-pathways-of-influence-v01` (`Qualification: HOLD`, `INDEPENDENT_EXPLORATORY_RESEARCH`)
- **All Gates Summary:** `Stage 0` (`0A` epoch-2 fix + `0B` comparator fix + `0C` ABI/nbytes/order): `PASS`; `Stage A`: `PASS`; `Stage B`: `PASS`; `Stage C`: `PASS`; `Stage D`: `PASS`.

### 1. Which functional distinctions had to cross each interface?
Those separating downstream equivalence classes under permitted future ops (`(sum, b1)` on FIFO `A1`; full string on 1-way indexed retrieval `A2`; vertex color `chi=3` on `C5` `A3`).

### 2. Which distinctions could safely be discarded?
Constant irrelevant bits (`A1` distractor flags in `A5` `Task_Conditioned_2b`, parity-irrelevant permutations in `A2 Parity`).

### 3. Did immediate sufficiency differ from future-operation sufficiency?
Yes (`A1`): `Sum_Only_2b` achieves `1.00` immediate acc yet drops to `0.75` on `SHIFT_APP_0` (`01` vs `10`).

### 4. Did receiver information reduce communication?
Yes cleanly in `A1` (`Sum_Only + local b1` restores `1.00` accuracy) and `A3` (`C5` edge side info reduces 5 vertices to 3 colors / 2 bits).

### 5. Did interaction reduce total cost or merely redistribute it?
`A2` shows at `n=2` interactive (`1+1=2` bits across `2` rounds) saves zero bits; at `n=4,8` (`3/4` vs `4/8` bits) it trades payload bits for `2`-round control latency (`S7-NC14`).

### 6. Where did the first irreversible loss occur?
`Stage A5`: `OutputOnly_Hop1` loses `(0,1)` vs `(1,0)` at `Hop_1 (S -> H1)`; `Truncated_Hop2` loses `b1` at `Hop_2 (H1 -> H2)`.

### 7. Which functions encountered topology-dependent limitations?
Convergent Diamond/Barbell topologies expose cross-talk leakage in `P01`/`P06`/`P07`; `T3_Chain_L8` triggers latency timeout (`depth=8 > deadline=6`).

### 8. Which limitations were caused by bandwidth rather than topology?
`T7_Barbell_cut1` (`cut=1 < 2b`) blocks ALL mechanisms (including oracle `P10`) due strictly to `2^b < N` transcript capacity (`A4` `min(1, 2^b/N)`).

### 9. Did selective routing outperform direct routing?
Yes on convergent/noisy topologies (`T6_Diamond`: `P03` cuts leakage by `100.0%` vs `P01_Direct_Shortest_4b`); **no** on clean 1-hop chain `T1`.

### 10. Did any apparent advantage depend on privileged information?
No: ordinary arms use `PublicPropMsg` blocking 12 oracle fields (`AttributeError`); `P10` & `P00` (over-cap) are segregated diagnostics.

### 11. Did convergent pathways amplify or cancel useful influence?
Both verified in `C2`: coherent `20 x 0.02 = 0.40`, independent RMS `0.094587`, and diamond destructive cancel `+0.8 - 0.8 = 0.0` (`S7-NC7`).

### 12. How did protected leakage accumulate over time?
`C3`: `P_Direct_Unfiltered` under `R3_Bias` grows linearly `0.0150` (`T=1`) -> `7.5000` (`T=500`).

### 13. Did local influence bounds predict global behavior?
No (`C3`/`C5`): tiny `0.015` local step bias reaches `7.50` drift (`T=500`), and locally stable `0.5` units couple via `0.7` into unstable `eig = 1.2` (`norm_20 = 54.22`).

### 14. Which mechanisms achieved protection through excessive suppression?
`P_Excessive_Suppress_Zero` (`C4`) zeros leakage ONLY by zeroing useful transfer (`0.0000`), explicitly disqualified.

### 15. Did temporal validity require information absent from the original payload?
Yes (`Stage D`): `T0_Payload_Only_0B` incurs `0.3153` known stale and `102` epoch-ceiling violations.

### 16. Could obsolete information be safely rejected?
Yes (`0` silent resurrections, `0` known-stale commits across `T2/T4/T5` after repairing `Stage 0A` `epoch=2` exhaustion rejection).

### 17. What guarantees were impossible under the public observation contract?
Absolute `0.0` global unseen-invalidation staleness (`D3`: `0.50` blind pair) without adding explicit lease/ACK rounds (`T3_Lease`).

### 18. Which mechanisms remained advantageous after all communication costs were included?
`P03_Exact_RecvRel_Typed_3b` (`3 b/hop` incl. header) on convergent multi-recipient cuts, `P_Orthogonal_Chan` on aligned repeated bias (`-88.9%`), and `T2`/`T5` (`12-16 B`, `-93.8%..-95.3%` vs full log).

### 19. Which hypotheses failed, remained inconclusive or received scoped support?
`IX-P1`, `IX-P3`, `IX-P4`, `IX-P6` supported on exact/trajectory checks; `IX-P2` & `IX-P5` conditionally supported (scoped to `n>=4` interactive & convergent cuts; zero gain on clean 1-hop chains).

### 20. What verified propagation contracts should Camp III retain for FIREFLY X?
Receiver-relative typed interfaces (`Stage A/B`), repaired non-saturating epoch-ceiling semantics (`Stage 0A`), `(epoch, event_id, gen_floor)` idempotence fences (`Stage D`), and `<= 20%` cumulative drift safeguards (`Stage C`).

