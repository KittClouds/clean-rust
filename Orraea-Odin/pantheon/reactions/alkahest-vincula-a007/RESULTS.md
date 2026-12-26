# PANTHEON-ALKAHEST-a007 · VINCULA Results

- **Scientist:** Luz · **Engineer:** Maeris · **Standing:** `proposed` / **`HOLD`** · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-vincula-a007\vincula_a007.exe` (`391168` B, SHA-256 `ea34b56f8a0cac40a05e617b66e602644eb5a386791939cc163c7326c3d74c02`)
- **Hygiene:** Python AST `zero_float=0`; Odin `float=0 do=0` (`-o:speed -microarch:native`)
- **Custody:** `229/229` donor + `a001`–`a006` files unchanged (`0/0/0`)
- **Gates:** **`14/14 PASS`**
- **Python verification:** `8/8` families satisfy `dim A(T) ∈ {0, 1, 3}`, `0` exhaustive `2^d` truth-table mismatches; explicit nilpotent witness `N = [0,0,0,0,0,1]` (`N != 0, N^2 == 0`) verified for `SPAGYRIA`'s `cyclic_coupled_6`.
- **Native Odin campaign:** `102,400` cheap quotient checks (`0.4 ms`), `12,800` blind separator searches, `12,800` certified recoveries; **`52,428,800`** cumulative non-DCE'd evaluations:

| Strength `k` | `Q_i` Pairs/Bond | Expanded Cubic Terms | Packed `c3` (ms) | **Bonded `XOR l_i Q_i` (ms)** | **Speedup** |
| :---: | :---: | :---: | ---: | ---: | ---: |
| `1` | `3` | `24` | `169.96` | **`29.98`** | **`5.66x`** |
| `1` | `6` | `48` | `319.89` | **`40.13`** | **`7.97x`** |
| `2` | `3` | `48` | `320.00` | **`39.42`** | **`8.11x`** |
| **`2`** | **`6`** | **`96`** | `625.84` | **`60.92`** | **`10.27x`** |
