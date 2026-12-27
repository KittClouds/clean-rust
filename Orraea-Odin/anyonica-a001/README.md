# ANYONICA-A001 — Non-Abelian Anyons & Topological Braiding (Zero-Float Integer Engine)

**Campaign:** `anyonica-v01` · **Attempt:** `anyonica-a001`  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit` (exploratory research, not promoted or independently reviewed)

## Overview

`anyonica-a001` implements **exact zero-float non-Abelian topological braiding** for two distinct anyon species — **Ising / Majorana anyons** ($\sigma \times \sigma = 1 + \psi$) and **universal Fibonacci anyons** ($\tau \times \tau = 1 + \tau$) — coupled directly to a **2D integer spacetime worldline braid extractor** and a **non-Abelian braid memory vault**.

Every module in `src/*.odin` obeys strict zero-float, zero-heap, zero-`do` discipline:
- **`src/*.odin` hygiene:** `5` files, `0` floats, `0` `do`, `0` heap allocations
- **Square-root elimination in Fibonacci anyons:** Similarity rescaling by $D = \operatorname{diag}(1, \phi^{-1/2})$ (3-anyon qubit, metric $G_2 = \operatorname{diag}(1, \phi)$) and $D = \operatorname{diag}(1, 1, \phi^{-1/2})$ (4-anyon qutrit, metric $G_3 = \operatorname{diag}(1, 1, \phi)$) eliminates $\phi^{-1/2}$ from the $F$-matrix completely, placing every braid generator, state amplitude, Yang–Baxter identity, unitarity invariant, and measurement probability inside the 4-integer cyclotomic ring $\mathbb{Z}[\zeta_{10}] = \mathbb{Z}[\zeta]/(\zeta^4 - \zeta^3 + \zeta^2 - \zeta + 1)$.

## Source Modules (`src/`)

| File | Role | Key ABI |
| --- | --- | --- |
| [any_rings.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/src/any_rings.odin) | Exact Gaussian integers $\mathbb{Z}[i]$, exact cyclotomic ring $\mathbb{Z}[\zeta_{10}]$, and zero-float $\mathbb{Z}[\phi]$ rational ordering & ppm conversion | `Zi64` (`16 B`), `Zeta10` (`64 B`) |
| [any_ising.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/src/any_ising.odin) | 6-anyon Majorana/Ising 2-qubit topological computer (`U_k = ((1+i)/2)(I + i P_k)`), Bell concurrence witness, exact finite Clifford orbit BFS | `Ising_State` (`72 B`, auto-normalized dyadic `shift <= 1`) |
| [any_fibonacci.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/src/any_fibonacci.odin) | 3-anyon qubit (`dim=2`) & 4-anyon qutrit (`dim=3`) exact Fibonacci braiding over $\mathbb{Z}[\zeta_{10}]$, plus zero-float exhaustive short-braid gate synthesizer | `Fib2_State` (`128 B`), `Fib3_State` (`192 B`) |
| [any_worldline_2d.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/src/any_worldline_2d.odin) | 2D integer spacetime worldline builder, exact `i64` cross-product crossing/over-under extractor with Reidemeister-II cancellation, trajectory shaker, and non-topological geometric phase control | `Worldline_2D`, `Braid_Word` |
| [any_vault.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/src/any_vault.odin) | 6-anyon Ising braid-reversal vault, commutative Abelian phase control, and Galois-conjugate pseudo-Anosov bit-width growth meter | Zero-float pure procedures |

## Verification Harness & Reproduction

- Unit tests (`8/8` PASS): [tests/any_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/tests/any_test.odin)
- 6-crucible confirmation CLI: [cli/main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/cli/main.odin)
- Independent Python oracle (hygiene, dual-run SHA-256, independent textbook floating-point complex QM `cmath` cross-check): [oracles/check_any_a001.py](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/oracles/check_any_a001.py)
- Build & verification script (outputs exclusively under `C:\orraea-odin-target\anyonica-a001\`): [build-anyonica-a001.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/build-anyonica-a001.ps1)

```powershell
& "C:\code land\clean-rust\Orraea-Odin\anyonica-a001\build-anyonica-a001.ps1"
```

## Companion Reports

- [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/RESULTS.md) — exact 6-crucible measurements, synthesized Fibonacci braids, shake phase curve, and dual-run SHA-256
- [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/NEGATIVE-RESULTS.md) — finite Ising Clifford ceiling, Galois-conjugate coefficient growth horizon, 4-anyon leakage, super-crossing collapse, and classical simulation scaling boundary
- [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/anyonica-a001/INSPECTION-AND-CLEANUP.md) — preflight derivation audit, post-implementation inspection, repairs, and open boundaries
