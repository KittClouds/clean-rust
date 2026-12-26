# PANTHEON-ALKAHEST-a020 · ALLOSTERY — Results

- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-allostery-a020\allostery_a020.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Python Mathematical Crucible (`allostery_verify.py`, `PYTHON-VERIFICATION.json`)

| Check | Result |
|---|---:|
| CATBOX crossover `F(X,Z) = 2X² - (D-X-Z)Z` | **`33,153` comparisons, `0` mismatches, `6` ties** |
| Distinct regulatory polynomial families | **`256`** (`0` errors) |
| Uncertain habitat rectangles `[X_lo,X_hi] × [Z_lo,Z_hi]` | **`2,000` rectangles, `0` bound disagreements, `309` abstentions** |
| Evolving histories across `12` hostile habitats | **`1,024`** (`LIFETIME-ECONOMICS.csv`) |
| Pure higher-order coalition families (`orders 3, 4, 6, 8`) | **`128`** |
| Storm habitat (`static < reactive`) | **`true`** (static beats thrashing reactive) |
| DeadSea habitat (`no profitable regulator`) | **`true`** (static beats adaptive overhead) |
| Delayed activation (`cost=30, latency=8, saving=5/tick`) | **Break-even `H* = 14` tie (`70==70`), `H = 15` activate (`70<75`)** |
| Computational inertia (`P(s) ⇒ F(s)=s`) | **`0` false skips** |
| Eclipse rare witness (`x = 63`) | **Unique distinguishing point isolated** |

## 2. Native Odin Campaign (`NATIVE-GATE-RECEIPT.json`)

- **CATBOX native parity:** `33,153` comparisons, **`0` mismatches**.
- **Evolving histories & decisions:** **`1,024` histories**, **`16,777,216` actual regulatory decisions** (`27 ms`).
- **Switching & inhibition events:** **`54,528` switches**, **`872,448` cooldown inhibitions** (`926,976` total).
- **Fault injection (single-byte flip FNV-1a):** **`detected = true`**.
- **Determinism & hygiene:** `float=0`, `do=0`, zero hardware division.
