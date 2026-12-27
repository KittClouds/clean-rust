# CHIRALIA-A001 — Discrete Floquet Chiral Edge Wire (Zero-Float Topological Transport)

**Campaign:** `chiralia-v01` · **Attempt:** `chiralia-a001`  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit` (exploratory wire candidate, not promoted or independently reviewed)

## Overview

`chiralia-a001` implements the **Rudner–Lindner–Berg–Levin (RLBL) 4-phase Anomalous Floquet Topological Insulator** on a `32×32` bipartite lattice (`1,024` cells, 1:1 aligned with `QUANTSUGI-A003`, `LIQUITSUGI-A003`, and `PALINDROMIA-V3`) as a zero-float, zero-heap **topological wire candidate**.

Using ONLY 4 disjoint nearest-neighbor bond swaps per Floquet cycle (`E → N → W → S` for `dom = +1`; `E → S → W → N` for `dom = -1`), with zero routing tables and zero healing loops:
- **Bulk cells** orbit closed `2×2` plaquettes forever (`0` bulk-to-wire crosstalk).
- **Outer boundaries and programmable interior `+1 / -1` domain walls** carry strictly one-way, full-duplex 64-bit packet trains that automatically detour around arbitrary craters (`6×6`, `12×6`, triple craters, interior craters, even `15/16`-deep cuts leaving a 1-cell-thin bridge!) with **100.0% FIFO delivery and 0.0% backscatter**.
- **Non-commutative operator order law:** Reordering two of the exact same four bond phases from cyclic chiral `E → N → W → S` ($W = 1$) to reciprocal `E → W → N → S` ($W = 0$) collapses fixed-point crater delivery from **`16/16` → `0/16`**.
- **Pythagorean wave interference:** Fixed-point `Q28` integer complex wave evolution using exact Pythagorean unitary triples `(p, q, s)` ($p^2 + q^2 = s^2$) matches independent floating-point complex QM (`cmath`) to **`0 ppm`** across all 10 regimes and exposes the exact $q > p$ vs $q < p$ ($\theta = 45^\circ$) topological advantage crossover.

## Source Modules (`src/`)

| File | Role | Key ABI |
| --- | --- | --- |
| [chi_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/src/chi_types.odin) | `32×32` domain mask (`0` dead, `+1` CW, `-1` CCW), 64-bit packet grid, Q28 `Zi64` wave grid, `Z_4` disorder map, Pythagorean bond presets | `Domain_Map` (`1 KiB`), `Wire_Grid64` (`8 KiB`), `Wave_Grid` (`16 KiB`) |
| [chi_packet_wire.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/src/chi_packet_wire.odin) | Bit-exact 64-bit chiral packet stepper (forward & exact time-reversal), FIFO packet streamer, bulk-to-wire crosstalk meter | Zero-rounding exact bijection |
| [chi_wave_floquet.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/src/chi_wave_floquet.odin) | Fixed-point `Q28` Pythagorean unitary wave engine + random `Z_4` Anderson phase disorder + norm-conservation & crater-transport auditor | `WAVE_SHIFT = 28`, `0 ppm` drift |
| [chi_domain_router.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/src/chi_domain_router.odin) | Crater slabs, programmable double-lane interior domain walls, S-bend interior wire painter | Pure 1-bit domain mask routing |

## Verification Harness & Reproduction

- Unit tests (`8/8` PASS): [tests/chi_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/tests/chi_test.odin)
- 6-crucible confirmation CLI: [cli/main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/cli/main.odin)
- Independent Python oracle (hygiene, dual-run SHA-256, 10-regime `cmath` wave cross-check): [oracles/check_chi_a001.py](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/oracles/check_chi_a001.py)
- Build & verification script (artifacts exclusively in `C:\orraea-odin-target\chiralia-a001\`): [build-chiralia-a001.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/build-chiralia-a001.ps1)

```powershell
& "C:\code land\clean-rust\Orraea-Odin\chiralia-a001\build-chiralia-a001.ps1"
```

## Companion Reports

- [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/RESULTS.md) — exact 6-crucible tables, percolation curve, wave crossover, Anderson disorder, and dual-run SHA-256
- [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/NEGATIVE-RESULTS.md) — percolation guillotine wall, linear crater detour latency tax, weak-coupling $q < p$ inversion, disorder attenuation away from fixed point, and sublattice-parity injection constraint
- [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/chiralia-a001/INSPECTION-AND-CLEANUP.md) — preflight RLBL phase audit, post-implementation inspection, and open wire-integration questions
