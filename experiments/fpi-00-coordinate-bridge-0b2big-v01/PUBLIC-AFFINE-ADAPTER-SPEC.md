# FPI-00 Stage 0B.2B-I-G — Public Affine Adapter & Timing Contract (`Gates 01–03`)

Implemented in [coord_bridge_adapter.py](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/scripts/coord_bridge_adapter.py) with parity verified in [EXACT-COORDINATE-PARITY-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/EXACT-COORDINATE-PARITY-RECEIPTS.json) and contract details in [ADAPTER-INFORMATION-FIREWALL.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/ADAPTER-INFORMATION-FIREWALL.json).

## 1. Deterministic Label-Free Coordinate Policies

- **Primary `G1_lex_canonical`:** Sorts the `8` distinct public support operand vectors `{x_0..x_7}` lexicographically, selects anchor $t = \text{sorted}[0]$, greedily selects the first four differences $s_i - t \pmod 3$ whose column rank grows to $4$ (`B = [s1-t, s2-t, s3-t, s4-t]` invertible over `GF(3)`), and maps every support & query vector via $u = B^{-1}(x - t) \bmod 3$.
- **Alternative `G3_pres_order`:** Selects anchor $t = x_0$ in presentation order and takes the first `4` independent differences in stream order (`rank == 4`).
- **Invertible Scramble Control `G2_fixed_invertible_scramble`:** Applies fixed invertible public `M_scr` + shift `c_scr` independent of episode support operands.

## 2. Non-Streaming Buffering & Timing Disclosure (`Gate 03`)

- **`streaming_online_preserved: false`:** Because `G1_lex_canonical` requires sorting the complete `8`-operand support set `{x_0..x_7}` to pick the global anchor $t$, it **buffers all `8` support operands** before emitting step `0` (advance access to support operand geometry ONLY; **zero future `y_t` labels are read**, and the frame `(t, B, B^-1)` is frozen before any feedback arrives and held constant across the entire episode).
- **Adapter cost (`108` episodes × all `3` policies):** **`0.2344 CPU-s`** total (`~0.72 ms/episode`); persistent per-episode frame state = **`36` bytes** (`t`: 4 int8, `B`: 16 int8, `B^-1`: 16 int8); `contains_operation_solver = false`.
- **Symbolic parity (`Gate 02`):** `729 / 729` (`243 × 3` policies) point-by-point evaluation parity `f_orig(x) == f_trans(u)` verified (`81->81` bijection, exact coeff forward/inverse roundtrip, `243`-rule pushforward `5.55e-17` vs `naive_x_marginal = 0.07223` divergence).
