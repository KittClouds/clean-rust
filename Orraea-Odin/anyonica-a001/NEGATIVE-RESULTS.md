# ANYONICA-A001 — Negative Results, Algebraic Ceilings & Failure Modes

Every hard mathematical ceiling and failure boundary of `ANYONICA-A001` is recorded explicitly below.

## 1. Finite Non-Universal Clifford Ceiling of Ising / Majorana Anyons

While 6-anyon Ising braiding runs cleanly to arbitrary depth (`100,000` random braids with `max_shift = 1` and zero overflow), its reachable state space is **strictly finite**:
- Exhaustive BFS in `ising_count_projective_orbit` proves the 1-qubit subspace `{B1, B2}` saturates at exactly **`6` projective states** (only 3 probability values `{0%, 50%, 100%}`), and the full 6-anyon 2-qubit space `{B1..B5}` saturates at exactly **`60` stabilizer states**.
- **Implication:** Pure Ising braiding alone is **not universal for quantum computation** (it requires non-topological magic-state injection to break out of the Clifford group).

## 2. Galois-Conjugate Coefficient Growth Horizon in Exact $\mathbb{Z}[\zeta_{10}]$ Fibonacci Braiding

Because the Fibonacci $F$-matrix is unitary in the physical embedding ($\zeta = e^{i\pi/5}$, $\phi = \frac{1+\sqrt{5}}{2}$) yet **non-unitary** in the Galois-conjugate embedding ($\zeta \mapsto \zeta^3$, sending $\phi \mapsto -\phi^{-1}$ and $\phi^{-1} \mapsto -\phi$), exact integer representations in $\mathbb{Z}[\zeta_{10}]$ experience exponential coefficient growth along pseudo-Anosov braids:
- Measured along $(B_1^2 B_2^{-2})^k$: **`L = 20 → 10 bits`, `L = 40 → 20 bits`, `L = 80 → 40 bits`, `L = 120 → 60 bits`, `L = 160 → 80 bits`, `L = 240 → 120 bits`** — an exact **`0.500 bits / braid`** growth rate!
- **Hard ceilings:** Fixed-width `i64` overflows around `L ≈ 126` worst-case braids; fixed-width `i128` (`Zeta10`) remains exact and unit-preserving through `L = 240` (`120 bits`) and overflows around `L ≈ 254` worst-case braids unless extended to arbitrary-precision integer limbs or periodic dyadic projection.

## 3. Topological Pinch-Off / Super-Crossing Catastrophe (`amp >= spacing / 2`)

Topological shake immunity is **not** unconditional noise immunity:
- For `spacing = 16`, fidelity stays **100.0%** (`64/64`) up through `amp = 7`, but collapses as soon as `2 * amp >= spacing` (`amp = 8`: `63/64` Ising, `62/64` Fib; `amp = 10`: `45/64` Ising, `52/64` Fib; `amp = 12`: `26/64` Ising, `47/64` Fib, with `7/64` exact 2D strand collisions).
- Once thermal/physical displacement exceeds half the strand separation, unintended strand exchanges inject real topological errors that cannot be distinguished from deliberate braids.

## 4. 4-Anyon Non-Computational Leakage Hazard (`38.197%`)

In multi-qubit Fibonacci architectures, braiding strands across computational qubit boundaries causes genuine **leakage** out of the computational subspace into non-computational fusion channels:
- Measured on the 4-anyon qutrit (`dim = 3`): applying `B_2` followed by `B_3` to computational state `|1, τ⟩` leaks **`381,966 ppm` (`38.1966%` = $\phi^{-2}$)** into the leakage channel `|τ, 1⟩`.
- Suppressing leakage in multi-qubit Fibonacci gates requires intricate composite weave schedules (Bonesteel / Hormozi weaves), not naive single crossings.

## 5. Classical Hilbert-Space Scaling Wall

On classical integer hardware, exact fusion-tree simulation scales as:
- $2^{n/2 - 1}$ for $n$ Ising anyons, and
- $F_{n-1} \approx \phi^{n-1}/\sqrt{5}$ for $n$ Fibonacci anyons.

`ANYONICA-A001` is exact, deterministic, and L1-cache tiny (`72–192 B`) for small topological registers ($n \in \{3, 4, 6\}$), but does **not** escape the exponential classical simulation barrier for large $n$. Disposition remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
