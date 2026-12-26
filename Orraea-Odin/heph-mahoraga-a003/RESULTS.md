# `HEPH-MAHORAGA-A003` (Tile #106) · Four Theoretical Laws 2^4 GPU Crucible

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-mahoraga-a003`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Scale & Hardware:** `2^4 = 16` law combos × `2` cores × `2` noise × `8` habitats (`H0..H7`) = **`512` cells × `4,096` episodes = `2,097,152` episodes (`268.4M` ticks)** in **`364.9 ms`** wall (`626.2 ms` GPU across 2 full runs) on `NVIDIA GeForce RTX 3080`.
- **Verification:** `STATIC_SCAN 0/0/0/0` · `0` `shock` references · `1/1` Odin test (`1.40 ms`, `0` leaks) · **`0 / 4,096` GPU↔CPU parity mismatches** · **`0` Vulkan validation errors** · dual-run bit-exact `final_receipt_root = 0xe64013d70740983a` · live **`CBWA v2.5` (`0x00020500`) verified `true`** · **`MAHORAGA_A003_ORACLE_OK=True`**.

## 1. Exact 4-Law Main Effects

| Law | Mechanism | Measured Main Effect |
| --- | --- | --- |
| **L1 · Two-Speed Lazy Walshveil** | Fast Lane (1-tick blind echo only) vs Slow Lane (lazy 16-pt FWHT on burst >= 3) | **`+8.22 pp`** across All-14 (eliminates `a002` `C4` double-damping!) |
| **L2 · Prequential Proposer Airlock** | 1-slot `PROVISIONAL` shadow register requiring 2 out-of-sample wins before promotion | **`+5.70 pp`** on noisy Nemesis + cuts `H5` thrash **`3.68×`** (`89.67 → 24.36`) |
| **L3 · Event-Triggered Shadow Forking** | Single timeline when calm; forks 4 shadow lags `{0,1,2,4}` on mismatch burst | **`+39.01 pp`** on `H6_VARIABLE_LAG_SHIFT` (`49.7% → 91.3%`) & reduces ops (`3,135 → 2,490`) |
| **L4 · Obstruction Quotient Refinement** | Auto-selects observable partition `{ctx3, x>=8, t&1}` + reversible 4-tick fusion | **`+50.19 pp`** on `H7_HIDDEN_PARITY_SPLIT` (`~40.5% → 90.7%`) |

## 2. Top Configurations (All-14 = 7 Non-Noise Habitats × Clean/Noisy20)

| Core | Laws (`L1 L2 L3 L4`) | All-14 | Clean-7 | Noisy-7 | All-10 (`H0..H4`) | `H4` | `H6` | `H7` | True Ops/ep | `H5` Thrash |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **`CW+NEM64`** | **`1 1 1 1` (ALL 4 LAWS)** | **`85.96%`** | `89.57%` | **`82.34%`** | `85.59%` | `77.1%` | **`91.3%`** | **`90.7%`** | `2,490.3` | **`24.36`** |
| `CW+NEM64` | `1 0 1 1` | `85.63%` | **`89.94%`** | `81.31%` | `85.63%` | `80.9%` | `91.3%` | `90.1%` | `2,520.3` | `89.67` |
| `CW15` | `1 0 1 1` | `85.60%` | `89.08%` | `82.12%` | `85.11%` | `73.5%` | `91.3%` | `90.7%` | `2,000.8` | `40.02` |
| `CW+NEM64` | `1 1 0 1` | `81.06%` | `84.14%` | `77.97%` | **`86.31%`** | `79.3%` | `49.7%` | `91.1%` | `3,135.5` | `21.25` |

**Honest Tradeoff:** Under `L2` airlock on clean `H4`, the 2-tick out-of-sample promotion latency trims clean `H4` slightly (`80.9% → 77.1%`), in exchange for `+5.70 pp` noisy resilience and `3.68×` lower pure-noise thrashing.
