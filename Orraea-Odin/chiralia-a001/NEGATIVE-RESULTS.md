# CHIRALIA-A001 — Negative Results, Topological Ceilings & Wire Tradeoffs

Every hard physical limit and wire-engineering tradeoff observed in `CHIRALIA-A001` is documented explicitly here.

## 1. Percolation Guillotine Cutoff (`d = 16 / 16` → `0 / 8` Delivered, `8 / 8` U-Turn)

Topological crater immunity survives up to `d = H - 1` (`15 / 16` = 93.75% of the slab height cut away, leaving a 1-cell-thin bridge), **but fails discontinuously to `0%` the instant a crater severs the slab all the way across (`d = H`)**:
- When top and bottom boundaries merge across a full-height cut, the chiral edge state follows the crack straight down to the opposite boundary and U-turns back toward the source (`8 / 8` backscattered onto the return lane).
- **Wire implication:** Protecting against catastrophic damage requires keeping bulk height $H$ larger than maximum single-event crater diameter (topological armor scales with bulk thickness, not wire thickness).

## 2. Exact Linear Detour Latency Tax (`Δ_latency = crater_depth` Cycles)

Crater detouring is lossless and automatic, **not** zero-latency:
- Every depth-$d$ crater cut into a boundary adds exactly **`+d` Floquet cycles** to travel time (`d = 0 → 9 cyc`, `d = 6 → 15 cyc`, `d = 15 → 24 cyc`; triple craters of depths `5, 7, 4` add `5 + 7 + 4 = +16` cycles: `13 → 29 cyc`).
- Recall `Liber Tessellarum` Law #3 (Transit-Skew Dominance): in tight real-time feedback loops where arrival-tick alignment matters, a deep crater detour shifts packet arrival phase by `+d` cycles unless downstream consumers synchronize on packet headers or cycle stamps.

## 3. Weak-Coupling Regime Inversion ($q < p$, $\theta < 45^\circ$): Reciprocal Beats Chiral

In the interfering Pythagorean wave regime (Crucible 5), the chiral schedule `E → N → W → S` does **not** dominate at all coupling angles:
- For $q > p$ ($\theta > 45^\circ$): Chiral beats Reciprocal by `+1,000,000 ppm` at `(0,1,1)`, `+388,224 ppm` at `(5,12,13)`, and `+178,071 ppm` at `(3,4,5)`.
- For $q < p$ ($\theta < 45^\circ$): **Reciprocal beats Chiral** by **`+92,707 ppm`** at `(4,3,5)` (`499,415` vs `406,708 ppm`) and **`+28,932 ppm`** at `(12,5,13)` (`181,820` vs `152,888 ppm`), because the weak bond swap cannot sustain tight bulk cyclotron localization and the reciprocal `E → W` step transports amplitude directly along the horizontal axis.
- **Implication:** As a digital wire tile, `CHIRALIA` belongs strictly at the **fixed point `(0, 1, 1)`** (bit-exact, 100% crater detour, 0% bulk leak) or strong-coupling regime ($q \gg p$).

## 4. Anderson Disorder Attenuation Away From the Fixed Point

While the fixed point `(0, 1, 1)` is **100.00% immune** to arbitrary random $\mathbb{Z}_4$ on-site phase disorder (`1,000,000 ppm` across all 32 maps), interfering wave regimes lose substantial amplitude to bulk scattering under full-grid $\mathbb{Z}_4$ disorder:
- `(5, 12, 13)`: drops from `673,645 ppm` (clean) → `384,824 ppm` mean under $\mathbb{Z}_4$ disorder (still `2.63×` above Reciprocal's `146,285 ppm`).
- `(3, 4, 5)`: drops from `551,717 ppm` (clean) → `96,139 ppm` mean under $\mathbb{Z}_4$ disorder (still `3.44×` above Reciprocal's `27,951 ppm`).

## 5. Sublattice-Parity Port Alignment Constraint

In the bipartite RLBL 4-phase wire, **only one sublattice parity (`A` or `B`) on each boundary carries the chiral edge mode**; the opposite parity stays trapped in a 1-cycle boundary-adjacent bulk orbit:
- Top boundary of `dom = +1`: `B`-sites (`(0, odd c)`) move West at 2 cells/cycle; `A`-sites (`(0, even c)`) oscillate locally in place.
- Bottom boundary of `dom = +1` (and upper lane of interior `split_r` wall): `A`-sites move East at 2 cells/cycle.
- **Wire seam rule:** Any `TILEWIRES` / `AXON` adapter injecting into `CHIRALIA` must dock strictly onto the active chiral sublattice parity (even/odd checkable at compile/DRC time), or packets will sit trapped in place at the launch port.

## 6. Footprint & Qualification Boundary

- A `32×32` 64-bit packet grid (`Wire_Grid64`) occupies `8,192 B` (`+ 1,024 B` `Domain_Map`) — far larger than a 1D `64 B` `AXON` chord. It only pays for itself when 2D spatial crater resilience, bulk crosstalk shielding, or programmable 2D domain-wall routing is required.
- All results are **`proposed` / `HOLD` / `ai_only_self_audit`**; no live `TILEWIRES` / creature integration has been performed yet.
