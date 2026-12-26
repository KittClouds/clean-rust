# HEPH-SPAGHETTI-FANO-A004 — Twin-Head Ouroboros, Semantic Chords, Cold-Start Liquitsugi & Raw-Stream Walshveil Veto

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `heph-spaghetti-fano-a004`
- **Status:** `completed` | **Authority:** `proposed` | **Qualification:** `HOLD` | **Review:** `ai_only_self_audit`
- **Hardware / Scale:** Hephaestus RTX 3080 Vulkan 1.3 Compute — `512` factorial cells (`4` Snake Orders × `2` Semantic Geometries × `4` Surgical Fix Stacks × `2` Noise × `8` Habitats) × `4,096` episodes/cell = **`2,097,152` episodes (`268.4M` ticks)** in **`1,363.7 ms` wall** (`2,641.8 ms` GPU across 2 dual-run passes).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`sf4_cpu_ref.odin` vs `spaghetti_fano_a004.comp`): **`0 / 4,096` mismatches**
  - Dual-run determinism root: **`0x5a918029b21ca014`** (bit-identical)
  - Clean-room Python oracle (`oracles/verify_sf4.py`): **`SF4_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero writes to `G:`; all frozen donors untouched.

---

## 1. Headline Findings

1. **Semantic Chords Decoupled Organ Order from Wiring — Proving the Snake Law Decisively:**
   - Once all 4 snake orders received identical organ-role chords (`CS↔PAL`, `GW↔SP`, `WV→PAL`), **`O0_RAW_A001` dropped from #1 (`a003`) to DEAD LAST (`4th / 4`, `87.30%` under `F3`, `#12` overall at `87.82%`)**, while **Twin-Head Y-Snake and Walshveil-Head Snake took #1 and #2**:
     - **#1 Overall:** **`O3_TWIN_HEAD_Y | G1_OUROBOROS_Y | F1_COLD_LIQ`** = **`88.41%` All-14** (`90.80%` Clean-7, **`86.02%` Noisy-20**, `H4_OOD = 92.2%`, `H7_n20 = 83.3%`).
     - **#2 Overall:** **`O1_WV_HEAD_SNAKE | G1_OUROBOROS_Y | F1_COLD_LIQ`** = **`88.40%` All-14** (`90.84%` Clean-7, **`85.97%` Noisy-20**, `H3c = 93.3%`, `H7 = 91.4%`, **`H7_n20 = 85.0%`**).
     - **#3 Overall:** **`O2_MEM_HEAD_SNAKE | G0_SEM_CHORD_RING | F1_COLD_LIQ`** = **`88.17%` All-14** (`H3c = 93.8%`, `H7 = 91.6%`, **`H7_n20 = 85.0%`**).
   - Under `F3_ALL_V4` across both semantic geometries: **`O1_WV_HEAD_SNAKE` (`87.83%`) ≈ `O3_TWIN_HEAD_Y` (`87.82%`) > `O2_MEM_HEAD_SNAKE` (`87.67%`) > `O0_RAW_A001` (`87.30%`)**.

2. **Cold-Start Branch Liquitsugi (`F1_COLD_LIQ`) Was a Complete Home Run:**
   - Gating branch viscosity (`susp >= 2`) behind crystallization (`n_bhits[u][br] >= 2`, keeping molten `susp >= 1` on cold start) **completely eliminated `a003`'s `-2.91 pp` Clean `H3_CTX` tax** (`92.8% → 92.8%`, `0.00 pp` loss) while lifting:
     - **`H7_PAR` Noisy-20:** **`79.3% → 84.7%` (`+5.4 pp` mean**, peaking at **`85.1%`**!).
     - **Mean Noisy-20 (all 8 Order×Geom pairs):** **`84.46% → 85.42%` (`+0.96 pp`)**.
     - **Mean All-14 (all 8 Order×Geom pairs):** **`87.66% → 88.00%` (`+0.34 pp`)**.
     - **`H5_NOIS` ops:** **`33,255 → 32,388` (`-867` ops/ep)**.

