# HEPH-SPAGHETTI-FANO-A005 — The Final Charge: Heterogeneous `n`-Tile Rosters & Tile-on-Tile Nesting

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `heph-spaghetti-fano-a005`
- **Status:** `completed` | **Authority:** `proposed` | **Qualification:** `HOLD` | **Review:** `ai_only_self_audit`
- **Hardware / Scale:** Hephaestus RTX 3080 Vulkan 1.3 Compute — `384` factorial cells (`6` Heterogeneous `n`-Tile Rosters × `4` Tile-on-Tile Nesting/Stacking Layers × `2` Noise × `8` Habitats) × `4,096` episodes/cell = **`1,572,864` episodes (`201.3M` ticks)** in **`1,497.0 ms` wall** (`2,882.8 ms` GPU across 2 dual-run passes).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`sf5_cpu_ref.odin` vs `spaghetti_fano_a005.comp`): **`0 / 4,096` mismatches**
  - Dual-run determinism root: **`0x0e42577073d174d9`** (bit-identical)
  - Clean-room Python oracle (`oracles/verify_sf5.py`): **`SF5_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero writes to `G:`; all frozen donors untouched.

---

## 1. All-Time Campaign Records Smashed

| Metric | New Record (`a005`) | Previous Record (`a003`/`a004`) | Single-Mind Baseline (`Mahoraga a003`) | Causal Bayes Ceiling |
|---|---:|---:|---:|---:|
| **All-14 Overall** | **`89.39%`** (`R2_SYMP_SWAP \| S1`) | `88.58%` (`+0.81 pp`) | `85.96%` (`+3.43 pp`) | `~93.68%` (**95.4% of ceiling**) |
| **Clean-7** | **`91.96%`** (`R2_SYMP_SWAP \| S1`) | `91.62%` (`+0.34 pp`) | `89.57%` (`+2.39 pp`) | `~95.95%` (**95.8% of ceiling**) |
| **Noisy-20** | **`87.10%`** (`R1_DUAL_GW_TWIN \| S2`) | `86.22%` (`+0.88 pp`) | `82.34%` (`+4.76 pp`) | `~91.41%` (**95.3% of ceiling**) |
| **Clean `H0_BASE`** | **`92.0%`** (`R2 \| S1`, `R1/R2 \| S3`) | `88.56%` (`+3.44 pp`) | — | `~94.53%` (within `2.5 pp`!) |
| **Clean `H6_LAG`** | **`90.8%`** (`R2 \| S1`) | `90.2%` (`+0.6 pp`) | — | `~93.16%` (within `2.3 pp`!) |
| **Noisy-20 `H7_PAR`** | **`90.1%`** (`R1 \| S3`) / **`90.0%`** (`R1 \| S2`) | `85.1%` (`+5.0 pp`) | — | `~94.05%` (within `3.9 pp`!) |
| **`H5_NOIS` Ops/ep** | **`25,680`** (`R2 \| S1`) | `31,977` (**`-19.7%`**) | — | — |

---

## 2. Three Clear Architectural Laws Discovered

1. **The Goldilocks `n`-Tile Multiplicity Law (Heterogeneous `2×` Twins Beat `1×` Monotypes AND `3×` Over-Duplication):**
   - **`R1_DUAL_GW_TWIN`** (`2×` heterogeneous Memory Twins: Molten `GW_FAST` + Crystal `GW_CRYS`, **`89.12%` mean All-14**) and **`R2_SYMP_SWAP`** (`2× GW` twins + `SYMPHONIA`, **`89.07%` mean All-14**, `#1` peak **`89.39%`** at `25,680` `H5` ops) both outperformed 1-of-each **`R0_A004_CHAMP`** (`88.82%` mean, `88.37%` flat).
   - Over-duplicating at the expense of specialist roles regressed cleanly: **`R4_TRIPLE_GW_FURN`** (`88.01%`, drops `PW`), **`R5_DUAL_PAL_SYNTH`** (`87.72%`, drops `PW`), and **`R3_DOUBLE_SYMP`** (`86.50%`, drops `PW` & `GW_FAST`).

2. **Tile-on-Tile Nesting & Stacking Closed All 3 Targeted Gaps:**
   - **`S1_NEST_LIQ_THERM`** (`Liquitsugi-a002` online `mu_q16` noise thermostat nested inside every organ): lifted Clean `H0_BASE` **`88.0% → 90.7%` (`+2.7 pp` mean, peaking at `92.0%`)** and Clean-7 **`90.36% → 90.92%`**.
   - **`S2_STACK_ECHO_SYMP`** (`Jester-Echo-v2` ABA temporal law lease + cumulative `Symphonia` rhythm accumulator): lifted Noisy-20 `H7_PAR` **`88.2% → 89.9%` (peaking at `90.0%`)**, Clean `H1_PER` **`92.1% → 92.7%` (peaking at `93.2%`)**, Noisy-20 overall to **`87.10%`**, and cut `H5_NOIS` ops **`28,714 → 27,116`**.

