# PHYSIS-A003 · Negative Results & Geometric Boundaries

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `physis-a003` · **Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

---

## 1. Narrow 1-Row Horizontal Excitations Carve *Perpendicular* Anisotropy (`G4b_STRIPE_H` & Spaced Beacon)

- **Observed Negative Result (First Attempts):** Both a narrow 1-row staggered horizontal stripe (`(0,0..3)`, `dK = -360`) and a narrow 1-row spaced beacon (`(0,0) -> (0,2) -> (0,4)`, `dK = -439`) carved **greater vertical permeability than horizontal permeability** (`K_v > K_h`) and yielded **no net longitudinal speedup** (`A(hor) = 6 == B(ver) = 6`, actually *slower* than symmetric point-source `5`!).
- **Exact Mechanism:** Under gradient-driven carving ($\Delta K_e \propto \mathbf{1}[|\nabla_e u| \ge \theta]$), a narrow 1-row ridge has small longitudinal gradient along the hot row and a large *transverse* gradient into the adjacent cold row, softening vertical seams that leak probe energy sideways.
- **Condition for Acquired Longitudinal Orientation:** Achieving `K_h > K_v` and `A < B` requires a **transversely coherent wavefront** (`G4b_PLANE_H`, rows `0..3` at `col 0`) where $\nabla_y u \equiv 0$ inside the band suppresses sideways carving (`dK = +789`, `A = 5 < B = 6 < C = 7`).

## 2. Finite Memory Lifetime & Complete Relaxation

- Anisotropic memory is strictly transient under `s_relax = 7`: at `+32t` extra rest (`89t` silent), `dK` drops from `+789 → +312` (`A = 6 < B = 7 == C = 7`); by `+96t` extra rest (`153t` silent), `dK = 0` and all probes return to the cold isotropic baseline (`A = B = C = 7`).

## 3. Fano-21 Small-Diameter Noise Ceiling Persists Under Monotone Shift

- Even after fixing Fano-21 to provably monotone `>> 10` (`6 × 112 / 1024 = 0.65625 <= 1`, `neg_clamps = 0`), both coherent and matched-energy random noise still saturate `maxK = 112` on the compact `N = 8` graph, reaffirming `physis-a002`'s finding that small-diameter graphs require Oobleck bulk shear-thickening for white-noise separation.
