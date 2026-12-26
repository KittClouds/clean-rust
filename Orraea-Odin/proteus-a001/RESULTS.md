# PROTEUS-A001 · Results Receipt
## The 8-Slab Morphogenic Echo Arena & Fang Foreign-Learner Crucible

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `proteus-a001`  
**Authority:** `proposed`  
**Scientific Qualification:** `HOLD`  
**Review:** `ai_only_self_audit`  
**Execution:** Native Odin (`-o:speed -vet`) + Vulkan 1.3 Compute (`RTX 3080`, `glslc` + `spirv-val`) + Independent Python Oracle (`verify_pr1.py`)

---

## 1. Executive Summary

`PROTEUS-A001` tested whether **8 identical, unmarked, zero-float integer stem-cell slabs** ($\gamma_i = (o_i, r_i, p_i, m_i, c_i, u_i)$)—starting with **zero hardcoded organ names, blueprints, or routing maps**—can self-differentiate, discover complementary algebraic partners via APORIA residual-hunger docking ($\Delta(B \mid A)$), enforce `warper-lab` commuting seam legality ($T(f(x,y)) = \tilde{f}(T(x), T(y))$), and gate both morphing and docking through disposable L2 Echo Arenas and a `WALSHVEIL` white-noise quiescence gate.

Evaluated across Lacey's 5-level developmental ladder (`A0..A4` + matched-budget `A5_RANDOM_DEV_CONTROL`) on two independent crucibles:

1. **Crucible 1 (Non-Stationary Continual Learning · `393,216` episodes/pass, `50,331,648` ticks, RTX 3080 Vulkan 1.3 + bit-exact Odin CPU twin):**
   - `A4_FULL_DEVELOPMENTAL` reaches **`79.97%`** overall across the 7 structured habitats (`95%` Wilson CI `[79.94%, 80.00%]`, post-switch accuracy **`76.37%`**), beating:
     - `A0_STATIC` (`31.25%`) by **`+48.72 pp`**
     - `A5_RANDOM_DEV_CONTROL` (`44.11%`) by **`+35.86 pp`**
     - `A2_RELATIONAL_DOCKING` (`54.72%`) by **`+25.25 pp`**
     - `A1_ADAPTIVE` (`57.92%`) by **`+22.05 pp`**
     - `A3_MORPHOGENIC_KNOBS` (`77.01%`) by **`+2.96 pp`** (`> 130σ`, and **`+4.68 pp`** post-switch, **`+14.8 pp`** on `H4_OOD` unseen laws, **`+9.3 pp`** on `H3_CTX3` context-switched laws).
   - **GPU ↔ CPU Parity:** **`0 / 4,096`** mismatches across all 6 arenas, 2 noise regimes, and 8 habitats.
   - **Dual-Pass Determinism:** **`true`** (root digest `0x2e91568b9c8aa74f`).

