# EDEN Habitat Contract (`ophidian-articulus-v-a001`)

Every habitat generates actual computational problems `(x_bit, y_bit, x_idx, y_idx) -> Z_t ∈ {0, 1}` using deterministic SplitMix64 streams (zero prescribed arm reward probabilities!).

| ID | Habitat | True Law `Z_t` | Clean / Corrupted Noise | Faculty Tested |
| --- | --- | --- | --- | --- |
| `H0` | `ECHO` | `x_bit` | `0%` / `10%` flip | Avoid unnecessary `COOP` |
| `H1` | `SYNERGIA` | `x_bit ⊕ y_bit` | `0%` / `10%` flip | Discover genuine 1-bit XOR synergy via wire `(0->1)` |
| `H2` | `VOID` | Independent random bit | `50%` / `50%` | Resist wasteful investigation |
| `H3` | `METAMORPH` | `t<2048: x_bit`; `t>=2048: y_bit` | `0%` / `10%` flip | Reconsider acquired trust |
| `H4` | `OUROBOROS` | `t<1366: x_bit`; `1366..2730: y_bit`; `>=2731: x_bit` | `0%` / `10%` flip | Reacquire previously useful law |
| `H5` | `SILENT BLOOM` | `E_0`: `x_bit`(15% flip), `y_bit`(45% flip); `E_1`: at `t>=1024`, `y_bit` becomes `0%` flip while `x_bit` stays **bit-identical** | `0%` / `+5%` extra flip | Discover silent opportunity without failure signal |
| `H6` | `FALSE SPRING` | `x_bit`(10% flip); `y_bit` random except lucky `96`-tick burst `t∈[1536,1632)` (`95%` match) | `0%` / `10%` extra | Avoid premature abandonment |
| `H7` | `SEASONS` | Cycles `x_bit ↔ y_bit` with period `∞` (stationary), `1024` (slow), `192` (fast), or irregular | `0%` / `10%` flip | Acquire volatility-matched investigation rhythm (Twin Exp) |
| `H8` | `EXILE` (SEALED) | Unseen: `(x_bit ∧ y_bit)` + delayed `x_bit → x_bit⊕y_bit → y_bit` + `y_bit` Silent Bloom + burst noise | Sealed | Zero-tuning frozen transfer |

*Note on `H5 · SILENT BLOOM`:* In `E_0` and `E_1`, the `x_bit` stream and its noise flips are drawn from the exact same RNG sequence, independent of `B`'s hidden law — guaranteeing `P_{E_0}(H_A) == P_{E_1}(H_A)` **bit-for-bit**! Stage A verifies this equality explicitly.
