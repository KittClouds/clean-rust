# PANTHEON-ALKAHEST-a011 · HOMEOSTASIS — Mathematical Witness

1. **Cyclic stride coverage law:** Reachable set size for `idx_k = (k·s) mod N` is `N / gcd(N, s)`.
   - `C03` (`N=1024, s=32`): `1024 / gcd(1024, 32) = 32` (`3.125%`).
   - `H01` (`N=1024, s=37`): `1024 / gcd(1024, 37) = 1024` (`100.0%`).
2. **Two-resource separation (`OFFLINE-OPTIMUM-WITNESSES.json`, `mem_cap=512, build_cap=80`):**
   - Memory-only optimum violates `build_cap` (causes construction starvation).
   - Construction-only optimum violates `mem_cap` (causes memory overcommit).
   - Exact dual-resource optimum achieves `benefit = 200` satisfying both caps simultaneously.
3. **Oscillation & deadband (`OSCILLATION-ATLAS.csv`):**
   - `undamped` (`±6`): **`99` direction flips**.
   - `damped` (`±1`): **`0` direction flips**.
   - `deadband` (`|err| > 1`, `±1`): **`0` direction flips**.
4. **Shared dependency pressure (`SHARED-DEPENDENCY-LEDGER.csv`):**
   - Low mutation favors `UNCONDITIONAL_SHARED` (`1,584` vs `4,106`).
   - High mutation favors `SELECTIVE_SHARED` (`4,560`) over both `INDEPENDENT` (`5,096`) and `UNCONDITIONAL_SHARED` (`6,336`).