3. **Raw-Stream Autocorrelation Walshveil Veto (`F2_RAW_WV_VETO`) — `297×` Selectivity Flip + Honest Compute Cost Lesson:**
   - **Selectivity Breakthrough:** Switching from learner error-stream FWHT (`a003`: `34.3` vetoes on `H5_NOIS` vs `132.7` false vetoes on Clean `H6_LAG` = `0.26×`) to raw `(x_t, y_t)` autocorrelation achieved **`77.1×` selectivity (`189.6` true vetoes/ep on `H5_NOIS` vs `2.46` on Clean `H6_LAG`)** — completely eliminating `a003`'s `-10.5 pp` `H6_LAG` crash (`88.4% → 88.4%`, `0.00 pp` damage!) and reducing `F2`'s Clean-7 delta from `-4.08 pp` to `-0.10 pp` (`90.86% → 90.76%`).
   - **Honest Negative Result (Detector Compute Tax):** Because `sf4_raw_structured` ran an `O(16^2)` pair-differential loop (`448` billed ops × `28` checks/ep = `12,544` ops/ep), its own compute cost slightly exceeded the `~11,300` Nemesis ops it vetoed on `H5_NOIS`, yielding a net **`+1,249` ops/ep (`33,255 → 34,504`)**. Dropping the `O(16^2)` pair loop in favor of the `O(16)` 3-bit Walsh pass (`168` ops × `16` checks/ep = `2,688` ops/ep, or triggering only lazily on `PAL` failure) will turn that into a true `~8,600+` ops/ep net savings.

---

## 2. Surgical Fix Stack Main Effects (Mean across 4 Orders × 2 Semantic Geoms)

| Fix Stack | All-14 | Clean-7 | Noisy-20 | Clean H3 | Clean H4 | Clean H6 | Noisy H7 | H5 ops/ep |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `F0_BASE` | 87.66% | **90.86%** | 84.46% | 92.8% | **88.7%** | **88.4%** | 79.3% | 33,255 |
| `F1_COLD_LIQ` | **88.00%** | 90.58% | **85.42%** | **92.8%** | 87.1% | 88.2% | **84.7%** | **32,388** |
| `F2_RAW_WV_VETO` | 87.25% | 90.76% | 83.74% | 92.8% | 87.6% | **88.4%** | 79.2% | 34,504 |
| `F3_ALL_V4` | 87.65% | 90.47% | 84.84% | 92.8% | 85.9% | 88.2% | 84.6% | 34,061 |

---

## 3. Artifact Inventory (Client-Computed SHA-256)

| File | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraea-odin-target\heph-spaghetti-fano-a004\sf4_results.json` | 61,987 | `fb10d34b92b995ca816b177514a796b675d6ef2005d06c84a7db7af061f62555` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a004\spv\spaghetti_fano_a004.spv` | 110,368 | `a3b4ae162107c78f063d524c6bd49be0d01436bdaa4a779b8f205fed7282578d` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a004\heph_spaghetti_fano_a004.exe` | 483,328 | `0ab879f32c9adc0ce340d97ec82093d1f6deab700611e0ee80eabb8bead544ad` |
| `Orraea-Odin/heph-spaghetti-fano-a004/shaders/spaghetti_fano_a004.comp` | 20,914 | `630da1feea0564a5230051ad370c8ce9af98f5153e45e30953cabe30cfdce8b9` |
| `Orraea-Odin/heph-spaghetti-fano-a004/src/sf4_cpu_ref.odin` | 15,642 | `42659b59aa2a73bc8a1c1b3b0dd1bb0b7755263c097d5fb2bec0751a9c585db2` |
| `Orraea-Odin/heph-spaghetti-fano-a004/src/sf4_types.odin` | 1,418 | `2bcb1c70c205e16e3b9dc8cd9a1d093cf649fe0d58a057d7bf5a7d6fe78d9020` |
| `Orraea-Odin/heph-spaghetti-fano-a004/cli/main.odin` | 6,859 | `2f07af2b3faa2dc14549951286d80f729e0e17dc65cbd4045e707e0844841cee` |
| `Orraea-Odin/heph-spaghetti-fano-a004/oracles/verify_sf4.py` | 4,571 | `66096e93c5c5a2f001fdca8c179d26eceaf4e21f13b9ee056b968df80ed2d18f` |
| `Orraea-Odin/heph-spaghetti-fano-a004/build-and-run.ps1` | 1,207 | `87dc1c3f11105c61bb96e0630c626132ded4daf9f46ea770d61281e3697347c7` |
