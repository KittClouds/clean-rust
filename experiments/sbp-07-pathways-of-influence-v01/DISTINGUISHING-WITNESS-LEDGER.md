# Distinguishing-Sequence Witness Ledger (`SBP-07`)

- **`A1` Insufficient Sum Witness (`01` vs `10`):** `('SHIFT_APP_0', 'READ_SUM')` (`01 -> 10` sum `1`, `10 -> 00` sum `0`).
- **`A2` One-Way Indexed Retrieval Truncation:** Dropping any source coordinate allows colliding distinct strings matching on transmitted prefix while flipping unrequested queried index.
- **`A3` `C5` Odd-Cycle Witness:** Valid 3-coloring = `[0, 1, 0, 1, 2]`; best 2-coloring covers only `0.80` of edges (`0` conflicts strictly requires `3` colors / `2` fixed bits).
- **`A5` Multi-Hop Witnesses:** `OutputOnly_Hop1` loses `(0,1)` vs `(1,0)` at `Hop_1 (S -> H1)`; `Truncated_Hop2` loses `b1=1` vs `b1=0` at `Hop_2 (H1 -> H2)`.
