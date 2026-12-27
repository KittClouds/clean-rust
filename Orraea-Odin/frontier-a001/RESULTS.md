# FRONTIER-A001 · Results Receipt

- **Campaign:** `frontier-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review Kind:** `ai_only_self_audit`
- **Scope:** Standalone pure-integer Odin crucible testing three frontier hypotheses across frozen Orrænix tile mechanisms: (`F1`) Autonomous Cycle Invention without a traveling teacher, (`F2`) 1-Bit Rademacher OPZO training of non-differentiable Granularia diffusion + Zero-Weight Resolution Multiplexing, and (`F3`) Elitzur Pythagorean Zeno Ghost Tomography on a real living 8×8 CFL-safe Physis gel. All prior/frozen donors untouched.
- **Hygiene & Determinism:**
  - `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - `odin test`: **4/4 PASS** (`2.81 s`, `0` memory leaks, `-disallow-do`)
  - Binary: `C:\orraea-odin-target\frontier-a001\frontier_a001.exe` (`900.27 ms`, `81,058,084` integer ops, `det_ok = true`, `origin_root = 0x7398b4ab502f3539`)
  - Independent Python Oracle: `FRONTIER_A001_ORACLE_OK = true`, `dual_run_json_sha256 = eb5811628d3f7b07332976d5a2b4ec843c99c944ee7a9923eb08110ca2c56bd0`

---

## F1 · Autonomous Cycle Invention (The `R1` Boss Fight — Zero Traveling Teacher, `status = 1`)

Cold uniform $K_7$ (`K = 8`) with **zero self-hold** (`u_next[j] = in_flux[j]`), strict CFL (`row_sum <= 1000 < 1024`, `neg_clamps = 0`), `wave_sum_postrest = 0`. Zero sequential `0→1→...→0` drive is ever supplied — `A2` receives ONLY a delayed scalar 4-class separability reward at `gap = 12` and is then tested **out-of-horizon** at unseen `gap = 4, 8, 16, 24`:

| Arm | Total Mass | Top-7 Mass | Hot (`>=512`) | Max Cyc | Closed | Gap 4 | Gap 8 | Gap 12 (Train) | Gap 16 (Unseen) | Gap 24 (Unseen 2×) | Sep@24 |
| :--- | ---: | ---: | ---: | ---: | :---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `F1_A0_COLD_K7` | 336 | 56 | 0 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 |
| `F1_A1_UNSUPERVISED_NOISE` | 336 | 56 | 0 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 |
| **`F1_A2_OPZO_INVENTED_K7`** | **6,989** | **5,351** | **5** | **3** | **`true`** | **1,000** | **1,000** | **1,000** | **1,000** | **1,000** | **855** |
| `F1_A3_OPZO_DAG_LOCKED` | 336 | 56 | 0 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 |
| `F1_A4_SYMMETRIC_CTL` | 336 | 56 | 0 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 |
| `F1_A5_SCRAMBLED_16X` | 6,989 | 5,351 | 5 | 1 | `false` | 999 | 837 | 585 | 509 | 420 | 115 |

**What `A2` Invented Without a Blueprint (`invented_k`):**
- **3-Node Resonant Flywheel (`0 → 3 → 4 → 0`)** at maximal conductance **`[960, 960, 960]`** (all other outgoing edges from `{0, 3, 4}` pruned to `8`), plus **dual phase-shifted entry ramps** (`1 → 6 → 3` with `6 → 3 = 958`, `2 → 5 → 0` with `5 → 0 = 619`, and splitter `1 → 2 / 6`) that inject classes `1` and `2` into the shared 3-node flywheel at distinct phases/amplitudes.
- Independent Python replay confirms strict noiseless pairwise L1 separation across all unseen gaps: `gap4 = 6,628`, `gap8 = 4,743`, `gap12 = 3,407`, `gap16 = 2,405`, `gap24 = 1,193`.

---

## F2 · Glasswing-OPZO × Granularia & Zero-Weight Resolution Multiplexing (`status = 1`, `neg_clamps = 0`)

### F2a · 1-Bit Rademacher OPZO vs. Matched-Budget Random on Non-Differentiable 3×3 Integer Diffusion
| Method | 2-In Rigid `tau=1/0` (`A=64`) | Natural `XOR` (`A=32, tau=7`) | 3-In `MAJ` (`0xE8`) | 3-In `PARITY` (`0x96`) | Total Evals |
| :--- | ---: | :---: | ---: | ---: | ---: |
| `M0_RANDOM_MATCHED` | 10 / 16 | `false` (3,200) | 8 / 8 | 7 / 8 | 29,927 |
| **`M1_RADEMACHER_OPZO`** | **12 / 16** | **`true` (2,382)** | **8 / 8** | **7 / 8** | **24,497** |

