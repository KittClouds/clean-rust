# PLASTICITY CAUSAL INTERVENTION ATLAS (`Stage B`, `2 x 120` paired EVAL eps)

Each episode shares one `K=16` acquired checkpoint and evaluates cloned held-out query probes under all `8` causal branches:

| World | Full Acq | Disable | Freeze Ref | Reset | Exchange (`Rec` / `Donor`) | Restore | Sham | Replay | `Gate C` |
|---|---:|---:|---:|---:|---|---:|---:|---:|---|
| `binary_gf2_d6` | `1.0000` | `0.5000` | `1.0000` | `0.5000` | `0.4944` / **`1.0000`** | `1.0000` | `1.0000` | `0.5000` | **`True`** |
| `scalar_polarity_k16` | `1.0000` | `0.5000` | `1.0000` | `0.5000` | `0.0000` / **`1.0000`** | `1.0000` | `1.0000` | `0.8583` | **`True`** |

## Family-Level Causal Witness Contrasts (`df = 4`, `t_{0.975,4} = 2.776445`)
- **`binary_gf2_d6`:** Reset drop `+0.5000` (`CI [0.5000, 0.5000]`); Restore NI upper `0.0000 <= 0.02`; Sham NI upper `0.0000 <= 0.02`; Exchange follows donor target `+0.5056`.
- **`scalar_polarity_k16`:** Reset drop `+0.5000` (`CI [0.5000, 0.5000]`); Restore NI upper `0.0000 <= 0.02`; Sham NI upper `0.0000 <= 0.02`; Exchange follows donor target `+1.0000`.
