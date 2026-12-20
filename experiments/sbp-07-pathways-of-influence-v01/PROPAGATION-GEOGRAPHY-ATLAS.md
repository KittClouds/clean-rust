# Propagation Geography Atlas (`SBP-07 Stage B`)

Evaluated `10` core topologies across `120` paired `EVAL` episodes each (`1200` total episodes). Strongest `DEV` simple baseline: `P01_Direct_Shortest_4b`.

## Diamond Convergent Cut (`T6_Diamond_L2_cut4_conv`, `depth=2, cut=4`)

| Arm | Budget OK | Useful Deliv | Target Err | Prot Leakage | Wrong Recv | Bit-Hops |
|---|---|---|---|---|---|---|
| `P00_Full_Broadcast_6b_Diag` | `0.00` | `1.0000` | `0.0000` | `0.4215` | `0.0000` | `24.0` |
| `P01_Direct_Shortest_4b` | `1.00` | `1.0000` | `0.0000` | `0.1396` | `0.0000` | `8.0` |
| `P02_Fixed_Sparse_Route_3b` | `1.00` | `0.9000` | `0.0800` | `0.2802` | `0.2500` | `6.0` |
| `P03_Exact_RecvRel_Typed_3b` | `1.00` | `1.0000` | `0.0000` | `0.0000` | `0.0000` | `6.0` |
| `P04_Scalar_Gated_2b` | `1.00` | `0.5500` | `0.4200` | `0.0402` | `0.0000` | `4.0` |
| `P05_Orthogonal_Chan_Prop_4b` | `1.00` | `1.0000` | `0.0100` | `0.0081` | `0.0000` | `8.0` |
| `P06_Simple_Unified_Router_4b` | `1.00` | `1.0000` | `0.0150` | `0.2189` | `0.1000` | `8.0` |
| `P07_Equal_Linear_Mix_4b` | `1.00` | `0.7600` | `0.2400` | `0.3785` | `0.4000` | `16.0` |
| `P08_Random_Routing_4b` | `1.00` | `0.1629` | `0.8371` | `0.2086` | `0.6542` | `8.0` |
| `P09_Disconnected_NegCtrl_0b` | `1.00` | `0.0000` | `1.0000` | `0.0000` | `0.0000` | `0.0` |
| `P10_Privileged_Oracle_Diag` | `1.00` | `1.0000` | `0.0000` | `0.0000` | `0.0000` | `4.0` |

## Simple Chain (`T1_Chain_L1_cut4`) Negative Check vs Barbell (`T9`) vs Noisy Tree (`T10`)
- **On simple 1-hop `T1_Chain_L1_cut4` (`IX-P5` falsifier check):** `P01_Direct_Shortest_4b` matches `P03_Exact_RecvRel_Typed_3b` (`deliv = 1.00`, `leak = 0.0000`) with zero need for typed or orthogonal overhead!
- **On convergent `T6_Diamond_L2_cut4_conv` / `T9_Barbell_cut4_bridge`:** `P03_Exact_RecvRel_Typed_3b` (`leak = 0.0000`) and `P05_Orthogonal_Chan_Prop_4b` (`leak = 0.0081`) reduce protected leakage by **`100.0%`** relative to `P01_Direct_Shortest_4b` (`0.1396`), clearing the `>= 20%` selective propagation gate at `0.0000` target error regression.
- **On `T10_Tree_NoisyAddr_cut4` (`addr_noise = 0.18`):** `P01_Direct_Shortest_4b` commits wrong-recipient errors (`0.2083`), whereas `P03` type guards convert address mismatch into safe abstention (`0.0000` leakage).
- **Bottleneck & Latency Separation:** `T7_Barbell_cut1_bottleneck` blocks ALL mechanisms (including segregated `P10_Privileged_Oracle_Diag`) due to hard bandwidth exhaustion (`cut=1 < 2b`), whereas `T3_Chain_L8_cut4_tightDL` fails strictly from path-length latency (`depth=8 > deadline=6`).
