# Palindromia-A002 — Negative Results, Algebraic Ceilings & Failure Modes

Every hard boundary encountered while building and stress-testing **Palindromia V2 & V3** is recorded here without smoothing or omission.

## 1. Frobenius Period Ceiling of $\mathbb{F}_2$-Linear Margolus Rules (`T = 32` Identity)

Any translation-invariant $\mathbb{F}_2$-linear Margolus operator $E$ on a $2^m \times 2^m$ torus obeys a Frobenius power identity $E^{2^k} = I$ in characteristic 2:
- The symmetric parity rule `J - I` (`XOR` of the other three corners) collapses back to identity at `T = 16`.
- `LIN2X2` (the asymmetric 4-XOR invertible shear used in [p2_linear_bijection.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p2_linear_bijection.odin)) doubles the mixing period to `T = 32`, achieving peak coding distance at intermediate horizons (`d_min = 96` at `T = 16`, `d_min = 100` at `T = 24`), **but returns identically to the unmixed origin (`E^32 = I`) at `T = 32`** (independently verified in both Odin and `oracles/check_pal_a002.py`).
- **Implication:** `LIN2X2` is **not** a long-horizon chaotic mixer; its useful coding horizons are strictly non-multiples of its Frobenius period (`T ∈ {16, 24}` on `16×16`). Long-horizon nonlinear avalanche still requires `FEISTEL2X2` / `FEISTEL2X2_KEYED`.

## 2. Hard 2-Bit Envelope of `row + col + diag` Spacetime Surgery (`3-bit = 0/256`)

Folded `row + col + diag` breadcrumbs (`6 B/tick` on `16×16`, `12 B/tick` on `32×32`) uniquely localize 1-bit and simultaneous 2-bit mid-flight faults, **but cannot localize simultaneous 3-bit faults in a single tick**:
- Measured in Crucible 2: **`0 / 256`** simultaneous 3-bit faults repaired (`boundary_3bit_repaired = 0`).
- All 256 trials were cleanly refused rather than returning silent corruption. Handling $k \ge 3$ simultaneous single-tick flips would require higher-order syndrome projections (e.g., Reed-Solomon / BCH folded checksums per tick) at a larger per-tick trace cost.

## 3. Antipodal `(N/2, N/2)` Diagonal Symmetry Aliasing on Even-`N` Tori (`32×32` `BBM`)

During initial testing of Crucible 7 (4-gate parallel `BBM` on `32×32`), trial `tr = 3` (`fault_t = 4`, 2-bit strike at `(26, 7)` and `(10, 23)`) exposed a genuine geometric symmetry of `row + col + diag` parities on an even-$N$ torus:
- Because $\Delta r = 26 - 10 = 16 = N/2$ and $\Delta c = 23 - 7 = 16 = N/2$, **both** antipodal pairs `{(26,7),(10,23)}` and `{(26,23),(10,7)}` share identical row parity, column parity, main-diagonal parity `((r - c) & 31) = 19`, AND anti-diagonal parity `((r + c) & 31) = 1`!
- Under empty-block `BBM` transport (a lone particle shifts `(+1, +1)` per step), antipodal symmetry is preserved across ticks, so an unconstrained surgery pass without a `t = 0` support constraint accepted the wrong antipodal pair (`255/256` before repair).
- **Resolution & remaining boundary:** Enabling the fixed 8-cell circuit input port mask (`bbm_quad_input_mask()`, zero input-value knowledge) in `verify_repaired_rewind32` rejects the wrong antipodal pair at `t = 0` and raises BBM recovery to **`256 / 256`**. However, on an unconstrained dense `32×32` grid with linear/translating physics (like `BBM`) and no `t = 0` vault constraint, an exact `(16, 16)` antipodal 2-bit strike remains indistinguishable to `row + col + diag` alone unless a non-antipodal parity axis such as `(2*r + c) mod 32` (`2·16 + 16 = 48 ≡ 16 ≢ 0 mod 32`) is added (`+4 B/tick`).

## 4. Single-Step Corner-Transport Gauge Equivalence (`11 / 256` 2-Bit Collapses)

In `FEISTEL2X2`, a 2-bit fault inside a single `2×2` Margolus block can map to a 1-bit difference after 1 forward step (and conversely a 1-bit fault can stay weight-1 for 1 tick).
- Consequently, in Crucible 2 (`256` 2-bit trials), `11 / 256` trials collapsed to a 1-bit residual one tick later and were healed via `REPAIRED_1BIT` (`truly_failed = 0`, `256 / 256` bit-exact origin and clean final state, reported explicitly as `repaired_2bit_via_1bit_collapse = 11`).
- **Implication:** Spacetime surgery guarantees **exact origin and exact final-state recovery**, not unique timestamp attribution between `t*` and `t* + 1` whenever a 1-step block permutation maps a 2-bit local delta to a 1-bit delta.

## 5. Single-Merged-Cone Retrodiction Crossover (`n = 12`, `T = 4`, `BBM`)

Light-cone factorization does **not** dominate V1 uniformly across all erasure geometries:
- When 12 random erasures at `T = 4` on `16×16` merge into a single connected backward light cone (`num_comps = 1`) under a mass-conserving rule (`BBM`), V1's Gosper mass-sliced enumeration (`mean_cost = 398.9` evals) is **`41×` faster** than V2's unpruned component enumeration (`mean_cost = 16,388.0` evals), even though both return bit-identical fibers and origins (`64 / 64`).
- V2 dominates only when erasures separate into multiple disjoint light cones (e.g., `n = 24` across 4 disjoint `2×3` patches at `T = 2`: V1 refuses `64 / 64`, V2 solves `64 / 64` at `mean_cost = 514.0`).
- Furthermore, when any single merged connected component exceeds `MAX_CONE_EXACT = 14` erased cells, V2 explicitly refuses (`FLAG_NOT_ENUMERATED`) rather than approximating.

## 6. Light-Cone Patching Saturation at High Horizons (`32×32`)

Counterfactual sparse-block patching (`p3_lightcone_patch.odin`) grows quadratically with horizon `T` because Margolus light cones expand by 1 block radius per tick:
- Compute savings drop monotonically from **`97.46%` (`T = 2`) → `87.70%` (`T = 4`) → `70.64%` (`T = 6`) → `46.29%` (`T = 8`)**.
- On a `32×32` torus (`16×16` blocks), the light cone saturates the entire grid by `T ≈ 16`, beyond which sparse-block patching offers zero work savings over full bit-parallel SIMD/SWAR evolution.

## 7. Qualification & Authority Boundary

- All results are **exploratory, self-audited (`ai_only_self_audit`), `proposed`**, and remain at **`HOLD`**.
- `FEISTEL2X2_KEYED` + 32-bit Feistel MAC is a lightweight algebraic tamper-detection seal for integer cellular memory, **not** a drop-in replacement for standardized cryptographic primitives (e.g. SHA-256 / ChaCha20-Poly1305) against high-query chosen-plaintext cryptanalysis.
