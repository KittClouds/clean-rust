# Exact Behavioral Equivalence Atlas (`SBP-06 Stage A`)

All finite worlds independently analyzed by BOTH Moore Partition Refinement and Exhaustive Pairwise Distinguishing-Sequence BFS (`0` closure violations, `0` witness failures).

| World / Capability | Reachable States | Classes (`N`) | Min State Bits (`ceil(log2 N)`) | Dual Exact Parity |
|---|---|---|---|---|
| `A1 Passive` (`READ_X, NOOP`) | `4` | `2` | `1` | `True` |
| `A1 + Irrelevant` (`+ IRREL_CONST`) | `4` | `2` | `1` | `True` |
| `A1 Intervention` (`+ COND_FLIP_X_IF_A`) | `4` | `4` | `2` | `True` |
| `A2 Authority` (Read-Only `READ_CURR, READ_HIST, NOOP`) | `44` | `18` | `5` | `True` |
| `A2 Authority` (Full `9` Ops) | `44` | `31` | `5` | `True` |
| `A3 Static Sum` (`READ_SUM, NOOP`) | `4` | `3` | `2` | `True` |
| `A3 Online FIFO` (`+ SHIFT_APP_0/1`) | `4` | `4` | `2` | `True` |
