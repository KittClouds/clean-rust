# ANYONICA-A001 — Confirmation Results

**Campaign:** `anyonica-v01` · **Attempt:** `anyonica-a001`  
**Disposition:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Deterministic Artifact:** `C:\orraea-odin-target\anyonica-a001\anyonica_a001_run1.json` == `run2.json`  
**Dual-Run SHA-256:** `d9e802c9b0b1aa6ca67489defefe996996cf7a8ae2f2a983f3741d13fa325e87` (`0.285–0.288 s/run`)  
**Odin Unit Tests:** `8/8 PASS` (`10.92 ms`, `0` memory leaks)  
**Source Hygiene (`src/*.odin`):** `files=5`, `float_hits=0`, `do_hits=0`, `alloc_hits=0`  
**Independent Textbook Complex-QM Cross-Check (`cmath`):** `0 ppm` discrepancy (`NOT: 997,174 == 997,174`; `HAD: 499,633 == 499,633`)

---

## 1. Exact Artin Braid Algebra & Entanglement (`Crucible 1`)

| Algebraic Invariant | Measured Result |
| --- | --- |
| 6-Anyon Ising $B_6$ Yang–Baxter ($B_k B_{k+1} B_k = B_{k+1} B_k B_{k+1}$, 4 pairs × 4 basis states) | **`16 / 16` bit-exact** |
| 6-Anyon Ising $B_6$ Far-Commutativity ($B_i B_j = B_j B_i$, 6 pairs × 4 basis states) | **`24 / 24` bit-exact** |
| Single Majorana braid Bell entanglement ($U_2 |00\rangle = \frac{1+i}{2}(|00\rangle + i|11\rangle)$) | **`C² = 1,000,000 ppm` (`100.000%` maximal)**, exact unit norm |
| 4-Anyon Fibonacci $B_4$ (`dim = 3`, $G_3 = \operatorname{diag}(1, 1, \phi)$) Far, YB(1,2), YB(2,3) | **All `true` (100% exact over $\mathbb{Z}[\zeta_{10}]$)** |

---

## 2. Unbounded Ising Depth vs Finite Clifford Ceiling (`Crucible 2`)

| Measurement | Result |
| --- | --- |
| `100,000` random 6-anyon Ising braids — max dyadic shift | **`max_shift = 1`** (bounded forever; zero overflow!) |
| Exact unit norm & `100,000`-braid reversal ($w \cdot w^{-1} = I$) | **`exact_unit = true`**, **`exact_reversal = true`** |
| Exhaustive projective orbit size (1-qubit `{B1, B2}` / 2-qubit `{B1..B5}`) | **`6` states (1q)** / **`60` stabilizer states (2q)** (strictly finite, non-universal) |

---

## 3. Universal Fibonacci Braiding, 4-Anyon Leakage & Galois Growth (`Crucible 3`)

Exhaustive zero-float search over `531,440` reduced 3-anyon Fibonacci braid words (`depth <= 12` in $\mathbb{Z}[\zeta_{10}]$):

| Metric | Zero-Float Odin ($\mathbb{Z}[\zeta_{10}]$) | Independent `cmath` Reference |
| --- | --- | --- |
| Best Topological NOT ($X$) word (`len = 12`) | `[2, -1, -1, -1, 2, -1, 2, -1, 2, 2, -1, 2]` → **`997,174 ppm` (`99.7174%`)** | `0.997174` (`997,174 ppm`) |
| Best Topological Hadamard ($H$) word (`len = 12`) | `[2, 1, 1, 1, 1, 1, 2, -1, 2, 2, -1, 2]` → **`499,633 ppm` (`err = 367 ppm`)** | `0.499633` (`499,633 ppm`) |
| Distinct `0.1%` probability bins reached (`[0, 1000]`) | **`285 / 1,001`** (vs Ising's `3`: `{0%, 50%, 100%}`) | Dense $SU(2)$ universality |
| 4-Anyon leakage ($B_2 B_3 |1, \tau\rangle \to |\tau, 1\rangle$) | **`381,966 ppm`** (exact $\phi^{-2} = (3-\sqrt{5})/2$) | Exact unit norm `true` |
| Galois bit-width on worst-case pseudo-Anosov $(B_1^2 B_2^{-2})^k$ | `L=20→10b`, `40→20b`, `80→40b`, `120→60b`, `160→80b`, `240→120b` (`all_unit=true`) | Exact **`0.500 bits / braid`** |

---

## 4. 2D Spacetime Topological Shake Immunity vs Geometric Control (`Crucible 4`)

`spacing = 16`, `y_amp = 16`, `64` random seeds per amplitude (8-braid 6-anyon Ising Bell circuit & 8-braid 3-anyon Fibonacci circuit):

| Shake Amplitude (`amp / 16`) | Mean Total `L1` Displacement | Non-Topological Geometric Control | `ANYONICA` Ising (6-Anyon) | `ANYONICA` Fibonacci (3-Anyon) | Exact 2D Collisions |
| ---: | ---: | ---: | ---: | ---: | ---: |
| `0 / 16` | `0` | `64 / 64` | **`64 / 64`** | **`64 / 64`** | `0` |
| `1 / 16` | `248` | `3 / 64` (collapsed!) | **`64 / 64`** | **`64 / 64`** | `0` |
| `2 / 16` | `443` | `0 / 64` | **`64 / 64`** | **`64 / 64`** | `0` |
| `4 / 16` | `830` | `0 / 64` | **`64 / 64`** | **`64 / 64`** | `0` |
| `6 / 16` | `1,203` | `1 / 64` | **`64 / 64`** | **`64 / 64`** | `0` |
| `7 / 16` | `1,387` | `0 / 64` | **`64 / 64`** | **`64 / 64`** | `0` |
| **`8 / 16` (`= spacing / 2`)** | `1,577` | `1 / 64` | `63 / 64` | `62 / 64` | `1` |
| `10 / 16` | `1,958` | `1 / 64` | `45 / 64` | `52 / 64` | `0` |
| `12 / 16` | `2,329` | `1 / 64` | `26 / 64` | `47 / 64` | `7` |

**Sharp topological phase boundary:** `100.0%` (`384/384` Ising, `384/384` Fibonacci) exact state preservation across the entire sub-crossing plateau `amp ∈ [0, 7]`, collapsing abruptly the exact tick `amp >= spacing / 2 = 8` allows unintended strand crossings!

---

## 5. Non-Abelian Braid Vault & 4-Anyon Qutrit Reversibility (`Crucibles 5 & 6`)

| Test | Measured Result |
| --- | --- |
| 6-Anyon Ising Braid Vault (`500` × 64-braid keys) — exact decryption | **`500 / 500`** |
| Adjacent non-commuting order-swap tamper detection (full 4-basis op / single payload state) | **`500 / 500` / `500 / 500`** vs Abelian control **`0 / 500`** (`500/500` fooled!) |
| 4-Anyon Fibonacci Qutrit (`128` × 24-braid words) — unitarity / exact reversal / order divergence | **`128 / 128` / `128 / 128` / `128 / 128`** |
