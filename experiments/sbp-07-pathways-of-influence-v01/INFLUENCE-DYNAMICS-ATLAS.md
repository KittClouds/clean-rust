# Influence Dynamics Atlas (`SBP-07 Stage C`)

## 1. Exact Mathematical References (`C1`, `C2`, `C5`)
- **`C1` Jacobian Chain (`J3 @ J2 @ J1` vs Finite Differences):** max abs diff = `1.188e-10`; misdirected large-norm path (`||J||=10`) yields `intended_gain = 0.0` and `prot_leak = 10.0`.
- **`C2` Convergent `20`-Pathway (`0.02` amp/path):** coherent sum = `0.4000`, independent zero-mean RMS theory = `0.089443` (`empirical 120 eps = 0.094587`); diamond cancellation = `0.0`.
- **`C5` Coupling Stability Counterexample:** isolated eigenvalues = `0.5000`; `0.7` cross-coupling produces joint eigenvalues `[-0.2, 1.2]` (`norm at T=20 = 54.22` vs small-gain `0.3` coupling `0.016305`).

## 2. Trajectory Accumulation (`T = 1` vs `T = 500`, `120` Paired `EVAL` Episodes)

| Policy | `R3_Bias T=1` Drift | `R3_Bias T=500` Drift | `R3 T=500` Useful Tx | `R1_Indep T=500` Drift | `R6_Switch T=500` Drift |
|---|---|---|---|---|---|
| `P_Direct_Unfiltered` | `0.0150` | `7.5000` | `1.0000` | `0.3574` | `5.3033` |
| `P_Scalar_Gate_Strong` | `0.0097` | `4.8750` | `0.9900` | `0.2323` | `3.4471` |
| `P_Sparse_Mask_Fixed` | `0.0067` | `3.3750` | `0.9900` | `0.1608` | `3.1206` |
| `P_Orthogonal_Chan` | `0.0008` | `0.3750` | `1.0000` | `0.0179` | `3.1930` |
| `P_Excessive_Suppress_Zero` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.0000` |
| `P_NoOp_Ctrl` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.0000` |

## 3. Critical Negative & Boundary Takeaways
- **`C3` Local vs Global Trap:** `P_Direct_Unfiltered` has tiny local step leakage (`0.0150` at `T=1`) yet accumulates `7.5000` protected drift by `T=500` under persistent bias.
- **`C3` Static Orthogonal vs Target Switch:** `P_Orthogonal_Chan` cuts persistent bias drift by `88.9%` vs `P_Sparse_Mask_Fixed` (`0.3750` vs `3.3750`) on aligned directions, **but** jumps to `3.1930` when a protected direction switches (`R6`).
- **`C4` Suppression Counterexample:** `P_Excessive_Suppress_Zero` achieves `0.0000` protected drift ONLY by zeroing useful transfer (`0.0000`) — explicitly disqualified.
