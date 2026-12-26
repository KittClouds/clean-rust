# `SYMBIOGENESIS-a001` — Manuscript Attribution & Donor Custody Audit

## 1. External Manuscript Audit

- **Title:** *Neural Network of Transformers*
- **Authors:** Abderrahmene Hamdi and Ryohei Sasano (24 Dec 2026)
- **Identifier:** `alphaXiv:2612.nnt` (`https://www.alphaxiv.org/abs/2612.nnt`)
- **Inspected:** User-supplied abstract, AI overview (`p1–p26` citations), and audio transcript.
- **Not inspected:** Full PDF/LaTeX equations, exact training hyperparameters, and author code release.
- **Key principles extracted & attributed:**
  1. Separation of persistent cell states from the (optionally shared) processor updating them.
  2. Synchronous iterative passes with input re-injection into bottom/input cells and top/output readout.
  3. Linear scaled-copy + low-rank correction communication maps ("the channel"), without attention or softmax.
  4. Experimental controls: looped baselines (`LT-12`, `LS-18`), Hyperloop-style multi-stream controls (`HL-4`, `HL-26`), and no-channel / separate-vs-shared ablations.
  5. Length extrapolation reporting bit accuracy alongside whole-sequence exact accuracy (e.g., reversal length 20: `89.7%` bit vs `2.5%` exact; shared vs separate block parity: `-36.0 pp`; sorting 50: `93.3%` vs `80.3%`; addition 20: `93.4%` vs `72.5%`).
- **Explicit non-claim:** We do **not** claim to reproduce Hamdi & Sasano's Transformer architecture or numbers. `SYMBIOGENESIS-a001` investigates the **cellular communicating persistent-state principle** in a pure zero-float, zero-gradient, integer-only substrate.

## 2. Repository Donor Custody Audit (`C:\code land\clean-rust\Orraea-Odin\`)

| Donor Named in Brief | Disk Status | Live Execution vs Analogue in Phase I (`a001`) | Reason |
| --- | --- | --- | --- |
| `CREDIT` (`credit/src/`) | EXISTS | **LIVE IMPORT** (`crd_clamp`) | Consumed on every integer state/score clamp; zero discarded outputs. |
| `AXON` (`axon_tile/src/`) | EXISTS (`AXT_MAX_NODE=16`) | Architectural analogue | `axon_tile` caps at 16 nodes; Phase I sweeps up to 64 cells with explicit message/byte counters. Not imported directly. |
| `ACT` (`act/src/`) | EXISTS | Not imported (Phase I scope) | Nonlinear SiLU/GELU LUTs unnecessary for pure Boolean/integer cellular recurrence. |
| `CROSSBAR` (`crossbar/src/`) | EXISTS | Not imported (Phase I scope) | FWHT/angular MoE routing reserved for future selective-communication Phase II. |
| `ATTENTION` (`attention/src/`) | EXISTS | Not imported (Phase I scope) | GDA2 memory reserved for Phase II/III coupling; untouched. |
| `GLASSWING` (`glasswing-tempest/`) | EXISTS (FROZEN) | Not imported (Phase I scope) | Untouched frozen predecessor. |
| `CAP` (`cap-frozen/`) | EXISTS (FROZEN) | Not imported (Stop boundary) | Cryptographically frozen (`080-cap-frozen`); reserved for Phase II/III abstraction memory. |
| `SYNAPTOGENESIS` (`synaptogenesis-frozen/`) | EXISTS (FROZEN) | Not imported (Stop boundary) | Cryptographically frozen (`081-synaptogenesis-frozen`); untouched. |
| `QST` / `QST-V3` (`qst/`, `qst-v3/`) | EXISTS | Not imported (Phase I scope) | Hidden-symbol persistence reserved for Phase III regenerative memory. |
| `KINTSUGI` (`kintsugi/`) | EXISTS | Not imported (Stop boundary) | Regeneration reserved for Phase III per Stop Boundary. |
| `JESTER` (`jester-echo/`) | EXISTS | Not imported (Phase I scope) | Untouched. |
| `CATBOX` (`catbox/`) | EXISTS | Not imported (Phase I scope) | Quantum-exact classical model; outside Phase I integer cellular scope. |
| `NEUROGENESIS` | **MISSING** | Absent | No directory found in `Orraea-Odin/`; zero fabricated imports. |
| `VERNALIS` | **MISSING** | Absent | No directory found in `Orraea-Odin/`; zero fabricated imports. |
| `MORPHOGEOMETRIA` | **MISSING** | Absent | No directory found in `Orraea-Odin/`; zero fabricated imports. |

**Discipline:** Phase I isolates cellular recurrence cleanly with **one live donor (`credit/src.crd_clamp`)** and zero kitchen-sink alchemy.
