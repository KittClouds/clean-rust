# PANTHEON-ALKAHEST-a020-R2 · PLASTIC REGULATION — Results

- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-allostery-a020-r2\allostery_a020_r2.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels
- **`sizeof(Regulator)`:** **`32 B`** (zero-alloc, `#` bounded saturating regret `REGRET_CAP = 4096`)

## 1. Python Causal Crucible (`r2_verify.py`, `LIFETIME-ECONOMICS.csv`)

- **`1,024` dev + `1,024` frozen holdout histories** across `12` hostile habitats (zero habitat-label leakage, strict 8-step causal order, NO shadow-state teleportation).
- **Exact offline DP lower-bound checks:** **`1,024 / 1,024`**, **`0` violations** (`meta_loss ≥ dp_opt` universally).
- **F2 partial feedback:** bounded `1/16` integer exploration (`32` explores).
- **F3 stateful counterfactual obstruction:** verified indistinguishable observation pair requiring opposite optimal actions (`true`).
- **A → B → A continual regulation:** `meta_loss = 64` vs `dp_opt = 12` (honest adaptation lag).

### Frozen Holdout Economics (`LIFETIME-ECONOMICS.csv`)

| Habitat | `meta_loss` | `dp_opt` | `hindsight_best` | `static_a` | `meta_sw` | `phys_sw` |
|---|---:|---:|---:|---:|---:|---:|
| `Paradise` | **`768`** | `222` | `300` | `7,104` | `4` | `37` |
| `Fog` | **`7,556`** | `2,268` | `6,352` | `8,780` | `84` | `114` |
| `Mirage` | **`8,352`** | `3,494` | `7,268` | `8,436` | `66` | `102` |
| `Famine` | **`7,554`** | `2,836` | `6,316` | `8,464` | `75` | `131` |
| `Eclipse` | **`6,376`** | `1,784` | `5,214` | `7,646` | `73` | `103` |
| `Storm` | `8,834` | `6,874` | `8,034` | `8,294` | `38` | `75` |
| `Seasons` | `9,620` | `1,818` | `7,972` | `8,160` | `109` | `168` |
| `DeadSea` | `8,812` | `8,160` | `8,172` | `8,160` | `8` | `106` |

## 2. Native Odin Campaign (`NATIVE-GATE-RECEIPT.json`)

- **Physical decisions:** **`10,240,000`** (`1,024` histories × `10,000` ticks, `276 ms`)
- **Shadow decisions:** **`61,440,000`** (`6` independently stateful regulators `Θ = {2, 4, 8, 16, 32, 64}`)
- **Meta-switches / physical switches:** **`6,747` / `13,122`** (`total_loss = 9,968,436`)
- **R11 real GF(2) blade reaction:** `10,000` checks, **`0` errors**
- **R12 file-backed snapshot persistence (`meta_state.snap`):** `seal/restore = true`, **`corrupt_rejected = true`**
