# Proposed Next Expedition (`DESIGN_ONLY` — Execution Held Pending Owner GO)

> [!IMPORTANT]
> **Status:** `DESIGN_ONLY` · `execution_authorized: false` · `qualification: HOLD` · Not an executed run result.

## 1. Scientific Lesson from `III-H1` + `III-DYN`

Across two complete, verified stages (`III-H1` and `III-DYN`), we have rigorously bounded single-matrix cross-seed transplantation on frozen `PlasticCTMFastPW64`:
- **What works cleanly:** Same-checkpoint adaptive separation (`D11_Recip_Clean_P`: `+22–29pp` new resolved gain, `0` step-0 clips, preserving `H0`), and same-evaluation-interface static `H0` compilation (`D01, D02, D05`).
- **What has reached diminishing scientific returns:** Further attempts to solve `min ||L_R(p_0 + U n) - t_D||` inside a single `16 x 16` matrix `P` under hard `||P|| <= 4.0` radius across independently trained seeds (`20261204 <-> 20261205`). Even when pre-activation core dynamics (`W_{R,P} P z_R`, `h_1`, `e_post`) move monotonically closer to native recipient traces (`+25.7%–28.3%` Check reduction; `0.91 -> 0.46` `e_post` L2 reduction), `H0`-forced `p_0` plus norm-sphere exhaustion breaks `Delta P` plasticity (`69%–77%` step-0 clipping) and leaves closed-loop `B1` stalled (`~0.36 TV`).

## 2. Two Separate, Non-Swarm Follow-Up Paths Proposed

### Track A (`FPI-00 · Stage III-C`, Same-Host Adaptive State Compression)
Does NOT depend on cross-host transplantation and can run immediately on frozen seeds (`20261204`, `20261205`) under `<= 2` threads:
- Test exact rank-`r` / norm-controlled compression of same-host `P_pref` inside the host's native coordinates (`r in {4, 8, 16, 32, 64}`) on `Pop_K_Canon_216` & `Pop_G_Coord_85` (`Resolving` & `Redundant`).
- Measure the Pareto frontier of **(bytes transmitted, H0 fidelity, future B4 adaptive gain, step-0 clipping rate)** and test explicit low-norm regularization (`||P_c|| <= 2.5`) so adaptive headroom is preserved alongside `r=10` reader modes.

### Track B (Host-Independent Architectural / Plasticity Seam Design Study — `DESIGN_ONLY`)
To enable true adaptive portability across distinct trained hosts in a future architecture family (no new fits in `III-DYN`), decouple the three currently entangled roles inside `P`:
1. **Canonical/Equivariant Plastic Coordinates** (removing arbitrary `G_{in}, G_{out}` gauge incompatibility and avoiding `||p_0|| -> 4.0` norm inflation);
2. **Additive Update Law vs Multiplicative Rescaling Clip (`apply_P_delta_update`)** or **Reader-Aware Plastic Residual** (`(I - P_R^+ P_R)` vs full `P z` target so `H0` read-out coordinates do not distort `W_{R,P}` recurrence);
3. **Carry Donor Epistemic Runtime (`exact GF(3)` `30`-byte sufficient state)** explicitly as an architectural comparator where `H0` portability requires minimal state without fragile hidden-state transplantation.