### F2b · Zero-Weight Resolution-Multiplexed Memory (`MUX0` Solved + Exact Rational Linear Impossibility Proof)
| Target | Solved | Rank Inv | Evals | Thresholds | `zA` | `zB` | `zC` |
| :--- | :---: | :---: | ---: | :---: | :---: | :---: | :---: |
| **`MUX0_XOR_AT_32__AND_AT_128_PROP`** | **`true`** | **`true`** | **2,945** | `(4, 16)` (4×) | **`[0, 5, 4, 3]` (XOR)** | **`[0, 15, -1, 16]` (AND)** | — |
| `MUX1_XOR_AT_32__OR_AT_64_PROP` | `false` | `true` | 6,400 | `(2, 4)` (2×) | `[0, 3, 3, 4]` | `[0, 8, 5, 7]` | — |
| `MUX2_XOR_AT_64__XNOR_AT_32_COMP` | `false` | `true` | 6,396 | `(5, -1)` | `[0, 6, 5, 4]` | `[0, 0, -3, 5]` | — |
| `MUX3_TRIPLE_XOR32_OR64_AND128` | `false` | `false` | 6,397 | `(3, 6, 12)` | `[0, 4, 4, 4]` | `[0, 10, 7, 7]` | `[0, 11, 1, 14]` |

**Sign-Flipping Superposition Defect Proof (`MUX0`, `K = [90, 39, 5, 108, 62, 4, 82, 112, 12, 34, 67, 39]`):**
- At `A = 32, tau = 4`: `z = [0, 5, 4, 3]` → $\Gamma(K, 32) = 3 - 4 - 5 + 0 = \mathbf{-6}$ (sub-additive) → **exact `XOR (0110)`**.
- At `A = 128, tau = 16` (**strictly 4× scaled threshold, zero weights changed**): `z = [0, 15, -1, 16]` → $\Gamma(K, 128) = 16 - (-1) - 15 + 0 = \mathbf{+2}$ (super-additive) → **exact `AND (1000)`**.
- Independent exact-rational Python linear diffusion (`fractions.Fraction`) on the **exact same `K`** gives `z_lin(32) ≈ [0.0, 3.17, -0.097, 3.073]` with $\Gamma_{\text{lin}} = 0$ and `z_lin(128) == 4 * z_lin(32)` identically — mathematically incapable of rank inversion or proportional-threshold switching.

---

## F3 · Elitzur × Living 8×8 Physis Ghost Tomography (`status = 1`, `cfl_ok = true`, `max_prob_err_ppm = 0`)

Three genuinely localized carved conduits (`hot = [16, 17, 27]` out of `112` seams, `theta_write = 64`, baseline functional transit `rx_before = 89`):

| Regime | Protocol | F1 (pm) | Hot Rec | Cold FP | Total Scar `dK` | Seams Scarred | Func Drift (ppm) | `rx` Before→After |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `RESONANT_BINARY` | `P0_CLASSICAL_HIGH` | 505 | 1,000 | 412 | 5,589 | 108 | 1,914,671 | `89 → 273` |
| `RESONANT_BINARY` | `P1a_STEALTH_CLEAN` | 1,000 | 1,000 | 0 | 0 | 0 | 0 | `89 → 89` |
| `RESONANT_BINARY` | `P1b_STEALTH_NOISY` | 579 | 849 | 225 | 0 | 0 | 0 | `89 → 89` |
| `RESONANT_BINARY` | `P2_EV1993_SINGLE`* | 982 | 1,000 | 11 | 398 | 27 | 1,369,592 | `89 → 264` |
| `RESONANT_BINARY` | `P3_ZENO_N16` | 1,000 | 1,000 | 0 | 133 | 12 | 558,687 | `89 → 116` |
| **`RESONANT_BINARY`** | **`P4_ZENO_N64`** | **1,000** | **1,000** | **0** | **0** | **0** | **0** | **`89 → 89`** |
| `RESONANT_BINARY` | `P5_ZENO_N64_JITTER6` | 819 | 1,000 | 89 | 41 | 3 | 209,264 | `89 → 85` |
| `CONTINUOUS_SEMITRANS` | `P0_CLASSICAL_HIGH` | 505 | 1,000 | 412 | 5,589 | 108 | 1,914,671 | `89 → 273` |
| `CONTINUOUS_SEMITRANS` | `P1a_STEALTH_CLEAN` | 993 | 987 | 0 | 0 | 0 | 0 | `89 → 89` |
| `CONTINUOUS_SEMITRANS` | `P1b_STEALTH_NOISY` | 522 | 801 | 268 | 0 | 0 | 0 | `89 → 89` |
| `CONTINUOUS_SEMITRANS` | `P2_EV1993_SINGLE`* | 938 | 934 | 15 | 549 | 31 | 1,321,054 | `89 → 231` |
| `CONTINUOUS_SEMITRANS` | `P3_ZENO_N16` | 933 | 1,000 | 42 | 270 | 16 | 1,133,732 | `89 → 199` |
| **`CONTINUOUS_SEMITRANS`** | **`P4_ZENO_N64`** | **909** | **1,000** | **52** | **125** | **7** | **489,982** | **`89 → 115`** |
| `CONTINUOUS_SEMITRANS` | `P5_ZENO_N64_JITTER6` | 786 | 1,000 | 125 | 162 | 14 | 674,911 | `89 → 155` |

*\*Note from adversarial oracle audit:* `P2_EV1993_SINGLE` runs `f3_zeno_eval(F3_SP_N2)` which applies the absorber on both cycles (`25.0%` IFM, `75.0%` boom, `0%` empty — 2-cycle Zeno rather than single-pass EV 1993's `25%/50%/25%`). Analytical single-shot absorption for `P4_ZENO_N64` opaque is `3.7824%` (`37,824 ppm`; `0/60` hits realized on this seed) and surges `5.06×` to `19.1242%` (`191,242 ppm`) at `50%` semi-transparent opacity.