3. **Honest Negative Result on `S3_FULL_MATRYOSHKA` Lazy Walshveil Ops (`+8,572` ops/ep on `H5_NOIS`):**
   - Because `PAL` missed on ~112 ticks of `H5_NOIS` and invoked `sf5_raw_walsh_fast` (`168` ops) on every missing tick without a 4-tick result cache (`112 × 168 = 18,816` ops/ep), `S3` burned `35,688` ops/ep on `H5_NOIS` vs `27,116` for `S2`. Caching the `168`-op check for 4 ticks would reduce detector cost to `4,704` ops/ep (net savings).

---

## 3. Top 10 Furnace Configurations Overall

| Rank | `n`-Tile Roster | Nesting / Stack | All-14 | Clean-7 | Noisy-20 | H0c | H1c | H3c | H4c | H6c | H7n | H5 ops |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **1** | `R2_SYMP_SWAP` | `S1_NEST_LIQ_THERM` | **89.39%** | **91.96%** | 86.81% | **92.0%** | 92.4% | 93.3% | 88.9% | **90.8%** | 89.8% | **25,680** |
| **2** | `R1_DUAL_GW_TWIN` | `S2_STACK_ECHO_SYMP` | 89.30% | 91.50% | **87.10%** | 89.3% | **93.2%** | 93.2% | 89.5% | 89.4% | 90.0% | 27,052 |
| **3** | `R0_A004_CHAMP` | `S3_FULL_MATRYOSHKA` | 89.16% | 91.88% | 86.45% | 91.8% | 92.7% | 92.6% | 90.9% | 90.0% | 88.8% | 36,775 |
| **4** | `R1_DUAL_GW_TWIN` | `S0_FLAT_V4` | 89.15% | 91.59% | 86.71% | 88.7% | 92.0% | **94.4%** | 91.4% | 88.8% | 84.9% | 31,936 |
| **5** | `R2_SYMP_SWAP` | `S0_FLAT_V4` | 89.12% | 91.33% | 86.91% | 89.0% | 92.6% | 93.0% | 88.1% | 89.6% | 90.0% | 25,660 |
| **6** | `R1_DUAL_GW_TWIN` | `S1_NEST_LIQ_THERM` | 89.08% | 91.87% | 86.28% | 91.5% | 91.9% | 94.2% | 91.2% | 89.4% | 85.1% | 31,926 |
| **7** | `R0_A004_CHAMP` | `S1_NEST_LIQ_THERM` | 89.00% | 91.94% | 86.07% | 91.4% | 92.0% | 92.0% | **93.3%** | 89.2% | 83.1% | 32,012 |
| **8** | `R1_DUAL_GW_TWIN` | `S3_FULL_MATRYOSHKA` | 88.97% | 91.63% | 86.30% | **92.0%** | 92.5% | 93.1% | 88.5% | 90.2% | **90.1%** | 36,214 |
| **9** | `R2_SYMP_SWAP` | `S3_FULL_MATRYOSHKA` | 88.95% | 91.57% | 86.34% | **92.0%** | 92.5% | 93.4% | 86.3% | **90.8%** | 89.8% | 35,714 |
| **12** | `R0_A004_CHAMP` | `S0_FLAT_V4` *(a004 baseline)* | 88.37% | 90.79% | 85.95% | 87.6% | 91.1% | 91.8% | 92.2% | 87.7% | 83.1% | 31,977 |

---

## 4. Artifact Inventory (Client-Computed SHA-256)

| File | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraea-odin-target\heph-spaghetti-fano-a005\sf5_results.json` | 43,866 | `6e29180faeeed8758acc7b9f91047bf12629894186af243af5968d13ce76ad6a` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a005\spv\spaghetti_fano_a005.spv` | 129,160 | `5086366d3361b07bd1d48f01acd1bea247569657e451d8e19ffd3aee08aa6edf` |
| `C:\orraea-odin-target\heph-spaghetti-fano-a005\heph_spaghetti_fano_a005.exe` | 485,888 | `de58ada1e1050ac5c9908f2fe92f10568128e7e13392df626c4fcd4933d072b2` |
| `Orraea-Odin/heph-spaghetti-fano-a005/shaders/spaghetti_fano_a005.comp` | 24,439 | `4d3e6c3c5b804a89a01a339d7ab794939a2b4d3b7eac32bfc1625d7b0b17a692` |
| `Orraea-Odin/heph-spaghetti-fano-a005/src/sf5_cpu_ref.odin` | 19,721 | `49f9bc575614e4de02b50b9b4ba6c0694b80422197bb192af0160b86508ea4df` |
| `Orraea-Odin/heph-spaghetti-fano-a005/src/sf5_types.odin` | 1,136 | `149e8c8d2c718bcbb9dd3e953bac1d7cbf221ee101ea0b0b4c97d6c741c6d18a` |
| `Orraea-Odin/heph-spaghetti-fano-a005/cli/main.odin` | 6,704 | `85aca3c482957084e859070a33968999203f0546976222b7cbcf48e8392f2644` |
| `Orraea-Odin/heph-spaghetti-fano-a005/oracles/verify_sf5.py` | 3,245 | `e7392a410eeb868761efc79272b5d84352b23f4931d2cc2331ffa3a29f563cd7` |
| `Orraea-Odin/heph-spaghetti-fano-a005/build-and-run.ps1` | 1,207 | `1bfb67d135b358f7925129594877194a1d1b34cfa9207712bb66674fcf723f8d` |
