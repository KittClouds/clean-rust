# PANTHEON-ALKAHEST-a003 · MERCURIUS Results

- **Scientist:** Luz · **Engineer:** Maeris · **Standing:** `proposed` / **`HOLD`** · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-mercurius-a003\mercurius_a003.exe` (`399872` B, SHA-256 `59fd02527614951b4976fa7e34cce9add05bc1d7d3057e892bbf806cbb0141dc`)
- **Hygiene:** Python AST `zero_float=0`; Odin `float=0 do=0` (`-o:speed -microarch:native`)
- **Custody:** `156/156` donor + `a001`/`a002` files unchanged (`0/0/0`)
- **Gates:** **`10/10 PASS`**
- **Python verification (`n ∈ {8,12,16,24,32,64,128,256}`):** `288/288` committed states verified (`0` rank/even/crys/coeff/point violations).
- **Native 1M+ mutation stress:** **`1,000,000`** cumulative mutations in **`1,205.5 ms`** (`1,530` O(1) cancellations, `0` rank/even/crys/point violations).

## Lifecycle Benchmark Across 8 Mutation Ecologies (`n = 64`, `64` mutations)

| Ecology | Evals/Mut | `C00` Direct (ms) | `C01` Full (ms) | `C02` Periodic (ms) | `M01` Buffer (ms) | `M02` Inc (ms) | `M03` Adaptive (ms) | **Winner** |
| --- | :---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `quiescent` | `1024` | `3.896` | **`1.775`** | `3.277` | `3.365` | `3.164` | `3.175` | **`C01`** |
| `drizzle` | `256` | `1.478` | `0.915` | `0.878` | `0.803` | **`0.769`** | `0.771` | **`M02`** |
| `storm` | `4` | `0.0211` | `0.268` | `0.0371` | `0.0491` | `0.0777` | **`0.0208`** | **`M03`** |
| `oscillation` | `128` | `0.734` | `0.151` | **`0.101`** | `0.101` | `0.101` | `0.102` | **`C02`** |
| `rank_inflation` | `128` | `0.739` | `0.612` | `0.457` | **`0.431`** | `0.436` | `0.437` | **`M01`** |
| `rank_collapse` | `128` | `0.734` | `0.640` | `0.470` | `0.446` | **`0.446`** | `0.454` | **`M02`** |
| `hidden_lowrank` | `128` | `0.734` | `0.272` | `0.228` | `0.199` | `0.183` | **`0.179`** | **`M03`** |
| `adversarial_churn` | `128` | `0.741` | `0.658` | `0.479` | `0.469` | **`0.468`** | `0.470` | **`M02`** |
