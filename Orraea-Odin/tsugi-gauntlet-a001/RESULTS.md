# TSUGI-GAUNTLET-A001 · Grand Gauntlet (Solos, Top/Bottom Swaps & Perpendicular Composition)

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `tsugi-gauntlet-a001`
- **Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)
- **Predecessors (untouched):** `quantsugi-a003`, `liquitsugi-a003`, `tubulina`, `tubulina-v2`, `heph-spaghetti-fano-a006`, `thinking-eye-a001`, `pal-mem-stack-a001`
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`tg_gpu_cpu_ref.odin` vs `tsugi_gauntlet_a001.comp`): **`0 / 4,096` mismatches**
  - Dual-pass determinism root: **`0x2724762544c0460b`** (`determinism_ok = true`, `660.7 ms` GPU, `786,432` episodes/pass = `100.6M` ticks)
  - Clean-room Python 3 oracle (`oracles/verify_tg1.py`): **`TSUGI_GAUNTLET_A001_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero free untouched backup copies in Part A.

---

## 1. Part A — Live-Donor Native Odin Armor Gauntlet (`17` Configs × `8` Regimes × `8` Trials, `1,694 ms`)

*Every attack hits the exact same physical coordinates across ALL active layers simultaneously (zero free untouched backups).*

| Config | Total (`/64`) | `R1` `1-flip×8` | `R2` `56b Cell` | `R3` `20×20` | `R4` `21×21` | `R5` `23×23` Wall | `R6` Wt-5 Forgery | `R7` Apocalypse | `R7` Edits (`/32`) | `R7` False Melts | Silent Bad |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `C00_PLAIN_UNPROTECTED` | `8` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `56` |
| `C01_TUBULINA_SERIAL_ONLY` | `16` | **`8`** | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | **`0`** |
| **`C02_TUBULINA_PERP_ONLY`** | **`32`** | **`8`** | **`8`** | `0` | `0` | `0` | **`8`** | `0` | `0` | `0` | **`0`** |
| `C03_QUANTSUGI_A003_ONLY` | `37` | **`8`** | **`8`** | **`8`** | `5` | `0` | `0` *(8/8 refused)* | `0` | `0` | `0` | `8` *(R7 edit loss)* |
| `C04_LIQUITSUGI_A003_ONLY` | `8` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | **`0`** |
| `C05_PALINDROMIA_ONLY` | `8` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `0` | **`0`** |
| `C06_TUB_ON_QK3` / `C07_QK3_ON_TUB` | `37` | **`8`** | **`8`** | **`8`** | `5` | `0` | `0` | `0` | `0` | `0` | `8` *(R7 edit loss)* |
| `C08_TUB_ON_LK3` / `C09_LK3_ON_TUB` | `32` | **`8`** | **`8`** | `0` | `0` | `0` | **`8`** | `0` | `0` | `0` | **`0`** |
| `C10_QK3_ON_LK3` *(static top)* | `37` | **`8`** | **`8`** | **`8`** | `5` | `0` | `0` | `0` | `0` | `0` | `8` *(R7 edit loss)* |
| **`C11_LK3_ON_QK3`** *(LK3 top)* | **`45`** | **`8`** | **`8`** | **`8`** | `5` | `0` | `0` | **`8`** | **`32`** | **`0`** | **`0`** |
| `C12_PAL_ON_TSUGI_A003` *(PAL top)* | `24` | **`8`** | **`8`** | `0` | `0` | `0` | `0` | `0` | `0` | `0` | `8` *(R7 edit loss)* |
| **`C13_TSUGI_A003_ON_PAL`** *(Tsugi top)* | **`45`** | **`8`** | **`8`** | **`8`** | `5` | `0` | `0` | **`8`** | **`32`** | **`0`** | **`0`** |
| **`C14_PERP_QK3_X_TUB`** | **`45`** | **`8`** | **`8`** | **`8`** | `5` | `0` | **`8`** | `0` | `0` | `0` | `8` *(R7 edit loss)* |
| **`C15_PERP_QK3_0_X_90_TURBO`** | **`45`** | **`8`** | **`8`** | **`8`** | `5` | **`8`** | `0` | `0` | `0` | `0` | `8` *(R7 edit loss)* |
| **`C16_PERP_3D_HYPERCUBE`** | **`61 / 64`** | **`8`** | **`8`** | **`8`** | `5` | **`8`** | **`8`** | **`8`** | **`32 / 32`** | **`0`** | **`0`** |

### Key Part A Findings
1. **Perpendicular Tubulina (`C02`) doubles Serial Tubulina (`C01`) AND recovers Weight-5 Forgeries (`8/8`):** Transposing the `56` cell bits across `112` orthogonal `tb2.Log` cylinders turns a full `56`-bit cell wipeout AND a `5`-byte `[7,3,5]` legal codeword forgery into `<= 1` bit flip per cylinder — letting `tb2.log_repair` literally **recover** what `[7,3,5]` MDS alone can only detect.
2. **Perpendicular `0° ⟂ 90°` Turbo (`C15`, `C16`) shatters the `22×22`/`23×23` Singleton Wall (`8/8`):** Cross-feeding only recovered RGB channels (`m = 0,1,2`) between `0°` and `90°`-rotated Fano planes recovers **`529 / 1,024` (`51.7%`)** simultaneous canvas erasures even when BOTH planes suffer the exact same `23×23` wipeout.
3. **Top-vs-Bottom Stack Order is strongly non-commutative:**
   - `PAL_ON_TSUGI` (`24/64`, `R3 = 0/8`) vs `TSUGI_ON_PAL` (`45/64`, `R3 = 8/8`, `R7 = 8/8`): Feistel diffusion on top avalanches localized patches into global chaos before MDS sees them.
   - `QK3_ON_LK3` (`37/64`, `0/32` edits) vs `LK3_ON_QK3` (`45/64`, `32/32` edits, `0` false melts): Temporal plasticity (`LK3`) MUST sit above static origin seals (`QK3`, `TUB`, `PAL`).

---

## 2. Part B — Hephaestus RTX 3080 Vulkan Creature & Transport Rematch (`786,432` Episodes/Pass)

| Rank | Config | All-14 | Clean-7 | Noisy-20 | `H0c` | `H1n` | `H4c` | `H6c` | `H7n` | `H5` Ops | Hops |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **1** | **`K10_PERP_TUB_X_AXON`** | **`88.28%`** | **`90.49%`** | **`86.07%`** | `97.0%` | `85.2%` | `72.5%` | **`93.6%`** | **`87.5%`** | `30,058` | `1,920` |
| **2** | `K06_TUBULINA_ONLY_RING` | `87.71%` | `89.62%` | `85.80%` | `97.0%` | `86.7%` | `72.9%` | `93.4%` | `85.3%` | `30,959` | `1,792` |
| **2** | `K05_SWAP_ECHO_ON_LK3` | `87.71%` | `89.71%` | `85.71%` | `97.0%` | **`87.1%`** | `72.6%` | `93.1%` | `85.2%` | `31,080` | `1,920` |
| **4** | `K04_SWAP_LK3_ON_ECHO` | `87.68%` | `89.67%` | `85.70%` | `97.0%` | `86.8%` | `72.6%` | `93.2%` | `85.2%` | `31,080` | `1,920` |
| **5** | `K03_CRYSTAL_SERPENT_A003` | `87.66%` | `89.63%` | `85.69%` | `97.0%` | `86.6%` | `72.6%` | `93.2%` | `85.2%` | `31,080` | `1,920` |
| **6** | `K08_SWAP_TUB_ON_AXON` | `87.61%` | `89.46%` | `85.76%` | `97.0%` | `86.6%` | `72.7%` | `93.0%` | `85.6%` | `31,117` | `1,472` |
| **7** | `K11_PERP_BINOCULAR_EYE_A003` | `87.50%` | `89.63%` | `85.37%` | `97.0%` | `86.6%` | **`74.7%`** | **`93.6%`** | `81.1%` | **`27,858`** | `1,792` |
| **8** | `K02_STORM_SERPENT_A003` | `87.40%` | `89.42%` | `85.38%` | `97.0%` | `86.1%` | `72.6%` | `93.2%` | `83.6%` | `36,202` | `1,920` |
| **9** | *Frozen `K01_CRYSTAL_SERPENT_A002`* | `87.32%` | `89.61%` | `85.03%` | `97.0%` | `86.6%` | `72.3%` | `93.2%` | `82.7%` | `31,315` | `1,920` |
| **10** | *Frozen `K00_STORM_SERPENT_A002`* | `87.30%` | `89.46%` | `85.15%` | `97.0%` | `86.3%` | `72.2%` | `93.2%` | `83.1%` | `36,336` | `1,920` |
| **11** | `K09_SWAP_AXON_ON_TUB` | `87.14%` | `89.12%` | `85.17%` | `97.0%` | `86.6%` | `72.4%` | `90.4%` | `85.2%` | `30,989` | `1,920` |
| **12** | **`K07_AXON_ONLY_CHORDS`** | **`83.79%`** | `84.89%` | `82.70%` | `97.0%` | `86.9%` | `72.6%` | `89.9%` | `73.8%` | `31,880` | `896` |

## 3. Artifact Hashes (Client-Computed SHA-256)

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `Orraea-Odin/tsugi-gauntlet-a001/src/tg_armor_gauntlet.odin` | 28,805 | `d386091fa91f3686ea456d0f9e885a75abca3b02707434665aaa01ea58f5db79` |
| `Orraea-Odin/tsugi-gauntlet-a001/src/tg_types.odin` | 1,501 | `4092fb358705a8974e85c6341dabec94bc9061d19106200d8be4d00dac3376dc` |
| `Orraea-Odin/tsugi-gauntlet-a001/src/tg_gpu_cpu_ref.odin` | 21,797 | `40d3aa172e97ca17750d2a1f85091f35898d02396b2a0ecc3e19eb79acd19f17` |
| `Orraea-Odin/tsugi-gauntlet-a001/shaders/tsugi_gauntlet_a001.comp` | 26,279 | `579e2656a8671c24fedd40dbd6dcca8a78eaf76e9cf259d09f5fd2790d332b87` |
| `Orraea-Odin/tsugi-gauntlet-a001/cli/main.odin` | 10,564 | `19d534a02b2a6e3851e1f4c3c2253a74483be823211b58043afcab30c1472a4c` |
| `Orraea-Odin/tsugi-gauntlet-a001/oracles/verify_tg1.py` | 2,913 | `3f8b2399c9a3ca0e04627b7d0022f8de3322dbffee909b8c6aaaaff7c6c0f0f5` |
| `Orraea-Odin/tsugi-gauntlet-a001/build_and_run.ps1` | 1,540 | `79bb8c1ed6bf16a3b05d8a12b83d54816544671000c162970f4d4324e005e0f4` |
| `C:\orraea-odin-target\tsugi-gauntlet-a001\tg1_results.json` | 40,117 | `b0ea7db303fd27e4046a12d4568148bfcbe85369d49ec0cde76884cba2d54055` |
| `C:\orraea-odin-target\tsugi-gauntlet-a001\spv\tsugi_gauntlet_a001.spv` | 104,872 | `6f998e5f953f0b316c941c5fed9ad3a83dd71bf2281675dd0e4fb5879bfa03a0` |
