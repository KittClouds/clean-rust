# PANTHEON-ALKAHEST-a002 · CHRYSOPOEIA Results

- **Scientist:** Luz · **Engineer:** Maeris · **Standing:** `proposed` / **`HOLD`** · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-chrysopoeia-a002\chrysopoeia_a002.exe` (`394752` B, SHA-256 `eafcf6743c5b47ad072fa0bbda786a26b2cafb23dc3b36a22bb67f7e64c93819`)
- **Hygiene:** Python AST `zero_float=0`; Odin `float=0 do=0` (`-o:speed -microarch:native`)
- **Custody:** `143/143` donor + `POLARIS-a001` files unchanged (`0/0/0`)
- **Gates:** **`7/7 PASS`**

## Headline Exactness
- **Python verification (`n ∈ {8,12,16,24,32,64}`):** **`144/144`** exact, `0` coeff-equiv failures, `0` `AND != rank(B)/2`, `0` point mismatches.
- **Native Odin (`65,536` evals/cell):** **`18/18`** exact, `0` coeff-equiv failures, `0` AND mismatches, `0` point mismatches.

## Native Execution Throughput (`65,536` evals, same `u64` popcnt ISA)

| `n` | Regime | `r = rank(B)/2` | ANF Pairs | Scalar Direct (ms) | **Packed Direct (ms)** | **Symplectic Factored (ms)** | **Speedup vs Packed** |
| :---: | --- | :---: | :---: | ---: | ---: | ---: | ---: |
| `8` | `low_rank_r3` | `3` | `14` | `1.343` | `0.689` | **`0.300`** | **`2.29x`** |
| `16` | `low_rank_r3` | `3` | `44` | `2.568` | `1.234` | **`0.445`** | **`2.77x`** |
| `24` | `low_rank_r3` | `3` | `147` | `5.543` | `1.593` | **`0.275`** | **`5.78x`** |
| `32` | `low_rank_r3` | `3` | `235` | `10.435` | `1.966` | **`0.457`** | **`4.30x`** |
| **`64`** | **`low_rank_r3`** | **`3`** | **`926`** | `35.720` | `3.494` | **`0.456`** | **`7.66x`** |
| **`64`** | **`high_rank`** | **`32`** | **`1,043`** | `37.510` | `3.486` | **`2.724`** | **`1.27x`** |

Full 18-row table: [CATALYTIC-LEDGER.csv](CATALYTIC-LEDGER.csv).
