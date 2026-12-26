# ORTHOGONIA-A001 · The Geometry of Complementary Mathematical Faculties

- **Campaign:** `ginger-kitsune-odin-lab-v01` (MATHEMATICA VIVA / ORTHOGONIA)
- **Attempt:** `orthogonia-a001`
- **Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)
- **Synthesis of Three Scientist Commissions:** Lacey (Organ Transformations & Semantic Inertia), APORIA (Complementary Sight $\Delta(B \mid A)$ & Noncommutative Perception), and OPHIDIAN/Bell (Failure-Set Overlap $\Omega(A,B)$, Conjugated Corruption $C'_E = F^{-1} \circ C_E \circ F$, Matched-Hop Controls + 95% Wilson CIs, and Self-Rotating Metacuriosity).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`o3_gpu_cpu_ref.odin` vs `orthogonia_a001.comp`): **`0 / 4,096` mismatches**
  - Dual-pass determinism root: **`0xb66dc9d9768f156b`** (`513.3 ms` GPU, `524,288` episodes/pass = `67.1M` ticks)
  - Clean-room Python 3 oracle (`oracles/verify_orth1.py`): **`ORTHOGONIA_A001_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; all frozen donors untouched.

---

## 1. Branch O1 · APORIA Complementary Sight (`E0..E4`, $\mathbb{F}_2^{16}$, `128` Trials, `2.34 ms`)

| Eye Construction | Mean Joint Rank | $\Delta(B \mid A)$ | Mean Weight $w(B)$ | Clean Exact | `col2` Caught | Static NC Diff | Disturbing `A → B` | Disturbing `B → A` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `E0_INHERITED` | `8.00 / 16` | `0.00` | `0.0` | `0 / 128` | `78 / 128` | `0` | `0 / 128` | `0 / 128` |
| `E1_DUPLICATE` | `8.00 / 16` | `0.00` | `48.0` | `0 / 128` | `64 / 128` | `0` | `0 / 128` | `0 / 128` |
| `E2_INDEPENDENT_RAND` | `15.19 / 16` | `7.19` | `65.1` | `38 / 128` | `128 / 128` | `0` | `1 / 128` | `38 / 128` |
| `E3_COORD_PERMUTED` | `14.70 / 16` | `6.70` | `48.0` | `37 / 128` | `126 / 128` | `0` | `3 / 128` | `37 / 128` |
| **`E4_NULLSPACE_COMPLEMENT`** | **`16.00 / 16`** | **`8.00`** | **`8.0`** (`8.1×` leaner!) | **`128 / 128`** | **`128 / 128`** | **`0`** | `9 / 128` (`7.0%`) | **`128 / 128` (`100%`)** |

**Key Findings:**
1. **`E4_NULLSPACE_COMPLEMENT`** achieves exact full rank (`16.00/16`, `128/128`) at **minimum possible hardware weight (`1.0` bit/row = `8.0` total vs `65.1` random and `48.0` permuted)**.
2. **`E3_COORD_PERMUTED`** unlocks `+6.70` rank purely by rotating the *same* inherited Eye sideways (zero intrinsic capacity increase).
3. **Noncommutative Perception:** Static nondestructive reads commute identically (`0 / 128` diffs across all 5 Eyes), whereas state-disturbing readout flips `E4` from **`9 / 128` (`A → B`)** to **`128 / 128` (`B → A`)**!

---

## 2. Branch O2 · Conjugation $C'_E = F^{-1} \circ C_E \circ F$, Failure Overlap $\Omega(A,B)$ & Unmarked Cross-Plane Voting

### O2-A · Conjugated Corruption (`16×16` SCRIBBLE, `24` Trials)
| Bijection $F$ | Raw Bits → Conj Bits | Raw $B$ → Conj $B$ | `MDS` Above $F$ | $F$ Above `MDS` |
|---|---:|---:|---:|---:|
| `F0_IDENTITY` | `7,175 → 7,175` | `428 → 428` | **`24 / 24`** | **`24 / 24`** |
| `F2_ROT90_SPATIAL` | `7,175 → 7,152` | `428 → 419` | **`24 / 24`** | **`24 / 24`** *(spatial isometry!)* |
| `F1_BIT_TRANSPOSE` | `7,175 → 7,186` | `428 → 382` | **`24 / 24`** | **`3 / 24`** *(destroys byte locality!)* |
| `F5_FEISTEL2X2_4R` | `7,175 → 8,176` | `428 → 431` | **`24 / 24`** | **`3 / 24`** *(16 B block avalanche!)* |
| `F4_BBM_MIX` | `7,175 → 7,160` | `428 → 417` | **`24 / 24`** | **`0 / 24`** *(Hamming-preserving, locality-destroying!)* |
| `F3_COPRIME_STRIDE13` | `7,175 → 28,004` | `428 → 448` | **`24 / 24`** | **`0 / 24`** *(global cell scatter!)* |

### O2-B · Empirical Failure-Set Overlap Matrix $\Omega(A,B)$ (`72` Diverse Attacks) & Exact Resident Bytes
| Organ | Exact Bytes | Fails (`/72`) | `O0` | `O1` | `O2` | `O3` | `O4` | `O5` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `O0_TUB_SERIAL` | `8,832 B` | `60 / 72` | `1.00` | `0.60` | `0.40` | `0.40` | `0.83` | `0.00` |
| `O1_TUB_PERP` | `14,336 B` | `36 / 72` | `0.60` | `1.00` | **`0.25`** | `0.67` | `0.50` | `0.00` |
| `O2_QK3_0DEG` | `8,224 B` | `24 / 72` | `0.40` | **`0.25`** | `1.00` | **`0.33`** | `0.33` | `0.00` |
| `O3_QK3_90DEG` | `8,224 B` | `24 / 72` | `0.40` | `0.67` | **`0.33`** | `1.00` | `0.33` | `0.00` |
| `O4_PAL_FEISTEL` | `7,200 B` | `72 / 72` | `0.83` | `0.50` | `0.33` | `0.33` | `1.00` | `0.00` |
| **`O5_PERP_TURBO_X_TUB`** | **`30,752 B`** | **`0 / 72`** | `0.00` | `0.00` | `0.00` | `0.00` | `0.00` | `0.00` |

### O2-C · Unmarked `20×20..23×23` SCRIBBLE Cross-Plane RGB Disagreement vs. Correlated Same-RGB Attack
| Patch Size | Single `0°` `QUANTSUGI-A003` | **Perp `0° ⟂ 90°` Cross-Plane Disagreement** | Correlated Identical-RGB Attack |
|---|---:|---:|---:|
| `20×20` | `8 / 8` | **`8 / 8`** | `8 / 8` |
| `21×21` | `5 / 8` | **`8 / 8`** | `7 / 8` |
| **`22×22`** | `0 / 8` | **`8 / 8` (100%!)** | `0 / 8` *(exact correlated limit)* |
| **`23×23`** | `0 / 8` | **`8 / 8` (100% — `51.7%` unmarked scribble!)** | `0 / 8` *(exact correlated limit)* |

---

## 3. Branch O3 & O4-B · Strictly Matched-Hop RTX 3080 Transport Isolation (`524,288` Eps/Pass, 95% Wilson CIs)

| Config | Hops | All-14 | 95% Wilson CI | Clean-7 | Noisy-20 | `H4c` | `H6c` | `H7n` | `H5` Ops | Rots/Ep |
|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|
| **`T4_PERP_TUB_LAW_X_AXON_META_1920`** | **`1,920`** | **`88.25%`** | **`[88.23%, 88.28%]`** | **`90.50%`** | **`86.00%`** | `72.3%` | **`93.5%`** | `87.4%` | `30,058` | `0.00` |
| **`T6_PERP_BINOCULAR_K10XK11_1792`** | **`1,792`** | **`87.83%`** | **`[87.81%, 87.85%]`** | `90.42%` | `85.24%` | **`74.7%`** | `93.3%` | **`88.0%`** | **`27,207`** | `0.00` |
| `T0_RING_ONLY_1792` | `1,792` | `87.75%` | `[87.72%, 87.77%]` | `89.69%` | `85.80%` | `72.7%` | `93.3%` | `85.2%` | `30,959` | `0.00` |
| `T2_RANDOM_DEG_MATCHED_1792` | `1,792` | `87.71%` | `[87.68%, 87.73%]` | `89.65%` | `85.76%` | `72.9%` | `93.3%` | `85.0%` | `30,537` | `0.00` |
| `T3_MERGED_OUROBOROS_1920` | `1,920` | `87.67%` | `[87.65%, 87.69%]` | `89.69%` | `85.65%` | `72.4%` | `93.1%` | `85.2%` | `31,080` | `0.00` |
| **`T7_SELF_ROTATING_OPHIDIAN_1920`** | `1,920` | **`87.53%`** | `[87.50%, 87.55%]` | `89.28%` | `85.77%` | `72.3%` | `93.3%` | `86.7%` | `30,412` | **`3.21`** |
| `T1_CHORD_DEG_MATCHED_1792` | `1,792` | `87.48%` | `[87.46%, 87.51%]` | `89.45%` | `85.51%` | `72.3%` | `93.0%` | `85.0%` | `31,352` | `0.00` |
| **`T5_SWAPPED_AXON_LAW_X_TUB_META_1920`** | `1,920` | **`83.40%`** | `[83.37%, 83.42%]` | `84.66%` | `82.14%` | `72.5%` | `89.2%` | `73.7%` | `31,905` | `0.00` |

**Audit Breakthroughs:**
1. **Exact-Graph Payload Orthogonality Proven (`> 25σ` / `> 200σ`):** On the **identical 15-edge `1,920`-hop graph**, `T4` (`88.25%`) beats `T3` Merged (`87.67%`, `+0.58 pp`) and crushes `T5` Swapped (`83.40%`, **`+4.85 pp`**)!
2. **Degree-Matching Separates Edge Count from Topology:** Padding `T1_CHORD` to `1,792` hops recovers most of `K07`'s earlier `896`-hop drop (`83.79% → 87.48%`), leaving a clean `+0.27 pp` (`> 14σ`) ring advantage (`T0` `87.75%`).
3. **`T6` (`K10 × K11` Synthesis) Wins the `1,792`-Hop Class:** `87.83%` All-14, `#1 H4_OOD` (`74.7%`), **new `H7n` record (`88.0%`)**, lowest `H5` ops (`27,207`)!

---

## 4. Branch O4-A · Self-Rotating Metacuriosity (Native Odin, `5` Unknown Hidden Attack Classes × `8` = `40` Trials)

| Policy (0 Attack Labels!) | Recovered | `1-flip` | `56b Cell` | `20×20` | `23×23` | `wt5` Forgery | Switches | Work Units |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `SR0_FIXED_SERIAL` | `8 / 40` (`20%`) | `8` | `0` | `0` | `0` | `0` | `0` | `40` |
| `SR1_TRY_HARDER_SAME_ORIENT` | `24 / 40` (`60%`) | `8` | `8` | `8` | `0` | `0` | `0` | `224` |
| `SR2_RANDOM_ORIENT` | `20 / 40` (`50%`) | `8` | `5` | `4` | `3` | `0` | `0` | `161` |
| **`SR3_AUTONOMOUS_SELF_ROTATE`** | **`40 / 40` (`100%`)** | **`8`** | **`8`** | **`8`** | **`8`** | **`8`** | `56` | **`232`** |

Rotating orientation autonomously beats *"trying harder in the same orientation"* by **`+40 pp` (`40/40` vs `24/40`)** at virtually identical work (`232` vs `224`), while on GPU `T7_SELF_ROTATING_OPHIDIAN` autonomously self-rescues **`+4.13 pp`** (`83.40% → 87.53%`, `H7n +13.0 pp`) out of its deliberately broken initial orientation!

---

## 5. Artifact Hashes (Client-Computed SHA-256)

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `Orraea-Odin/orthogonia-a001/src/o1_aporia_sight.odin` | 11,248 | `83ddd0b745927189a26e1c3c1b232fc4c432f57df352fb447da30e32753a77e7` |
| `Orraea-Odin/orthogonia-a001/src/o2_o4_conjugation_omega.odin` | 29,569 | `e5689bbc5ca386ebd973083df8e9d2568902923fba155bf3088daf9041750c7c` |
| `Orraea-Odin/orthogonia-a001/src/o3_types.odin` | 1,295 | `9ee4f208bd12e32c899df02e01f65ef0381fe69f4d3d0803228220a172e0d3da` |
| `Orraea-Odin/orthogonia-a001/src/o3_gpu_cpu_ref.odin` | 21,164 | `07c073902e0ab0b864ef128e2cd30e95d473d0842677402b2e3d0dadc83f79e6` |
| `Orraea-Odin/orthogonia-a001/shaders/orthogonia_a001.comp` | 23,554 | `ecc7b79858ed9a1ed1ece10ebce9e53984cc6bfe5f2e4f7a836d93d3ca8c7e43` |
| `Orraea-Odin/orthogonia-a001/cli/main.odin` | 13,866 | `9920e8c03fdcb7f137ce77e67205b30d53dfa416b7b8570b3ea55e5c15b3d0ee` |
| `Orraea-Odin/orthogonia-a001/oracles/verify_orth1.py` | 3,954 | `4039aa5a72d23e97ad0abca73aa6d96538084f74c7c44476ce1508fa9f4e1aeb` |
| `Orraea-Odin/orthogonia-a001/build_and_run.ps1` | 1,523 | `21ca262fce27eb126087b76e82cec438f9ad8a642cf1b50f8c4c3cf1d22bb31b` |
| `C:\orraea-odin-target\orthogonia-a001\orthogonia_a001_results.json` | 25,605 | `5fe0f2d8724a83ae5ad35e10edc4c81a5fcc70357ee1bd46e1a9af6c38966790` |
| `C:\orraea-odin-target\orthogonia-a001\spv\orthogonia_a001.spv` | 86,324 | `c06cfeb1933ef4611d27c0b4b29e14409ea34511e61118a1d8665685a78c62df` |
