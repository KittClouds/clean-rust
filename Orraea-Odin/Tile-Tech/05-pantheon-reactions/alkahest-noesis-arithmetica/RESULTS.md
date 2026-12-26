# ALKAHEST-a000 · Crucible I Results (`NOESIS × ARITHMETICA`)

- **Campaign:** `alkahest-a000` (PANTHEON · Project ALKAHEST)
- **Authority:** `proposed` · **Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`
- **AST Zero-Float Watchdog:** `AlkahestKernels`: **`0` float hits**
- **Raw JSON:** [alkahest_a000_results.json](file:///C:/orraea-odin-target/pantheon/runs/alkahest-a000/alkahest_a000_results.json)
- **Quotient Chamber (analytical, `n=16, k=4`):** `65,536` ambient vs `16` latent entries (**`4,096×`** potential table reduction, excluding acquisition cost).

## Chamber Results (`n = 8`, `N = 256` ambient entries)

| Chamber | True `k_min` | Reduction | `B1` Exact FWHT (`q`, `k`, `N*`) | `B2` Obs-Inv (`q`, `k`, `fi`, cert) | `B3` Hybrid (`q`, `k`, `fi`, cert) |
| --- | :---: | :---: | :---: | :---: | :---: |
| `A1_random_linear_parity` | `1` | `128×` | `q=256, k=1, N*=2` | `q=58, k=5, fi=0, Conditional` | `q=146, k=5, fi=0, Conditional` |
| `A2_lowdim_nonlinear_embedded` | `3` | `32×` | `q=256, k=3, N*=2` | `q=30, k=8, fi=0, Conditional` | `q=120, k=7, fi=1, Unresolved` |
| `A3_sparse_anf` | `3` | `32×` | `q=256, k=3, N*=2` | `q=74, k=4, fi=0, Conditional` | `q=170, k=4, fi=0, Conditional` |
| `A4_dense_random_latent` | `4` | `16×` | `q=256, k=4, N*=2` | `q=36, k=8, fi=0, Conditional` | `q=110, k=8, fi=0, Conditional` |
| **`A5_single_address_exception`** | **`8`** | **`1×`** | `q=256, k=8, N*=None` | `q=248, k=1, fi=7, Unresolved` | `q=318, k=1, fi=7, Unresolved` |
| `A6_full_dim_random` | `8` | `1×` | `q=256, k=8, N*=None` | `q=32, k=8, fi=0, Conditional` | `q=94, k=8, fi=0, Conditional` |
| `A7_rep_shift_same_law` | `3` | `32×` | `q=256, k=3, N*=2` | `q=54, k=6, fi=0, Conditional` | `q=150, k=6, fi=0, Conditional` |
| `A8_law_shift_same_rep` | `3` | `32×` | `q=256, k=3, N*=2` | `q=42, k=7, fi=1, Unresolved` | `q=112, k=8, fi=0, Conditional` |

## Key Findings

1. **Exact spectral quotient (`B1`) achieves `0` false invariants across all 8 chambers** and breaks even at **`N* = 2`** downstream tasks whenever `k_min < n` (amortization rule `Δ_C(N) > 0`).
2. **Identifiability boundary confirmed (`A5`):** Single-address exception `f_1(x) = 1_{x=z}` fools incomplete paired-probe learners (`B2`, `B3`) into `7` false invariants (`k=1` vs true `k_min=8`). Both honestly emit **`Unresolved`**.
3. **Axis-aligned vs. rotated quotients (`A2`, `A4`, `A7`, `A8`):** Simple unit-vector invariant probing (`B2`, `B3`) fails to detect *non-axis-aligned* linear embeddings (`A*x`), confirming that discovering rotated `K_f = U_f^⊥` requires either full spectral support (`B1`) or multi-coordinate subspace search.
4. **No-free-lunch boundary (`A6`):** Full-dimensional random functions have `k_min = n` (`1×`, `N* = None`), so catalysis never repays acquisition cost.
