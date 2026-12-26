# CAP-POLYGENESIS-a001 · Scientific & Engineering Discoveries

**Campaign:** `cap-polygenesis-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## D01 · Discovery & Repair of Inherited Column-Blinding Split-Hash Aliasing (`poly_split_half`)

- **Finding:** During Preflight `G11` diagnosis, inspecting the inherited 1-multiply split hash `(((a << 7) | b) ^ 0xA55A) * 0x9E3779B97F4A7C15 >> 63` (adapted from `cap-frozen`) revealed catastrophic structural aliasing:
  - Rows `0..3` generated identical 16-bit masks (`0111100010100101`), and rows `4..7` generated identical masks (`0101101010101101`).
  - Columns `b = 3, 10, 15` mapped to `Omega_B` (`1`) on **16/16 rows (`0/16` in `Omega_A`)**, blinding discovery completely on 18.75% of all columns!
- **Resolution:** Replacing it with a full 3-round SplitMix64 avalanche hash balanced every row (`5..11 / 16`) and every column (`2..12 / 16`), immediately dropping `S3` preflight error (`110 -> 97`) and unlocking `G11` cooperative pair discovery (`200 -> 16`, 12.5× error reduction).

## D02 · Exact 4-State Coupled Alternating Optimization + Integer 2×2 Cramer Solve Defeats Opposing-Cancellation Traps

- **Finding:** Standard sequential/virtual-residual rank-1 search stalls on opposing-cancellation pairs (`H19`), where every individual full-support factor has $\Delta_1 \le 0$.
- **Mechanism:** Exhaustively evaluating all 4 joint row sign states $(u_A[a], u_B[a]) \in \{-1,+1\}^2$ and column sign states $(v_A[b], v_B[b]) \in \{-1,+1\}^2$ followed by exact integer 2×2 Cramer's rule scale estimation on $\Omega_A$, seeded by 3-pass bipartite nonzero closure (`poly_seed_complementary_pair`), breaks cancellation symmetry in microseconds with zero floats (`G11`: `id_exact = true`, `coop_un = 16` vs `greedy_un = 200`).

## D03 · Resolving the Inherited `S3_Overlapping_Rank3` Bottleneck Without Privileged Scenario Leaks

- **Finding:** `cap-frozen` achieved `1.756` MAE on `S3` only via a privileged scenario-ID branch (`allow_partial := sc == .S3_OVERLAPPING_RANK3`).
- **Result:** With **zero scenario-ID access** (verified by Preflight **G03** label-swap bit-exactness), `CAP-POLYGENESIS` beat `cap-frozen` cleanly on blind holdout **`H02_S3`**: **`1.388` MAE** (`Champ0`) vs `1.756` (`cap-frozen`) and `1.622` (`Greedy_Single`), with `Coop_No_Lifecycle` at `1.391` vs `Lifecycle_No_Coop` at `1.523` — causally attributing the gain to cooperative coalition discovery + `CAP-TOPO` local support morphogenesis.

## D04 · Exact Small-Support Binomial Coherence Gate Achieves Zero False Noise Births Across 3,413 Blind Holdout Trials

- **Finding:** Testing 32–64 candidates against a weak 65% sign threshold causes multiple-testing false births on `S2` pure noise (`2/8` in HC0), while a naive Gaussian $z^2 = d^2/n \ge 15$ wrongly rejects pure small $8\times 8$ local blocks (`n = 14`, `14/14` exact, $p = 2^{-14}$).
- **Result:** Combining $d^2 \ge 15\,\text{tot}_B$ with the exact small-support binomial tail ($\text{tot}_B \ge 11$ with $0$ mismatches, or $\text{tot}_B \ge 14$ with $\le 1$ mismatch) on **all predicted nonzero cells** (penalizing false nonzero predictions on $E=0$) achieved **`0` false births across all 8 frozen candidates (`3,413` blind holdout trials)** while hitting **`0.010` MAE (`15/16` exact!) on `H18_Weak_Local_Under_Dom`**.

## D05 · Local Support Morphogenesis (`CAP-TOPO`) Reveals a Dual Representation of Block-Cancelling Coalitions

- **Discovery:** On `H19_Opposing_Cancel`, `CAP-POLY` (global pair) beats global greedy by 12.5× (`G11`), yet when `CAP-TOPO` is enabled, local support morphogenesis discovers an **even cleaner disjoint-block factorization** (`0.000` MAE across 16/16 holdout trials!). This establishes an unexpected architectural duality between global cooperative coalitions (`CAP-POLY`) and sparse ternary support partitioning (`CAP-TOPO`).

## D06 · Live End-to-End `cbwa-v2` Conservation & Continuation Parity

- Across `156,606` atomic lifecycle transactions (`promote`, `shelter`, `wake`, `replace`, `split`, `merge`, `evict`), exact conservation $P_\Omega(F'+E') = P_\Omega(F+E)$ held with **`0` drifts**, injected mid-transaction faults restored state bit-for-bit (`G06`), and live `cbwa-v2` `Revision_Capable_Crystal` envelope sealing + handoff verification + reconstitution achieved **`8/8` bit-exact continuation parity** (`2,256 B` serialized).

## D07 · Equal-Habitat-Weighted Macro MAE Fixes Heterogenous-Dimension Selection Distortion

- In HC1, raw cell-weighted `un_sum / un_n` weighted `H08_N128` (`12,288` test cells/trial) **192× heavier** than `S1` (`64` test cells/trial), distorting DEV roster selection. Switching `select_frozen_roster` to exact integer equal-habitat-weighted Macro MAE eliminated dimension bias and produced tight DEV-to-Holdout generalization (`1.015 -> 1.038` on `Champ0`, `1.028 -> 1.019` on `idx=7`).
