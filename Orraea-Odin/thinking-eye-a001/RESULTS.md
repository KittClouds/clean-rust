# THINKING-EYE-A001 — Floating Thinking Eye (`3 × 4 × 4`) & Matched-Budget Iris Companion Control

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `thinking-eye-a001`
- **Status:** `completed` | **Authority:** `proposed` | **Qualification:** `HOLD` | **Review:** `ai_only_self_audit`
- **Hardware / Scale:** Hephaestus RTX 3080 Vulkan 1.3 Compute — `48` core Eye configs (`3` Mahoraga Wheel Pupils × `4` Brains × `4` Memories) × `2` Noise × `8` Habitats = **`768` cells × `4,096` episodes = `3,145,728` episodes (`402.7M` ticks)** in **`1,111.3 ms` wall** (`2,176.7 ms` GPU across 2 dual-run passes), **plus** native zero-leakage 4-policy Iris Companion Control over the real 64-entry truth table (`Q = 7` matched query budget).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`te_cpu_ref.odin` vs `thinking_eye_a001.comp`): **`0 / 4,096` mismatches**
  - Dual-run determinism root: **`0xcefe6552e6b8ccac`** (bit-identical)
  - Clean-room Python oracle (`oracles/verify_te1.py`): **`TE1_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero writes to `G:`; all frozen donors untouched.

---

## 1. Targeted Iris Companion Control (`Q = 7` Matched Budget, Real 64-Entry Truth Table)

*Zero oracle leakage: no decoder ever sees needle address `s`. Charges BOTH `coded_reads` and actual `corner_evals`.*

| Iris Policy | `exact_65` | Absent | Single Needle | `col2_caught` (`/256`) | `col3_silent_fp` (`/256`) | Mean Reads | Mean Corner Evals |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`I0_PASSIVE`** *(raw `x=0..6`)* | `7 / 65` | `0 / 1` | `7 / 64` | `108 / 256` | `16 / 256` | `7` | **`7`** |
| **`I1_RANDOM`** *(random legal masks)* | `41 / 65` | `0 / 1` | `41 / 64` | `91 / 256` | `9 / 256` | `7` | `225` |
| **`I2_FIXED`** *(`global + bit_0..bit_5`)* | **`65 / 65`** | **`1 / 1`** | **`64 / 64`** | **`136 / 256`** | `45 / 256` | `7` | `256` |
| **`I3_ACTIVE_PRISMATIC`** *(adaptive 50/50 split)* | **`65 / 65`** | **`1 / 1`** | **`64 / 64`** | **`0 / 256`** | `45 / 256` | `7` | **`126`** (`2.03×` leaner!) |

**Two Sharp Discoveries:**
1. **Access vs. Choice cleanly separated:** Mere aperture access (`I0 → I1`) adds **`+34 / 65` (`+52.3 pp`)**; structured masks (`I1 → I2`) add the final **`+24 / 65` (`+36.9 pp`)** to `65 / 65`; active `PRISMATIC` query selection (`I2 → I3`) keeps **`65 / 65`** while cutting actual corner evaluations **`2.03×` (`256 → 126`)**.
2. **Honest Safety Blindspot of `I3_ACTIVE_PRISMATIC`:** Active binary splitting caught **`0 / 256` (`0.0%`)** out-of-model 2-needle collisions (vs `I2_FIXED`'s **`136 / 256`** in this sample / `2,016 / 2,016` full-pair check with global parity) because its adaptive masks stop slicing once one single-needle hypothesis remains.

---

## 2. Primary `3 × 4 × 4` Floating Thinking Eye Results

### Main Effects
- **Wheels (mean across `4 Brains × 4 Memories`):**
  - `W1_LEAN_CW15`: **`82.32%` All-14** (`85.29%` c7, **`79.35%` n20**, **`2,499` ops/ep**)
  - `W0_SOVEREIGN`: `80.94%` All-14 (`83.79%` c7, `78.10%` n20, `5,890` ops/ep)
  - `W2_CLEAN_SYNTH`: `79.26%` All-14 (**`86.05%` c7**, `72.46%` n20, `5,259` ops/ep)
- **Brains (mean across `3 Wheels × 4 Memories`):**
  - **`B1_SYMPHONIA`**: **`81.84%` All-14** (`+1.44 pp` over `B0_NONE` `80.40%`, **`H7_n20 = 86.9%` vs `80.4%`**, **cheapest** at `4,423` ops/ep!)
  - `B3_PRISMATIC`: `80.74%` (`H4_c = 75.1%`, best on `H4`)
  - `B0_NONE`: `80.40%` · `B2_JESTER_ECHO`: `80.39%` *(redundant with Wheel's built-in `shelter` on single-eye `H1`)*
- **Memories (mean across `3 Wheels × 4 Brains`):**
  - **`M1_LIQUITSUGI`**: **`81.06%` All-14** (**`78.29%` n20**, `+2.45 pp` noisy, **`-22.6%` ops**: `4,851 → 3,756`!)
  - **`M3_PAL_REWIND`**: **`81.05%` All-14** (**`85.51%` c7**, `#1` Clean-7 & `#1` pairing with `B1_SYMPHONIA`)
  - `M0_BANK`: `80.63%` · `M2_HOLO_ASSOC`: `80.62%`

