# PANTHEON-ALKAHEST-a004 · AZOTH Results

- **Scientist:** Luz · **Engineer:** Maeris · **Standing:** `proposed` / **`HOLD`** · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-azoth-a004\azoth_a004.exe` (`409088` B, SHA-256 `c6f977bebed6f491001862683ff857febd27e15622f64cb0c673303279b07238`)
- **Hygiene:** Python AST `zero_float=0`; Odin `float=0 do=0` (`-o:speed -microarch:native`)
- **Custody:** `172/172` donor + `a001`–`a003` files unchanged (`0/0/0`)
- **Gates:** **`11/11 PASS`**
- **Python verification (`n ∈ {8,12,16,24,32,64,128,256}`):** **`48/48`** exact (`0` point-eval violations; `n=6` restricted-opt `max_greedy_regret=0`, `max_beam2_regret=0`).
- **Native Odin campaign:** **`16,777,216`** cumulative evaluations (`0` mismatches).
- **Pareto Winners across 32 `(n, family)` cells:** `{'C03_FIXED': 14, 'A01_GREEDY': 4, 'C02_DAG': 8, 'C00': 6}`

## Key Structural Findings
1. **`shared_quad` (structured cubic):** Factored slices (`C03_FIXED` / `A01_GREEDY`) win **8/8 dimensions (`1.86x–3.16x` faster than `C00` scalar)**!
2. **`sparse_cubic` & `lin_x_quad` at multiword `n=128/256`:** Shared monomial DAG (`C02_DAG`) dominates.
3. **`dense_cubic` at `n >= 32`:** Unstructured dense cubics **defeat** both `C03_FIXED` and `A01_GREEDY` (`C00` wins `6/32` cells, up to **`3.53x`** faster than greedy slicing at `n=256`).
