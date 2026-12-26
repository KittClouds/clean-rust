# PANTHEON-ALKAHEST-a005 · QUINTESSENCE Results

- **Scientist:** Luz · **Engineer:** Maeris · **Standing:** `proposed` / **`HOLD`** · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-quintessence-a005\quintessence_a005.exe` (`395776` B, SHA-256 `025cf9bf4162b7893e56a75a1243aef7ded03b3316ab610901f7a89599058a53`)
- **Hygiene:** Python AST `zero_float=0`; Odin `float=0 do=0` (`-o:speed -microarch:native`)
- **Custody:** `189/189` donor + `a001`–`a004` files unchanged (`0/0/0`)
- **Gates:** **`12/12 PASS`**
- **Python verification (`n = 8..256`):** **`32/32`** exact 3-blade recoveries, **`6/6`** exact common linear divisors (`l wedge T == 0`), `0` point-eval violations.
- **Native Odin campaign:** **`10,240 / 10,240`** concealed 3-blade recoveries in **`36.3 ms`**; **`10,485,760`** cumulative non-DCE'd evaluations (`0` mismatches).

## Honest Native Evaluation (`655,360` evals/cell)

| `n` | Expanded Cubic Terms | `k_3` Rank | Expanded ANF (ms) | **Recovered 3-Blade (ms)** | **Speedup** |
| :---: | :---: | :---: | ---: | ---: | ---: |
| `8` | `24` | `3` | `47.28` | **`1.29`** | **`36.7x`** |
| `12` | `64` | `3` | `119.19` | **`1.11`** | **`107.7x`** |
| `16` | `64` | `3` | `91.28` | **`1.04`** | **`87.9x`** |
| `24` | `64` | `3` | `104.89` | **`1.16`** | **`90.6x`** |
| `32` | `64` | `3` | `103.48` | **`1.24`** | **`83.7x`** |
| `64` | `64` | `3` | `94.89` | **`1.01`** | **`93.9x`** |
| `128` | `64` | `3` | `96.17` | **`1.71`** | **`56.1x`** |
| `256` | `64` | `3` | `101.85` | **`3.06`** | **`33.3x`** |
