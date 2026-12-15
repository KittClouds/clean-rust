# Hypothesis Disposition (`SBP-07`)

| Hypothesis | Core Claim | Empirical & Exact Result | Disposition |
|---|---|---|---|
| `IX-P1` | Receiver-relative messages preserve future ops better than sender-output messages | `A1`: `Sum_Plus_Newest_2b` achieves `1.00` future acc vs `Sum_Only_2b` `0.50` (`2` bits each) | **SUPPORTED (Exact Reference)** |
| `IX-P2` | Receiver side info / interaction reduces payload bits (bounded by control/round costs) | `A2`: interactive saves bits at `n=4,8` (`2` rounds), no savings at `n=2`; `A3`: `C5` uses `chi=3` (`2` bits) | **CONDITIONALLY SUPPORTED (Latency/Round Bound)** |
| `IX-P3` | Small local leakage accumulates coherently or via coupling | `C2`: `20 x 0.02 = 0.40` coherent (`0.0946` RMS); `C3` `0.015 -> 7.50` at `T=500`; `C5` `eig=1.2` | **SUPPORTED (Exact & Trajectory)** |
| `IX-P4` | Semantic correctness, recipient correctness, and temporal validity fail independently | `A1`/`T10` wrong-recipient/`Stage D` `T0`/`T1` (`known_stale` vs `dup` vs semantic) | **SUPPORTED (Separable Counterexamples)** |
| `IX-P5` | Selective propagation improves useful vs leakage frontier under matched budgets | Clears `100.0%` leakage red on Diamond (`>=20%`) & `88.9%` drift red on `R3_Bias`; no gain on `T1_Chain_L1` | **CONDITIONALLY SUPPORTED (Convergent Interference)** |
| `IX-P6` | Different functions impose distinct topology/cut needs on same source | `Parity` (`1` bit through `cut=1`!) vs `OneWay Indexed` (`n` bits fails `cut=1`) & `Deadline L=8` | **SUPPORTED (Function-Dependent Bounds)** |