### Top 5 Single Floating Thinking Eyes (`out of 48`)

| Rank | Wheel | Brain | Memory | All-14 | Clean-7 | Noisy-20 | `H0` | `H1` | `H4` | `H6` | `H7_n20` | Mean Ops |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **1** | `W1_LEAN_CW15` | `B1_SYMPHONIA` | `M3_PAL_REWIND` | **`83.69%`** | **`86.54%`** | `80.84%` | `70.9%` | **`91.5%`** | `69.4%` | `91.2%` | **`90.2%`** | `2,504` |
| **2** | `W1_LEAN_CW15` | `B1_SYMPHONIA` | `M2_HOLO_ASSOC` | `83.39%` | `86.40%` | `80.38%` | `70.9%` | `91.4%` | `68.7%` | `91.2%` | `89.8%` | `2,573` |
| **3** | `W1_LEAN_CW15` | `B1_SYMPHONIA` | `M0_BANK` | `83.39%` | `86.40%` | `80.38%` | `71.0%` | `91.4%` | `68.7%` | `91.2%` | `89.8%` | `2,558` |
| **4** | `W1_LEAN_CW15` | `B1_SYMPHONIA` | `M1_LIQUITSUGI` | `82.92%` | `84.40%` | **`81.44%`** | `71.1%` | `90.6%` | `69.0%` | **`91.6%`** | `88.0%` | **`2,018`** |
| **5** | `W1_LEAN_CW15` | `B0_NONE` | `M1_LIQUITSUGI` | `82.61%` | `84.06%` | `81.16%` | **`75.1%`** | `90.2%` | `67.1%` | `90.4%` | `78.9%` | **`1,883`** |

**Honest Single-Eye Diagnosis:** A single Thinking Eye is `~4×–10×` cheaper in ops (`2,018–2,504` vs `25,721` `H5` ops) and hits **`91.6%` `H6_LAG` / `90.2%` `H7_n20` / `91.5%` `H1_PER`**, while lagging the 7-organ twin-serpent on `H0_BASE` (`70.9%` vs `92.1%`) and `H4_OOD` (`69.4%` vs `88.8%`) — pointing directly to a **Binocular Thinking Eye** (`2` pupils: Molten + Crystal inside one Iris).

---

## 3. Artifact Inventory (Client-Computed SHA-256)

| File | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraea-odin-target\thinking-eye-a001\te1_results.json` | 89,019 | `3e8b485c5453a97f4b8c12e00d6c85301b55169d36f28820b3f56eb7859f9142` |
| `C:\orraea-odin-target\thinking-eye-a001\spv\thinking_eye_a001.spv` | 121,996 | `7dd593d6701151c5c970d37c238cad9007d883df18018df0bc64b28f4062ad90` |
| `C:\orraea-odin-target\thinking-eye-a001\thinking_eye_a001.exe` | 489,984 | `3f5227abf29189d00e369da500febd07385f574d264683bede2c271155d69852` |
| `Orraea-Odin/thinking-eye-a001/shaders/thinking_eye_a001.comp` | 21,271 | `d907425d611e95728d61e84a6b9538732f188adad0c465709bcb565cbf95fb2a` |
| `Orraea-Odin/thinking-eye-a001/src/te_cpu_ref.odin` | 16,376 | `5d128a0d85754542b82b2d76b0e8e34c6d98a3410ef1bb1d10817d70679084da` |
| `Orraea-Odin/thinking-eye-a001/src/te_iris_control.odin` | 4,910 | `bdc35032e188f152525e837bd40738113c9a709d50a383be8c3336b4b1822555` |
| `Orraea-Odin/thinking-eye-a001/src/te_types.odin` | 1,104 | `a50322f8081fe0985931e8cf761483bddc7f141214fc2fa76c1fc3ef2babfc14` |
| `Orraea-Odin/thinking-eye-a001/cli/main.odin` | 7,329 | `8243421f573cde7ed4a599080b02b79cb94498a539dd7b8473e26cd9bb30c4d9` |
| `Orraea-Odin/thinking-eye-a001/oracles/verify_te1.py` | 3,657 | `f3f21ea07fc2dae318fff9c978f00ea6c41386e3e5b1d8d0eb3e914ea5d69a56` |
| `Orraea-Odin/thinking-eye-a001/build-and-run.ps1` | 1,182 | `07811500ddfed0123111da425dc25a8622806c9fe5a743b34f065c999b752abe` |