2. **Crucible 2 (Fang's Foreign-Learner Integer Descent · `64` coupled 4D integer quadratic valleys, `160` black-box queries/valley, zero supplied derivatives):**
   - Starting from mean initial loss `205,488.2`, `A4_FULL_DEVELOPMENTAL` cuts loss by **`99.47%`** to **`1,081.3`** (`3/64` exact solves `<= 4`, `237` docks, `1,281` morphs, `778` diagonal chimera steps), beating `A0` (`1,611.9`), `A1` (`1,633.2`), `A2` (`2,029.7`), and `A3` (`1,450.6`).
   - **Honest Boundary Finding:** On this stationary, noiseless convex oracle, zero-overhead 1-query stochastic hillclimbing (`A5_RANDOM_DEV_CONTROL`) reaches **`464.2`** (`99.77%` cut, `4/64` solved), outperforming both `A4` (`1,081.3`) and the external finite-difference gradient yardstick (`891.0`, `0/64` solved, `181` queries). See `NEGATIVE-RESULTS.md` for full analysis.

---

## 2. Crucible 1 · 8-Slab Morphogenic Echo Arena (RTX 3080 Vulkan 1.3)

**Scope:** `6 arenas × 2 noise regimes (Clean 0%, Noisy 20% burst/flip) × 8 habitats × 4,096 episodes × 128 ticks` = `393,216` episodes/pass (`50,331,648` ticks).  
**Structured Aggregate (`ALL-14`):** Pooled across `H0, H1, H2, H3, H4, H6, H7` (excluding `H5` pure white noise, where theoretical ceiling is `12.5%` = `1/8`). Total denominator per arena: `14 × 4,096 × 128 = 7,340,032` ticks; post-switch (`ticks 48..127`): `4,587,520` ticks.

| Arena | ALL-14 Acc | 95% Wilson CI | Post-Switch | Clean-7 | Noisy-20 | Docks/ep | Vetoes/ep | Morphs/ep | H5 Morphs/ep | Echoes/ep | Ops/ep |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`A4_FULL_DEVELOPMENTAL`** | **`79.97%`** | `[79.94%, 80.00%]` | **`76.37%`** | **`80.97%`** | **`78.97%`** | `2.2` | `0.6` | `76.7` | `47.53` | `78.9` | `47,441` |
| `A3_MORPHOGENIC_KNOBS` | `77.01%` | `[76.98%, 77.04%]` | `71.69%` | `77.10%` | `76.92%` | `0.0` | `0.0` | `53.6` | `28.71` | `53.6` | `30,415` |
| `A1_ADAPTIVE` | `57.92%` | `[57.88%, 57.95%]` | `48.78%` | `58.11%` | `57.73%` | `0.0` | `0.0` | `0.0` | `0.00` | `0.0` | `11,966` |
| `A2_RELATIONAL_DOCKING` | `54.72%` | `[54.68%, 54.75%]` | `44.20%` | `56.01%` | `53.42%` | `189.7` | `0.0` | `0.0` | `0.00` | `2.7` | `15,551` |
| `A5_RANDOM_DEV_CONTROL` | `44.11%` | `[44.08%, 44.15%]` | `36.83%` | `53.69%` | `34.53%` | `0.0` | `0.0` | `479.9` | `293.91` | `0.0` | `12,211` |
| `A0_STATIC` | `31.25%` | `[31.22%, 31.29%]` | `29.94%` | `31.26%` | `31.25%` | `0.0` | `0.0` | `0.0` | `0.00` | `0.0` | `11,966` |

### Per-Habitat Breakdown (Pooled Clean + Noisy-20, %)

| Arena | `H0` Static | `H1` Switch | `H2` Lag-2 | `H3` Ctx-3 | `H4` OOD | `H5` WhiteNoise | `H6` VarLag | `H7` Hidden | (`H7` Clean / Noisy) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`A4_FULL_DEVELOPMENTAL`** | `92.9%` | `84.6%` | `89.6%` | **`70.9%`** | **`60.3%`** | `12.5%` | `91.0%` | **`70.4%`** | `66.8% / 73.9%` |
| `A3_MORPHOGENIC_KNOBS` | **`94.7%`** | **`86.4%`** | **`90.9%`** | `61.6%` | `45.5%` | `12.5%` | **`92.6%`** | `67.4%` | `64.4% / 70.4%` |
| `A1_ADAPTIVE` | `91.7%` | `85.1%` | `37.9%` | `43.4%` | `45.5%` | `12.5%` | `55.7%` | `46.0%` | `44.7% / 47.3%` |
| `A2_RELATIONAL_DOCKING` | `83.5%` | `79.1%` | `35.4%` | `42.0%` | `45.0%` | `12.5%` | `52.3%` | `45.6%` | `44.9% / 46.3%` |
| `A5_RANDOM_DEV_CONTROL` | `64.5%` | `51.5%` | `43.2%` | `19.9%` | `44.9%` | `12.5%` | `46.2%` | `38.5%` | `50.2% / 26.9%` |
| `A0_STATIC` | `32.8%` | `32.9%` | `33.4%` | `33.7%` | `19.2%` | `12.5%` | `33.3%` | `33.6%` | `33.7% / 33.5%` |

### Key Laws Emerged in Crucible 1

1. **Differentiation Precedes Morphogenesis (`A2 < A1` vs. `A4 > A3`):** Relational docking alone (`A2 = 54.72%`) underperforms pure selection (`A1 = 57.92%`) because undifferentiated slabs locked at `lag = 0` possess no complementary faculties worth combining. Once internal morphogenic knobs differentiate the slabs (`A3 = 77.01%`), relational docking unlocks emergent compositional capability (`A4 = 79.97%`), producing **`+14.8 pp`** on `H4_OOD` (compositional unseen laws), **`+9.3 pp`** on `H3_CTX3`, and **`+4.68 pp`** post-switch accuracy.
2. **MEMBRANA Shadow-Gated Docking Law (`+13.63 pp`):** In the initial ungated prototype, raw APORIA hunger triggered `347.1` docks/ep in `A4`, causing thrashing (`A4 = 66.34%`). Routing candidate docks through a 4-tick disposable L2 Echo Arena shadow test plus `warper-lab` commuting seam verification reduced accepted docks to `2.2/ep` (`0.6/ep` illegal seam vetoes) and lifted `A4` from `66.34%` → **`79.97%`** (`+13.63 pp`).
3. **Zero-Float Integer Chimera Emergence:** Without any organ labels or pre-wired lag registers, blank slabs autonomously morph into lag-tracking specialists (`H2`: `37.9% → 90.9%`, `H6`: `55.7% → 92.6%`) and docked complementary pairs (`H4_OOD`: `45.5% → 60.3%`).

---

## 3. Crucible 2 · Fang's Foreign-Learner Integer Descent

**Scope:** `64` coupled 4D integer quadratic valleys `L(theta) -> u64`, `160` black-box queries per valley (`10,240` total queries/arena), zero floats, zero supplied gradients. Mean initial loss: `205,488.2`. Runtime: `1.91 ms`.

| Learner | Mean Final Loss | Loss Cut | Exact Solves (`<= 4`) | Queries/Valley | Docks | Morphs | Chimeras |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`A5_RANDOM_DEV_CONTROL`** | **`464.2`** | **`99.77%`** | **`4 / 64`** | `160` | `0` | `3,349` | `846` |
| `EXT_FD_GRADIENT_YARDSTICK` | `891.0` | `99.57%` | `0 / 64` | `181` | `0` | `0` | `0` |
| **`A4_FULL_DEVELOPMENTAL`** | **`1,081.3`** | **`99.47%`** | `3 / 64` | `160` | `237` | `1,281` | `778` |
| `A3_MORPHOGENIC_KNOBS` | `1,450.6` | `99.29%` | **`4 / 64`** | `160` | `0` | `1,113` | `230` |
| `A0_STATIC` | `1,611.9` | `99.22%` | `0 / 64` | `160` | `0` | `0` | `0` |
| `A1_ADAPTIVE` | `1,633.2` | `99.21%` | `0 / 64` | `160` | `0` | `0` | `0` |
| `A2_RELATIONAL_DOCKING` | `2,029.7` | `99.01%` | `0 / 64` | `160` | `177` | `0` | `318` |

---

## 4. Verification & Artifact Integrity (Client-Computed SHA-256)

- **Oracle Verdict:** `PROTEUS_A001_ORACLE_OK=True` (`verify_pr1.py`)
- **Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `div_hits=0`, `mod_hits=0`
- **GPU ↔ CPU Parity:** `0 / 4,096` mismatches
- **Dual-Pass Determinism:** `true` (`0x2e91568b9c8aa74f`)
- **Timing:** `fang_ms = 1.91 ms`, `gpu_ms = 1,142.29 ms`, `gpu_wall_ms = 900.96 ms`, `total_ms = 6,022.38 ms`

| Artifact | Bytes | Client-Computed SHA-256 |
|---|---:|---|
| `Orraea-Odin/proteus-a001/src/pr_types.odin` | `1,807` | `0b692abc9c6abb586248b99b07499f40d8075b11af4cccd340c83668637ecd97` |
| `Orraea-Odin/proteus-a001/src/pr_fang_descent.odin` | `12,388` | `13bd9984ea6a5322aeee75dce4c9cbc4b8c108a3175318eb6ee81fab2dc7e88d` |
| `Orraea-Odin/proteus-a001/src/pr_arena_cpu_ref.odin` | `17,826` | `d8d6c7ef4a4971fd02b4849c4a2ea4c2885065131984d48a348c10fe8412d0ff` |
| `Orraea-Odin/proteus-a001/shaders/proteus_a001.comp` | `18,596` | `9a59143791ab6bf3d4b41f7308c3fa3ddf64ab17de10e8b0950b16744d8603db` |
| `Orraea-Odin/proteus-a001/cli/main.odin` | `10,408` | `46039b79dd72e53d8126bccaa3e09eeabe0cc4ba6208979027af6e8b4a23c71d` |
| `Orraea-Odin/proteus-a001/oracles/verify_pr1.py` | `2,674` | `75399dbcfc5f83ca4f4d6bbaef5be487e7845a1bffe8980208d0e176f302cd3d` |
| `Orraea-Odin/proteus-a001/build_and_run.ps1` | `1,512` | `78951299302509b48bcadb72c34f22ecc96566e245b284d25d273c63fa659eb4` |
| `C:/orraea-odin-target/proteus-a001/proteus_a001_results.json` | `15,935` | `fee7c7bf561cc1b33abc1f5775fde2053065695192fa1abeb9078c7fcb15c509` |
| `C:/orraea-odin-target/proteus-a001/spv/proteus_a001.spv` | `59,912` | `96a32ab8fd0d891d9355813be5852e147c2577d53cac79b0887ffbdfc7ba7a3e` |
