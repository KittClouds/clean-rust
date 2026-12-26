# HEPH-MYCELIUM-SPAGHETTI-A001 · Results Receipt
## Sparse 0–2 Wire Mahoraga Champions Nested Inside Living `7×7` `PHYSIS` Mycelium

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `heph-mycelium-spaghetti-a001` (strictly standalone under `Orraea-Odin/heph-mycelium-spaghetti-a001/`; `heph-spaghetti-fano-a006` and all prior/frozen tiles untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Scale:** `20` arms (`2` Champions [`C0_CRYSTAL`, `C1_STORM`] × `10` wiring/mycelium architectures) × `8` habitats × `2` noise levels × `256` seeds = **`81,920` episodes (`10.486M` ticks/pass; `20.97M` ticks across 2 determinism passes)**  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `elapsed=17,709.71 ms`, `neg_clamps=0`, `det_ok=true`, `origin_root=0x11043e53fc12ca16`, `H5=11.8%–12.2%` (zero oracle leakage), `HMS1_ORACLE_OK=True`

---

## 1. Full 20-Arm Results Table

| Config | Architecture | All-14 | Clean-7 | Noisy-20 | `H3` | `H6` | `H7n` | `H5` | Wire/ep | Myc/ep | Carve |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `C0_CRYSTAL` | `A0_OUROBOROS_15W` | **89.69%** | 92.12% | 87.26% | 93.6% | 90.8% | 90.0% | 12.1% | 1,920 | 0.0 | 0 |
| `C0_CRYSTAL` | `A1_ISOLATED_0W` | 79.06% | 80.20% | 77.91% | 71.2% | 82.9% | 55.8% | 11.9% | 0 | 0.0 | 0 |
| `C0_CRYSTAL` | `A4_0W_FROZEN_GEL` | 79.06% | 80.20% | 77.91% | 71.2% | 82.9% | 55.8% | 11.9% | 0 | 0.0 | 0 |
| `C0_CRYSTAL` | `A2_SPARSE_1W_ONLY` | 84.02% | 85.81% | 82.23% | 92.0% | 82.9% | 72.0% | 11.9% | 128 | 0.0 | 0 |
| `C0_CRYSTAL` | `A3_SPARSE_2W_ONLY` | 85.18% | 86.97% | 83.40% | 91.9% | 88.3% | 72.2% | 12.0% | 256 | 0.0 | 0 |
| `C0_CRYSTAL` | **`A5_0W_PURE_MYCELIUM`** | **82.15%** | 83.16% | 81.14% | 91.0% | 79.9% | 62.8% | 11.9% | 0 | 65.7 | 7,435 |
| `C0_CRYSTAL` | **`A6_1W_PLUS_MYCELIUM`** | **86.36%** | 88.10% | 84.62% | 92.8% | 79.9% | 84.4% | 12.0% | 128 | 50.0 | 7,414 |
| `C0_CRYSTAL` | **`A7_2W_PLUS_MYCELIUM`** | **87.26%** | 89.06% | 85.46% | 92.8% | 85.8% | 84.8% | 12.0% | 256 | 31.3 | 7,344 |
| `C0_CRYSTAL` | **`A8_RAND_1W_SPAG_MYC`** | **85.18%** | 86.80% | 83.56% | 91.7% | 81.3% | 76.8% | 12.1% | 128 | 48.9 | 7,415 |
| `C0_CRYSTAL` | **`A9_RAND_2W_SPAG_MYC`** | **85.54%** | 87.22% | 83.86% | 91.8% | 81.8% | 77.7% | 11.8% | 256 | 44.8 | 7,403 |
| `C1_STORM` | `A0_OUROBOROS_15W` | **89.67%** | 91.71% | 87.63% | 93.3% | 89.8% | 90.3% | 12.2% | 1,920 | 0.0 | 0 |
| `C1_STORM` | `A1_ISOLATED_0W` | 78.44% | 79.01% | 77.87% | 68.2% | 81.0% | 56.4% | 12.0% | 0 | 0.0 | 0 |
| `C1_STORM` | `A4_0W_FROZEN_GEL` | 78.44% | 79.01% | 77.87% | 68.2% | 81.0% | 56.4% | 12.0% | 0 | 0.0 | 0 |
| `C1_STORM` | `A2_SPARSE_1W_ONLY` | 83.15% | 83.84% | 82.46% | 91.7% | 81.0% | 73.0% | 12.0% | 128 | 0.0 | 0 |
| `C1_STORM` | `A3_SPARSE_2W_ONLY` | 84.37% | 85.09% | 83.65% | 91.7% | 86.7% | 73.4% | 12.1% | 256 | 0.0 | 0 |
| `C1_STORM` | **`A5_0W_PURE_MYCELIUM`** | **84.77%** | 86.20% | 83.35% | 90.5% | 77.0% | 78.7% | 12.0% | 0 | 56.3 | 7,459 |
| `C1_STORM` | **`A6_1W_PLUS_MYCELIUM`** | **85.88%** | 87.02% | 84.75% | 92.7% | 77.0% | 86.4% | 12.0% | 128 | 47.4 | 7,427 |
| `C1_STORM` | **`A7_2W_PLUS_MYCELIUM`** | **86.89%** | 88.22% | 85.57% | 92.7% | 84.1% | 86.5% | 12.1% | 256 | 35.1 | 7,434 |
| `C1_STORM` | **`A8_RAND_1W_SPAG_MYC`** | **85.08%** | 86.35% | 83.80% | 91.7% | 79.2% | 78.5% | 12.1% | 128 | 51.1 | 7,463 |
| `C1_STORM` | **`A9_RAND_2W_SPAG_MYC`** | **85.52%** | 86.82% | 84.22% | 91.8% | 80.2% | 79.7% | 12.1% | 256 | 45.7 | 7,447 |

---

## 2. Headline Findings

1. **Zero-Wire Pure Mycelium Beats Curated 2-Wire Direct Wiring on `C1_STORM`:** With `0` direct wires and all 7 organs separated by `3–6` gel hops, `A5_0W_PURE_MYCELIUM` jumped **`+6.33 pp`** over frozen/isolated (`78.44% → 84.77%`), beating hand-curated 2-wire `A3_SPARSE_2W_ONLY` (`84.37%`) by **`+0.40 pp`** (`H3: 68.2% → 90.5%`, `H7n: 56.4% → 78.7%`). Frozen cold gel `A4` matched `A1` identically (`0.0` deliveries, `0` carving).
2. **1–2 Sparse Wires + Living Mycelium Recover ~76–77% of the Full 15-Wire `OUROBOROS_Y` Gap:** `A7_2W_PLUS_MYCELIUM` reached **`87.26%` (Crystal)** and **`86.89%` (Storm)** — within `2.43–2.78 pp` of the 15-wire champion using **86.7% fewer direct wires** (`2` vs `15`), with `H7n` jumping `+12.6 / +13.1 pp` over `A3_SPARSE_2W_ONLY`.
3. **Random 1–2 Wire Spaghetti + Random Island Placement Nested in Mycelium Beats Hand-Curated 2-Wire Direct Wiring:** `A8_RAND_1W_SPAG_MYC` (`85.18% / 85.08%`) tied/beat `A3_SPARSE_2W_ONLY` with just `1` random wire, and `A9_RAND_2W_SPAG_MYC` (`85.54% / 85.52%`) beat `A3` by **`+0.36 / +1.15 pp`**!

---

## 3. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/heph-mycelium-spaghetti-a001/src/hms1_mycelium_spaghetti.odin` | `23,756` | `439655d86446d136e3f9f846a1093e33b5cfc1f8c08bd7e2d2bd881d9d22fc15` |
| `Orraea-Odin/heph-mycelium-spaghetti-a001/cli/main.odin` | `2,943` | `9b26edead2bd777fc6574271c02b6998686f159bd3e0ea0a837116589c2e38e0` |
| `Orraea-Odin/heph-mycelium-spaghetti-a001/oracles/verify_hms1.py` | `2,036` | `0a5f905c7238004ad623464a73540f3d8866972a1da58bb728e5b4fc1586499f` |
| `Orraea-Odin/heph-mycelium-spaghetti-a001/build_and_run.ps1` | `1,442` | `40d4f917894832f1f775614fa67d01c4268e08246ccd5c51b4df10e809f6ee0b` |
| `C:/orraea-odin-target/heph-mycelium-spaghetti-a001/hms1_results.json` | `4,905` | `3aa89adf4dbbb912d98e79d63e8c276b0440736b689b4fe04f49fac4eb0e9134` |
