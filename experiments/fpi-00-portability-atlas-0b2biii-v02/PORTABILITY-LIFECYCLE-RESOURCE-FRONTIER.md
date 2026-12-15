# Portability Lifecycle Resource Frontier

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Receipts:** [`TRANSPORT-PAYLOAD-AND-RESIDENT-MEMORY-CENSUS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/TRANSPORT-PAYLOAD-AND-RESIDENT-MEMORY-CENSUS.json), [`RESOURCE-LEDGER.jsonl`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/RESOURCE-LEDGER.jsonl)

## 1. Full-Run Billed Expenditure (All Phases + Failed Pre-Runs + Gate 15 Verifier)

| Expenditure Line | Cum CPU-s | Peak Inc RSS (MiB) | Min Avail RAM (MiB) | Status |
| :--- | :--- | :--- | :--- | :--- |
| Gates `00–02` (Preflight & 13/13 math) | `0.2031` | `11.41` | `8,449.70` | `PASS` |
| Billed dev error (`task-4305`, missing `scipy`) | `0.5000` (billed estimate) | `—` | `—` | `FAILED_BILLED` (fixed cleanly via pure NumPy) |
| Gate `03–04` (Populations & paired traces) | `3.2969` | `125.74` | `7,935.30` | `PASS` |
| Gates `05–14` (All 16 arms x 2 dirs, 4k boots) | `38.4688` | `158.66` | `6,630.31` | `PASS` |
| Gate `15` Independent Verifier (`10/10` injections) | `50.6407` cumulative | `102.07` | `7,604.12` | `PASS` (`2.81%` of `1,800.0 s` cap) |

## 2. Mechanism-Level Lifecycle Economics (`Pop_C_G_Novel_89`)

- **`G05 OrthGauge`:** `3.671875 CPU-s` calibration (`629` eps) + `2,048 B` resident gauge matrices + `1,024 B` payload + `19,260 B` resident reader (`C_omega`) -> `0.4150` acc (**sub-economic: fails accuracy & pays offline alignment**).
- **`G08 VecRidge`:** `263,168 B` (`66,048` params) resident map -> `0.4213 / 0.4326` acc (**severely non-compact & inaccurate**).
- **`G09 ReaderBridge`:** `~0.00 CPU-s` compilation + `1,024 B` `R-P` payload + `10,280 B` donor reader interface `(A_D, c_D)` + `19,260 B` recipient `C_omega` -> `0.6067 / 0.5288` acc.
- **`G13 Portable Soft`:** `60 B` `R-Soft` + `36 B` `G1` frame metadata -> `0.6110 / 0.5492` acc (`0` neural core needed).
- **`Exact GF(3) Incumbent`:** **`30 B` RREF representation, `0.078125 s` total on `89` eps, `1.0000` acc (`no_finite_breakeven_vs_exact_GF3: true`)**.
