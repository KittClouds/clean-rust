# Counterexample & Negative-Control Ledger (`SBP-07` — All 14 Section 9 Controls)

| ID | Control Condition | Observed Result |
|---|---|---|
| `S7-NC1` | Perfect immediate output, insufficient future info | `A1`: `Sum_Only_2b` gets `1.00` immediate acc yet `0.75` future acc. |
| `S7-NC2` | Sufficient info delivered to wrong recipient | `Stage B T10_Tree_NoisyAddr`: `P01_Direct_Shortest_4b` reaches `wrong_recipient = 0.2083`, leaking `0.0520`. |
| `S7-NC3` | Correct routing through insufficient communication cut | `Stage B T7_Barbell_cut1`: even `P10_Privileged_Oracle_Diag` & `P03` drop to `0.00` delivery at `cut=1 < 2b`. |
| `S7-NC4` | Compression failing without hidden side info / receiver context | `A3` `C5` 2-color 1-bit compression fails edges (`0.80`); `A1` `Sum_Only_2b` succeeds ONLY when receiver owns local `b1`. |
| `S7-NC5` | Exact / large activation delivery producing wrong effect | `C1` path `||J||=10` yields `intended_gain = 0.0` and `prot_leak = 10.0`. |
| `S7-NC6` | Low local leakage with high cumulative trajectory drift | `C3 R3_Bias`: `P_Direct_Unfiltered` has `0.0150` at `T=1` -> `7.5000` at `T=500` (`C2`: `20 * 0.02 = 0.40` coherent). |
| `S7-NC7` | Useful influence destroyed by cancellation | `C2` balanced diamond `+0.8 - 0.8 = 0.0` useful transfer. |
| `S7-NC8` | Duplicate messages causing duplicate effects | `Stage D`: `T1_Versioned_NoDedup_4B` allows `dup_side_effects = 0.0456` vs `T2/T4/T5 = 0.0000`. |
| `S7-NC9` | Perfect isolation via total suppression (disqualified) | `C4`: `P_Excessive_Suppress_Zero` gets `0.0000` drift AND `0.0000` useful transfer. |
| `S7-NC10` | Individually stable systems becoming unstable when coupled | `C5`: `0.5` local eig + `0.7` cross coupling yields joint eigenvalues `[-0.2, 1.2]` (`norm_20 = 54.22`). |
| `S7-NC11` | Correctly transmitted but obsolete info | `Stage D`: `T0_Payload_Only_0B` commits `known_stale = 0.3153` & `102` epoch ceiling violations. |
| `S7-NC12` | Unseen invalidation boundary (information access limit) | `Stage D3`: identical delivered trace across `(W0, W1)` yields `0.50` blind global stale without lease ACKs (`T3_Lease` lowers global stale to `0.0000` at coverage `0.4543`). |
| `S7-NC13` | Simple direct mechanism matching complex propagation | `Stage B T1_Chain_L1_cut4`: `P01_Direct_Shortest_4b` (`Deliv=1.00`, `Leak=0.0000`) matches `P03_Exact_RecvRel_Typed_3b` without selective overhead. |
| `S7-NC14` | Interactive/communication savings offset by round/latency/control costs | `A2` interactive indexed retrieval (`n=2`) sends `1 + 1 = 2` bits across `2` rounds (latency `2x`, zero total bit reduction vs one-way `2` bits). |
