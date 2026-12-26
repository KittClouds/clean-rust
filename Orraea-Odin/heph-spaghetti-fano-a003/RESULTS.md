# HEPH-SPAGHETTI-FANO-A003 — Snake Order of Operations & Surgical Bottleneck Sweep

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `heph-spaghetti-fano-a003`
- **Status:** `completed` | **Authority:** `proposed` | **Qualification:** `HOLD` | **Review:** `ai_only_self_audit`
- **Hardware / Scale:** Hephaestus RTX 3080 Vulkan 1.3 Compute — `768` factorial cells (`6` Snake Orders × `2` Top Geometries × `4` Surgical Fix Stacks × `2` Noise × `8` Habitats) × `4,096` episodes/cell = **`3,145,728` episodes (`402.7M` ticks)** in **`2,287.6 ms` wall** (`4,471.1 ms` GPU across 2 dual-run passes).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`sf3_cpu_ref.odin` vs `spaghetti_fano_a003.comp`): **`0 / 4,096` mismatches**
  - Dual-run determinism root: **`0x85343acc33065460`** (bit-identical)
  - Clean-room Python oracle (`oracles/verify_sf3.py`): **`SF3_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero writes to `G:`; all frozen donors untouched.

---

## 1. Headline Breakthroughs & New Records

1. **New All-Time All-14 & Noisy-20 Record:**
   - **`O0_RAW_A001 | G0_DUAL_CHORD | F1_BR_LIQ`** reached **`88.58%` All-14** (`90.93%` Clean-7, **`86.22%` Noisy-20**), surpassing `heph-spaghetti-fano-a002`'s record (`87.96%` All-14 / `85.05%` Noisy-20) by **`+0.62 pp` All-14** and **`+1.17 pp` Noisy-20** (`H4=91.4%`, `H6=90.1%`, `H7=90.6%`, `H7_n20=82.7%`).
   - **New Clean-7 Record:** **`O1_PAL_HEAD | G0_DUAL_CHORD | F0_BASE`** hit **`91.62%` Clean-7** (`88.29%` All-14), and **`O0_RAW_A001 | G0_DUAL_CHORD | F0_BASE`** hit **`91.57%` Clean-7** (`88.55%` All-14) — proving that Gauss–Seidel sequential execution + the `1↔6` `CS↔PAL` dual-chord bridge alone adds **`+0.59 pp`** over `a002`'s `87.96%`.

2. **User's Snake Hypothesis (`O2_WV_HEAD_MEM_TAIL` = `[WV, CS, SP, PW, PAL, PR, GW]`) Confirmed:**
   - **Directional Snake (`G1_FDBK_CHAIN`, 8 wires):** Under `F0_BASE`, **`O2_WV_HEAD_MEM_TAIL` is #1 of all 6 orders** at **`87.70%` All-14** (`84.62%` Noisy-20, **`H4=92.2%`**), beating its exact reverse `O3_MEM_HEAD_WV_TAIL` (`87.56%`, `H4=83.8%`, **`+8.4 pp` on `H4_OOD`**) and beating `O0_RAW_A001` (`87.44%`).
   - **Downstream Signal Propagation (`F2_WV_BCAST` & `F3_ALL_SURG`):** When Walshveil actively broadcasts downstream along the snake, **`O2_WV_HEAD_MEM_TAIL` is #1 across `F3_ALL_SURG`** (`82.14%` mean All-14 vs `O3_MEM_HEAD_WV_TAIL` `81.12%` [`+1.02 pp`] and `O0_RAW_A001` `79.09%` [`+3.05 pp`]), and #1 on `G1_FDBK_CHAIN` under both `F2` (`84.45%` vs `O3 83.65%`) and `F3` (`80.86%` vs `O3 78.14%`, `+2.72 pp`), while cutting `H5_NOIS` ops to `27,607` vs `30,303` (`-2,696` ops/ep).
   - **Chord Alignment Interaction (`G0_DUAL_CHORD`):** On `G0_DUAL_CHORD`, `O0_RAW_A001` (`[GW, CS, PW, SP, PR, WV, PAL]`) wins (`88.58%`) because fixed chord `1↔6` directly binds `Chronospindle (1) ↔ Palindromia (6)` and `0↔3` binds `Glasswing (0) ↔ Spectre (3)`. Even on `G0_DUAL_CHORD | F0_BASE`, `O2_WV_HEAD_MEM_TAIL` (`87.90%`) still outperforms its exact reverse `O3_MEM_HEAD_WV_TAIL` (`87.29%`, `+0.61 pp`).

3. **Surgical Fix A (`F1_BR_LIQ` — Per-Branch Liquitsugi + Same-Branch Window Scoring) Crushed the Noisy Contextual Cliff:**
   - **`H7_PAR` Noisy-20:** jumped **`78.29% → 82.77%` (`+4.48 pp` mean across all 12 Order×Geom pairs)**, cutting noisy switches in half (`158.9 → 78.3` switches/ep), peaking at **`84.7%`** (`O3 | G1 | F1`) and **`84.3%`** (`O1 | G0 | F1`).
   - **`H3_CTX` Noisy-20:** jumped **`82.8% → 86.8%` (`+4.0 pp` mean)**, cutting noisy switches `129.6 → 71.2` switches/ep.
   - Mean Noisy-20 rose `84.42% → 84.85%` (`+0.43 pp`, peaking at `86.22%`) and `H5_NOIS` ops fell `-1,888` (`33,331 → 31,443`).

---

## 2. Honest Negative Result — Why `F2_WV_BCAST` Regressed (`-4.08 pp`)

- **Measured Regression:** `F2_WV_BCAST` dropped mean All-14 from **`87.61% → 83.53%` (`-4.08 pp`)**, and `F3_ALL_SURG` dropped to **`80.40%`**.
- **Exact Mechanistic Root Cause:**
  - `F2_WV_BCAST` computed its 16-pt FWHT noise veto on the **learner's own binary hit/miss error stream** (`+1/-1`).
  - On Clean `H6_LAG` and Clean `H4_OOD`, a temporary lag shift or OOD law change causes the learner's error stream to look spectrally flat — triggering **`132.7` false vetoes/ep on Clean `H6_LAG`** (dropping `H6_LAG` `88.6% → 78.1%`) and **`60.5` false vetoes/ep on Clean `H4_OOD`** (dropping `H4_OOD` `88.2% → 77.1%`), MORE vetoes than on actual `H5_NOIS` (`34.3` vetoes/ep)!
  - Those false vetoes froze `Palindromia` and `Chronospindle` right when they needed to synthesize the new law or lock the new lag.
- **Actionable Design Rule for v4:** Never compute a Walshveil noise veto on the learner's own error stream; compute it on the **raw target/input autocorrelation (`y_t` vs `y_{t-k}`)** so transient learner mismatch during `H4_OOD` / `H6_LAG` cannot masquerade as white noise.

---

## 3. Top 10 Configurations Overall

| Rank | Snake Order | Geometry | Fix Stack | All-14 | Clean-7 | Noisy-20 | H4 | H6 | H7 (n20) | H5 ops/ep |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | `O0_RAW_A001` | `G0_DUAL_CHORD` | `F1_BR_LIQ` | **88.58%** | 90.93% | **86.22%** | 91.4% | 90.1% | 90.6% (82.7%) | 32,064 |
| 2 | `O0_RAW_A001` | `G0_DUAL_CHORD` | `F0_BASE` | 88.55% | 91.57% | 85.52% | 91.6% | 90.2% | 91.5% (79.1%) | 33,518 |
| 3 | `O1_PAL_HEAD` | `G0_DUAL_CHORD` | `F0_BASE` | 88.29% | **91.62%** | 84.97% | 90.7% | 90.2% | 91.3% (79.7%) | 33,100 |
| 4 | `O1_PAL_HEAD` | `G0_DUAL_CHORD` | `F1_BR_LIQ` | 88.01% | 90.57% | 85.45% | 86.3% | 89.9% | 91.1% (**84.3%**) | 30,723 |
| 5 | `O5_TWIN_CHORD_OPT` | `G0_DUAL_CHORD` | `F0_BASE` | 87.96% | 91.09% | 84.82% | 91.3% | 90.2% | 88.5% (76.6%) | 33,500 |
| 6 | `O5_TWIN_CHORD_OPT` | `G0_DUAL_CHORD` | `F1_BR_LIQ` | 87.94% | 90.44% | 85.44% | 90.9% | 90.2% | 88.1% (80.9%) | 32,144 |
| 7 | `O2_WV_HEAD_MEM_TAIL` | `G0_DUAL_CHORD` | `F0_BASE` | 87.90% | 90.97% | 84.84% | 85.7% | 89.7% | 90.9% (79.4%) | 32,922 |
| 8 | `O2_WV_HEAD_MEM_TAIL` | `G1_FDBK_CHAIN` | `F0_BASE` | 87.70% | 90.79% | 84.62% | **92.2%** | 86.4% | 89.0% (77.5%) | 33,001 |
| 9 | `O3_MEM_HEAD_WV_TAIL` | `G1_FDBK_CHAIN` | `F0_BASE` | 87.56% | 90.80% | 84.31% | 83.8% | 88.5% | 92.6% (79.8%) | 33,714 |
| 10 | `O2_WV_HEAD_MEM_TAIL` | `G0_DUAL_CHORD` | `F1_BR_LIQ` | 87.54% | 89.69% | 85.39% | 79.5% | 89.3% | 90.7% (84.1%) | 30,456 |

---

## 4. Artifact Inventory (Client-Computed SHA-256)

| File | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraea-odin-target\heph-spaghetti-fano-a003\sf3_results.json` | 93,285 | `6326bac126eec9ee7f523c4cf9c9afbc1b256d63ed0bfdedc11c6bd0d288a41f` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a003\spv\spaghetti_fano_a003.spv` | 107,972 | `9d7f2a0015855ad099471c997f60da1c40e07edc982ba468d7cbfcb7c9190b8b` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a003\heph_spaghetti_fano_a003.exe` | 481,792 | `71a620588ee6a40d71364e16702935da0b58264db0d3bf3016b6f7242f5eecf5` |
| `Orraea-Odin/heph-spaghetti-fano-a003/shaders/spaghetti_fano_a003.comp` | 19,428 | `3162437c1ce41a71f5d82a8bb227ae41fe1d0dc3069141aad7fd6d9ab097369f` |
| `Orraea-Odin/heph-spaghetti-fano-a003/src/sf3_cpu_ref.odin` | 16,925 | `e2431a392ee4b6134a3f09cc59355a8ae4e897d2d41ac48211624db91709e73d` |
| `Orraea-Odin/heph-spaghetti-fano-a003/src/sf3_types.odin` | 2,019 | `454d71436edaef0c914a69d86e72223b92d75e245075bad5f6ba01780b5f2bb3` |
| `Orraea-Odin/heph-spaghetti-fano-a003/cli/main.odin` | 6,783 | `b5aa7a97d0a5583a3654815e947f2bc24a2a9fa3a3c2140c77d35d3279436925` |
| `Orraea-Odin/heph-spaghetti-fano-a003/oracles/verify_sf3.py` | 2,975 | `d4b32c8c93baee6c4953aabe43378c185905ca05c3f1974ea8dd80c35e66112f` |
| `Orraea-Odin/heph-spaghetti-fano-a003/build-and-run.ps1` | 1,207 | `d72cb929a4365801f857a56b65af28842fd97a4fff3f00211504c47981b071e9` |
