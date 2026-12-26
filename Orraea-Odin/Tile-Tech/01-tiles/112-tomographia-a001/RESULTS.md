# TOMOGRAPHIA-A001 · PHYSIS · MYCELIUM · Results Receipt
## The Slime Mold Observatory (Five-Crucible Reconstruction & Measurement-Disturbance Suite)

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `tomographia-a001` (strictly standalone under `Orraea-Odin/tomographia-a001/`; `071-physis` and `physis-a002..a004` untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `det_ok=true`, `origin_root=0x4314d833b82e36be`, `neg_clamps=0`, `elapsed=299.92 ms`, `TOMOGRAPHIA_A001_ORACLE_OK=True`

---

## 1. `T0` · Silent Spectroscopy (`L0` + `L1`: Exact Discrete Second-Difference Identity)

Using **only** scalar aggregate excess mass $M(n) = \sum_e [m_e - n]_+$ during silent unit-decrement relaxation, reconstructed $h(n) = M(n-1) - 2M(n) + M(n+1)$ across all `108` excess-permeability bins:

| Tissue Class | `L0` Detected (Expected) | $M(0)$ | Nonzero Bins | `L1` Histogram L1 Error |
| --- | :---: | ---: | ---: | ---: |
| `COLD` | `false` (`false`) | `0` | `0` | **`0`** |
| `POINT` | `true` (`true`) | `3,118` | `11` | **`0`** |
| `STRIPE_H` | `true` (`true`) | `4,928` | `14` | **`0`** |
| `PLANE_H` | `true` (`true`) | `4,760` | `21` | **`0`** |
| `CROSSED_AB` | `true` (`true`) | `6,893` | `27` | **`0`** |
| `RANDOM` | `true` (`true`) | `9,258` | `35` | **`0`** |

**`6/6` exact `L0` and `0 / 648` bin errors on `L1`.**

---

## 2. `T1` · Indistinguishable Memories (Spectroscopy Nullspace vs. Boundary Tomography)

Three pairs with **identical permeability histograms** ($h_A \equiv h_B$) and **identical relaxation curves** ($M_A(n) \equiv M_B(n)$) yet distinct spatial layouts:

| Pair | `hist_L1` | `M(n)_L1` | True `spatial_L1` | Boundary-Only `boundary_L1` |
| --- | ---: | ---: | ---: | ---: |
| `PAIR0_TRANSPOSE (H vs V)` | `0` | `0` | `3,412` | **`22,938`** |
| `PAIR1_SCRAMBLE (H vs Shuf)` | `0` | `0` | `4,686` | **`28,040`** |
| `PAIR2_SHIFTED (Top vs Bot)` | `0` | `0` | `3,162` | **`35,012`** |

Aggregate silent spectroscopy is **100% blind** to all three pairs (`M_curve_diff = 0`); boundary-only tomography breaks the nullspace cleanly on **3/3** pairs.

---

## 3. `T2` · Boundary Tomography (`60` Blind Tissues: Frozen vs. Living Measurement Disturbance)

Internal `(kh, kv)` strictly hidden; perimeter-only excitation and readout (`6` classes × `10` seeds):

| Probe Regime | `L0` (`/60`) | `L2` Orient (`/60`) | `L2` Quad (`/50`) | `L3` 6-Way Class (`/60`) | Mean Disturb L1 | Max Disturb L1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **`FROZEN_PROBES`** | `56/60` (`93.3%`) | `34/60` (`56.7%`) | **`46/50` (`92.0%`)** | `30/60` (`50.0%`) | **`0`** | **`0`** |
| **`LIVING_PROBES`** | `60/60` (`100%`) | `30/60` (`50.0%`) | **`12/50` (`24.0%`)** | `30/60` (`50.0%`) | **`6,905`** | **`10,839`** |

**Key Finding:** `L0`, `L2_quad`, `L2_orient`, and `L3` cleanly separate in difficulty, and probing a **living** medium (`disturb_L1 = 6,905`) collapses quadrant localization from **`92.0% → 24.0%` (chance!)** as the probe waves carve new scars over the memory they are trying to read.

---

## 4. `T3` · Acquired Observation (`96` Blind Tissues, Matched Budget `B = 4` Probes)

Blind joint recovery of Orientation (`H` vs `V`) and Band (`LOW 0..3` vs `HIGH 4..7`):

| Policy (`B = 4`) | Frozen Orient | Frozen Band | **Frozen Joint** | Living Orient | Living Band | **Living Joint** | Living Disturb L1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `FIXED` | `48/96` (`50.0%`) | `72/96` (`75.0%`) | `48/96` (`50.0%`) | `48/96` (`50.0%`) | `72/96` (`75.0%`) | `24/96` (`25.0%`) | `6,346` |
| `RANDOM` | `60/96` (`62.5%`) | `71/96` (`74.0%`) | `53/96` (`55.2%`) | `56/96` (`58.3%`) | `52/96` (`54.2%`) | `36/96` (`37.5%`) | `6,284` |
| **`ADAPTIVE`** | **`96/96` (`100%`)** | **`96/96` (`100%`)** | **`96/96` (`100.0%`)** | **`96/96` (`100%`)** | **`48/96` (`50.0%`)** | **`48/96` (`50.0%`)** | `6,076` |

**Classical Measurement-Disturbance Hierarchy:** On frozen matter, `ADAPTIVE` achieves **`96/96` (`100%`)** (`+44.8 pp` over Random, `+50.0 pp` over Fixed). On living matter, Probes 1–2 still diagnose orientation at **`96/96` (`100%`)**, but their wave energy overwrites the finer band memory (`disturb = 6,076`), dropping `band` from `96/96 → 48/96` (while `ADAPTIVE` still leads `48/96 > 36/96 > 24/96`).

---

## 5. `T4` · Physarum Correspondence (Gradient-Driven `PHYSIS` vs. Flux-Driven `TERO`)

| Faculty | `PHYSIS_GRADIENT` ($\|\Delta u_e\| \ge 16$) | `TERO_FLUX` ($\|Q_e\| = (K_e\|\Delta u_e\|)\gg 9 \ge 2$) | Scientific Meaning |
| --- | --- | --- | --- |
| `G1` Cold vs. Primed Carving (`k_min = 4 / 16`) | `4 / 4` | **`1 / 3`** | **Tero cold-start barrier:** low $K_{\min}$ chokes flux $Q$. |
| `G4` Single-Path Facilitation (`u == 0`) | `6p → 5p` | `64p → 64p` (unreached) | Flux-driven point source fails to break out alone. |
| `G4b` Exact Transpose Symmetry (`SYM`) | `sym_def = 0` | `sym_def = 0` | Both laws strictly transpose-equivariant. |
| `G4b` Narrow Stripe (`STRIPE_H`) | `dK = -486` | `dK = -513` | **Both** exhibit transverse-leakage inversion! |
| `G4b` Plane-Wave Anisotropy (`PLANE_H`) | `dK = +1,060` (`A=4p` vs `B=5p`, `1.25×`) | `dK = +926` (**`A=3p` vs `B=7p`, `2.33×`**) | **Tero delivers `2.33×` sharper directional contrast.** |
| `COLLISIO` Silent Collision (`diag / lturn`) | `7p → 6p` / `5p → 4p` (`refr = 278`) | **`64p → 5p` / `64p → 4p` (`refr = 466`)** | **Tero turns silent collision into an all-or-nothing digital gate** (`UNREACHABLE → 4–5p`) with **`1.68×` stronger Ghost Refraction**! |

---

## 6. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/tomographia-a001/src/tm_types.odin` | `4,661` | `eb422459240b41d51cbdb372850b72882db2456fdc31c2aab280a890bfd243d4` |
| `Orraea-Odin/tomographia-a001/src/tm_crucibles.odin` | `28,994` | `452f7e4795fde7104c1fbbe27e59aa5aabd9b1a3c3b48fb63a3cd595ad65bc00` |
| `Orraea-Odin/tomographia-a001/cli/main.odin` | `6,756` | `70d442067b333a3b3509a588e504573ddfad33d348559b9f79845fdccb4d7c57` |
| `Orraea-Odin/tomographia-a001/oracles/verify_tm1.py` | `2,226` | `adfe3556541ef0b85e6f3cf10f2a6f0d0e766aba7eb4af3346566a3e591972d7` |
| `Orraea-Odin/tomographia-a001/build_and_run.ps1` | `1,837` | `e65f80ffe872a191c79c3e1d25823512f1551c0797541b80d1a9335e5501b286` |
| `C:/orraea-odin-target/tomographia-a001/tomographia_a001_results.json` | `2,124` | `d8bfb824ce7cd15f8a11084724534f4ce4762f0930072ff066be91e7a12ec316` |
