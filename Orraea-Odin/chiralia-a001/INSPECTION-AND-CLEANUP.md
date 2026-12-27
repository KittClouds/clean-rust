# CHIRALIA-A001 — Mandatory Inspection & Cleanup Receipt

**Campaign:** `chiralia-v01` · **Attempt:** `chiralia-a001`  
**Audit Standard:** Repository `AGENTS.md` Mandatory Preflight, Post-Implementation, Cleanup & Adversarial Self-Review  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Preflight Inspection & Physics Corrections

- Audited `Orraea-Odin/` and confirmed zero existing `chiralia` / Floquet topological edge wire tiles.
- **Preflight physics correction #1 (RLBL phase transition claim):**
  - *Finding:* Before coding, I initially hypothesized that bare RLBL without sublattice potential switched from $W=1$ to $W=0$ at $\theta = \pi/4$. Preflight Python simulation immediately caught that bare 4-phase RLBL still transmits `40.7%–55.9%` at `(4, 3, 5)`, whereas reordering two of the four identical bond phases (`E → N → W → S` vs `E → W → N → S`) creates the true clean `W=1` vs `W=0` matched-bond control AND reveals the real empirical crossover at $q > p$ vs $q < p$ ($\theta = 45^\circ$).
  - *Action:* Implemented the exact matched-bond `CHIRAL_ENWS` vs `RECIPROCAL_EWNS` control and measured all 5 Pythagorean regimes honestly, including the two weak-coupling regimes where Reciprocal beats Chiral (`-92,707 ppm` and `-28,932 ppm`).
- **Preflight physics correction #2 (Collision-free interior domain-wall matching):**
  - *Finding:* Naively flipping chirality per cell without gating cross-domain bonds allows two $A$-sites on opposite sides of a domain wall to claim the same $B$-site simultaneously, breaking unitarity.
  - *Action:* Enforced strict same-domain bond activation (`dom[r][c] == dom[r2][c2] != 0`), guaranteeing a 100% disjoint perfect matching (exact bijection & `0 ppm` norm drift) across arbitrary `+1 / -1` programmable domain walls and craters.

## 2. Post-Implementation & Adversarial Self-Review

- Verified all 4 `src/*.odin` files have **`0` floats, `0` `do`, `0` heap allocations**.
- Verified independent Python floating-point complex QM (`cmath`) simulation matches Odin's fixed-point `Q28` integer engine across all 10 Chiral + Reciprocal wave regimes to **`max_diff = 0 ppm`** (and `0 ppm` norm drift across all 96 Anderson disorder runs).
- Verified the honest percolation boundary (`d = 0..15` delivers `8/8` even across a 1-cell bridge; `d = 16` guillotine drops discontinuously to `0/8` with `8/8` U-turn backscatter), exact linear detour latency tax (`+d` cycles), and sublattice-parity injection rule — all documented in [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/NEGATIVE-RESULTS.md).

## 3. Cleanup & Final Verification

- Verified zero binaries, `.pdb`, `.obj`, or scratch artifacts inside `Orraea-Odin/chiralia-a001/`; all outputs live strictly under `C:\orraea-odin-target\chiralia-a001\`.
- Full build & verification (`build-chiralia-a001.ps1`):
  - `8/8` Odin unit tests PASS (`42.52 ms`, `0` leaks)
  - Dual-run byte-for-byte SHA-256 identity: `176ded53dd2a6f613a7524f91a8950d193a7d2b2c9d8b6d57e1f7c741071fda7` (`0.127–0.133 s/run`)
  - Independent Python oracle + 10-regime `cmath` cross-check: **ALL CHECKS PASSED (`0` mismatches)**

## 4. Open / Unresolved Boundaries

1. Benchmarking `CHIRALIA` directly as a drop-in wire organ inside a `TILEWIRES` / `HEPHAESTUS` creature tournament (against `AXON` and `TUBULINA` under crater/node-kill habitats) remains an open next step.
2. Adding a bit-packed 1-bit-per-cell `Planes32` (`128 B`) binary chiral bus variant (64× smaller than `Wire_Grid64`'s `8 KiB`) would make `CHIRALIA` ultra-compact for L1-cache creature wiring.
3. Qualification remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
