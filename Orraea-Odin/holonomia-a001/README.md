# HOLONOMIA-A001 — Aharonov–Bohm Discrete Lattice Gauge Memory (`Z_256` & Non-Abelian `Q_8`)

**Campaign:** `holonomia-v01` · **Attempt:** `holonomia-a001`  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit` (exploratory research, not promoted or independently reviewed)

## Overview

`holonomia-a001` implements **Discrete Lattice Gauge Memory** on a `32×32` periodic torus (`1,024` vertices, `2,048` directed links = `2,048 B` footprint) for both the **Abelian byte group $\mathbb{Z}_{256}$** and the **Non-Abelian Quaternion group $Q_8 = \{\pm 1, \pm i, \pm j, \pm k\}$**, in strict zero-float, zero-heap, zero-`do` Odin.

Memory lives strictly in **gauge-invariant closed-loop holonomies** (plaquette fluxes and global zero-curvature torus homology cycles), never in raw RAM addresses:
- **Zero-Key Self-Camouflaging Memory:** Every tick applies 1,024 fresh random local vertex gauges ($U_{ij} \mapsto g_i U_{ij} g_j^{-1}$), mutating `99.60%` ($255/256$) of all 2,048 physical RAM bytes into uniform random noise while keeping all stored secrets `100%` intact and readable with **zero decryption key**.
- **Constructive Spanning-Tree Zero-Leakage:** Any spanning tree covering all `1,024` vertices (`1,023` edges) can be gauge-fixed identically to `0`, proving information-theoretically that stealing any acyclic edge set leaks `0` bits.
- **Discrete Stokes' Theorem (Dead-Crater Perimeter Readout):** Wiping all `60` interior edges of a `6×6` crater still permits exact recovery of the total trapped flux strictly from the intact outer perimeter.
- **Non-Abelian $Q_8$ Route-Proving & Curvature Forgery Syndrome:** Parallel transport around non-Abelian fluxes distinguishes North vs South routes and circling order (`[i, j] = -1`), while local `2×2` plaquette curvature pinpoints any single poisoned link (`1,000 / 1,000`).

## Source Modules (`src/`)

| File | Role | Key ABI |
| --- | --- | --- |
| [hol_groups.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/src/hol_groups.odin) | Exact $\mathbb{Z}_{256}$ and Non-Abelian $Q_8$ Cayley table, inverses, and 5 conjugacy classes | `HOLO_N = 32` |
| [hol_z256_grid.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/src/hol_z256_grid.odin) | `32×32` $\mathbb{Z}_{256}$ gauge grid, Dirac-string flux planting, zero-curvature torus homology, vertex camouflage, spanning-tree zero gauge-fixer, Stokes perimeter loop, single-edge forgery localizer | `Gauge_Z256` (`2,048 B`) |
| [hol_q8_grid.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/src/hol_q8_grid.odin) | `32×32` Non-Abelian $Q_8$ gauge grid, conjugacy-invariant Wilson loops, parallel transport, single-edge curvature localizer | `Gauge_Q8` (`2,048 B`) |
| [hol_audit.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/src/hol_audit.odin) | Crater interior wiper, camouflage RAM-mutation counter, North-vs-South route-proving comparator | Zero-float pure procedures |

## Verification Harness & Reproduction

- Unit tests (`8/8` PASS): [tests/hol_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/tests/hol_test.odin)
- 6-crucible confirmation CLI: [cli/main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/cli/main.odin)
- Independent Python oracle (hygiene, dual-run SHA-256, independent $SU(2)$ matrix witness for $Q_8$): [oracles/check_hol_a001.py](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/oracles/check_hol_a001.py)
- Build & verification script (outputs exclusively in `C:\orraea-odin-target\holonomia-a001\`): [build-holonomia-a001.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/build-holonomia-a001.ps1)

```powershell
& "C:\code land\clean-rust\Orraea-Odin\holonomia-a001\build-holonomia-a001.ps1"
```

## Companion Reports

- [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/RESULTS.md) — exact 6-crucible scoreboard and dual-run SHA-256
- [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/NEGATIVE-RESULTS.md) — honest limits: full-snapshot closed-loop readability, Stokes aggregate-charge nullspace, non-Abelian conjugacy-class reduction, logical torus string blindness ($d=32$), and Gauss-law compensating anti-flux
- [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/holonomia-a001/INSPECTION-AND-CLEANUP.md) — preflight audit, post-implementation inspection, and open boundaries
