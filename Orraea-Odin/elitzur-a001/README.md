# ELITZUR-A001 — Interaction-Free Zeno Bomb Tester & Counterfactual Channel

**Campaign:** `elitzur-v01` · **Attempt:** `elitzur-a001`  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit` (exploratory research, not promoted or independently reviewed)

## Overview

`elitzur-a001` implements **Interaction-Free Measurement (IFM)**, the **Kwiat 1995 $N$-Cycle Quantum Zeno Bomb Tester**, **Salih–Li–Al-Amri–Zubairy (SLAZ 2013) Chained Quantum Zeno Counterfactual Communication**, and a **low-scar living-gel sensing benchmark** directly aimed at `PHYSIS`/`TOMOGRAPHIA`'s Zero-Scar Wall — all in **zero-float, zero-heap, zero-`do` exact integer Pythagorean arithmetic**.

Every beam-splitter angle $\theta_N \approx \pi/(2N)$ for $N \in \{2, 4, 8, 16, 32, 64, 128, 256\}$ is realized by a compile-time asserted exact integer Pythagorean triple $(p, q, s)$ satisfying $p^2 + q^2 = s^2$, evolved over `Q30` fixed-point integer amplitudes with `i128` intermediates:
- **`src/*.odin` hygiene:** `4` files, `0` floats, `0` `do`, `0` heap allocations
- **Analytical float cross-check:** `0 ppm` discrepancy across all 8 Zeno ladder rungs, all 4 SLAZ scaling regimes, and all 7 semi-transparent opacity levels

## Source Modules (`src/`)

| File | Role | Key ABI |
| --- | --- | --- |
| [elz_pythag.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/src/elz_pythag.odin) | Exact compile-time verified Pythagorean splitters (`N=2..256`), exact Pythagorean phase-jitter steps (`2.86°/5.72°/11.42°`), `Q30` real/complex rotations, integer `isqrt_u128` | `ELZ_SHIFT = 30`, `Pythag_Splitter` (`32 B`) |
| [elz_zeno.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/src/elz_zeno.odin) | Classic 1993 EV Mach–Zehnder, Kwiat 1995 $N$-cycle Zeno bomb tester (opaque & semi-transparent), arm phase-decoherence engine, Monte Carlo minefield sweeper | Exact `total_ppm = 1,000,000` conservation |
| [elz_counterfactual.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/src/elz_counterfactual.odin) | SLAZ (2013) nested outer-`M` / inner-`N` chained Zeno cavities + 64-bit counterfactual word transmitter with explicit abort/retry accounting | `SLAZ_Outcome`, `Counterfactual_Tx_Result` |
| [elz_physis_probe.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/src/elz_physis_probe.odin) | Low-scar living `PHYSIS`-style gel sensor comparing Classical Direct Probing vs EV vs Zeno on 256 scar-sensitive cells | `Gel_Probe_Stats` |

## Verification Harness & Reproduction

- Unit tests (`8/8` PASS): [tests/elz_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/tests/elz_test.odin)
- 6-crucible confirmation CLI: [cli/main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/cli/main.odin)
- Independent Python oracle (hygiene, dual-run SHA-256, analytical float cross-check): [oracles/check_elz_a001.py](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/oracles/check_elz_a001.py)
- Build & verification script (outputs exclusively in `C:\orraea-odin-target\elitzur-a001\`): [build-elitzur-a001.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/build-elitzur-a001.ps1)

```powershell
& "C:\code land\clean-rust\Orraea-Odin\elitzur-a001\build-elitzur-a001.ps1"
```

## Companion Reports

- [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/RESULTS.md) — exact 6-crucible tables, counterfactual 64-bit transfer, living-gel scar reduction, and dual-run SHA-256
- [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/NEGATIVE-RESULTS.md) — semi-transparent bomb failure curve, phase-decoherence finite-$N$ Goldilocks ceiling (`N* = 32`), SLAZ abort overhead, and classical-simulation physical boundary
- [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/elitzur-a001/INSPECTION-AND-CLEANUP.md) — preflight audit, post-implementation inspection, repairs, and open boundaries
