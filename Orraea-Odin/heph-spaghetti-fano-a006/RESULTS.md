# HEPH-SPAGHETTI-FANO-A006 — Grand Finale: Extrapolated Optimal Configs × Geometry × Pair-Coupling

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `heph-spaghetti-fano-a006`
- **Status:** `completed` | **Authority:** `proposed` | **Qualification:** `HOLD` | **Review:** `ai_only_self_audit`
- **Hardware / Scale:** Hephaestus RTX 3080 Vulkan 1.3 Compute — `512` factorial cells (`4` Extrapolated Configs × `4` Geometries × `2` Pair-Coupling Modes × `2` Noise × `8` Habitats) × `4,096` episodes/cell = **`2,097,152` episodes (`268.4M` ticks)** in **`1,811.7 ms` wall** (`3,433.4 ms` GPU across 2 dual-run passes).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`sf6_cpu_ref.odin` vs `spaghetti_fano_a006.comp`): **`0 / 4,096` mismatches**
  - Dual-run determinism root: **`0xd895a19a1803997e`** (bit-identical)
  - Clean-room Python oracle (`oracles/verify_sf6.py`): **`SF6_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero writes to `G:`; all frozen donors untouched.

---

## 1. Definitive Answers to the Grand-Finale Questions

1. **Does optimal geometry change once the organs are optimal? — NO! `G0_OUROBOROS_Y` won `4 / 4` configs unanimously:**
   - **Geometry Ranking (invariant across all 4 optimal configs):**
     1. **`G0_OUROBOROS_Y`** (`88.81%` mean All-14, `1,920` hops) — **#1 on every single config (`+2.34` to `+3.33 pp` over worst!)**
     2. **`G1_SEM_CHORD_RING`** (`88.36%`, `2,176` hops) — #2
     3. **`G3_FANO_BI28`** (`87.82%`, `5,376` hops = `2.8×` traffic) — #3 *(notable specialist peak: **`92.0%` Clean `H6_LAG`**, within `1.1 pp` of the causal ceiling!)*
     4. **`G2_STAR_TWIN_HUB`** (`86.77%`, `1,536` hops) — **dead last (`-2.04 pp`)** — a complete reversal from `a001` where Star Hub won on weak organs. Once organs are strong heterogeneous twins, funneling all traffic through a single hub chokes them!

2. **What does explicit Pair-Coupling (`P1_COUPLED_PAIRS`) do? — Specialist lift on `H6`/`H7`, `-0.94 pp` overall:**
   - Hard-coupling `GW_FAST↔GW_CRYS` + `CS↔PAL` + `SYMP→MEM` pushed **Noisy `H7_PAR` to a new all-time record of `91.5%`** (`89.3% → 91.3%` mean, within `2.5 pp` of the `94.0%` causal ceiling) and lifted Clean `H6_LAG` (`90.5% → 91.2%`).
   - However, **`P0_STD_WIRES` (`88.41%`) beat `P1_COUPLED_PAIRS` (`87.47%`, `-0.94 pp`)** overall because letting `GW_FAST` overwrite `GW_CRYS` eroded the Crystal twin's independence on `H0_BASE` (`89.3% → 85.5%`) and `H4_OOD` (`89.4% → 85.2%`). **Law:** Heterogeneous twins perform best when they vote *independently* across `G0_OUROBOROS_Y`.

3. **Pareto Plateau Confirmed (`89.43%` All-14 / `91.99%` Clean-7 / `87.24%` Noisy-20 = `95.5%` of Causal Bayes Ceiling):**
   - **New All-Time All-14 & Noisy-20 Record:** **`C1_R1_S2_CTRL | G0_OUROBOROS_Y | P0_STD_WIRES`** = **`89.43%` All-14** (`91.62%` Clean-7, **`87.24%` Noisy-20**, `H1=93.2%`, `H7n=89.9%`, `H5ops=26,840`).
   - **New All-Time Clean-7 Record & Lowest `H5` Ops:** **`C0_R2_S1_CTRL | G0_OUROBOROS_Y | P0_STD_WIRES`** = **`89.42%` All-14** (**`91.99%` Clean-7**, `86.84%` Noisy-20, `H0=92.1%`, `H6=90.8%`, **`H5ops=25,721`**).
   - **Honest Result on `C2`/`C3` Over-Stacking:** Combining *both* `S1` Thermostat AND `S2` Echo Lease on the same organ (`C2`: `89.20%`, `C3`: `89.12%`) showed `-0.22 pp` mild interference vs keeping `C0`/`C1` clean, while `C3`'s 4-tick Walshveil cache successfully cut `a005`'s `S3` `H5_NOIS` ops from `35,688 → 26,142` (**`-9,546` ops/ep**).

---

## 2. Geometry × Config Matrix (`P0_STD_WIRES`, All-14)

| Config | `G0_OUROBOROS_Y` | `G1_SEM_CHORD_RING` | `G3_FANO_BI28` | `G2_STAR_TWIN_HUB` | Best Geom |
|---|---:|---:|---:|---:|---|
| `C1_R1_S2_CTRL` | **89.43%** | 88.90% | 88.14% | 86.10% | **`G0_OUROBOROS_Y`** |
| `C0_R2_S1_CTRL` | **89.42%** | 88.96% | 88.78% | 86.44% | **`G0_OUROBOROS_Y`** |
| `C2_EXTRAP_SYMP_S12` | **89.20%** | 88.68% | 88.44% | 86.48% | **`G0_OUROBOROS_Y`** |
| `C3_EXTRAP_TWIN_S12C` | **89.12%** | 88.93% | 88.39% | 85.91% | **`G0_OUROBOROS_Y`** |

---

## 3. Artifact Inventory (Client-Computed SHA-256)

| File | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraea-odin-target\heph-spaghetti-fano-a006\sf6_results.json` | 61,547 | `28e60bc425b7ff8ad13cfb54816dc7305256f7f9685d282c6f92063c1fbffc2c` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a006\spv\spaghetti_fano_a006.spv` | 131,980 | `93c9fd32f0677ada5fb2d64b50ba5d09980d74a5b316421cc7f3a4d51ada5d78` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a006\heph_spaghetti_fano_a006.exe` | 488,960 | `5a026c8f31405f29d730a39ae03a368d45b574e628f355c970d3b9e194e5e204` |
| `Orraea-Odin/heph-spaghetti-fano-a006/shaders/spaghetti_fano_a006.comp` | 24,822 | `03408e08a626b625fa269641d1413ab666dfbc17408410c22da8e4246c2db422` |
| `Orraea-Odin/heph-spaghetti-fano-a006/src/sf6_cpu_ref.odin` | 19,481 | `4c1a7e9ba97524a66757f54523098e0190a456862cce8c1ae9fab2c812ec71b4` |
| `Orraea-Odin/heph-spaghetti-fano-a006/src/sf6_types.odin` | 925 | `287b236ca00624739a954bbc0e06e0201d87608edde3967224aa7ed629c4aff2` |
| `Orraea-Odin/heph-spaghetti-fano-a006/cli/main.odin` | 6,863 | `07190c633658e3c4253f7023cd8236a1ecaa8f5c0f272e416c8113ad4792a99f` |
| `Orraea-Odin/heph-spaghetti-fano-a006/oracles/verify_sf6.py` | 3,498 | `779f2a0ee605db7b56b39ecf7004362e398c61fdfc22f966faa3e8f90460cc9d` |
| `Orraea-Odin/heph-spaghetti-fano-a006/build-and-run.ps1` | 1,207 | `7f91026a4fba69d9750cd7f6609fce1f5aa3f85613b6dfcf5381cca74c9d84ff` |
