# Support-Rank & Query Identifiability Atlas (`GF(3)^4`, `10` Feasible Cells)

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Verification Scope:** `10` feasible `(rank, k_supp)` cells x `12` preflight worlds/cell = **`120` worlds (`1,920` disjoint queries)**, audited independently by both **GF(3) Gauss-Jordan RREF + Nullspace** and **Exhaustive `243`-Rule Enumeration** (**`1,920 / 1,920` bit-exact matches**, `0` discrepancies).

---

## 1. Empirical Cell Identifiability Atlas (Natural Unforced Disjoint Sampling)

| Req. Augmented Rank `r` | Distinct Support `k_supp` | Max subspace points `3^{r-1}` | `N_compat = 3^{5-r}` | Worlds (`Queries`) | Solver Parity (`Gauss == Enum`) | Mean Identifiable Queries (`[min, max]` of `16`) | Mean Unresolved Queries (of `16`) |
|---:|---:|---:|---:|---:|---|---:|---:|
| `3` | `4` | `9` | `9` | `12` (`192`) | **`192 / 192`** | `0.50` (`[0, 2]`) | `15.50` |
| `3` | `8` | `9` | `9` | `12` (`192`) | **`192 / 192`** | `0.42` (`[0, 1]`) | `15.58` |
| `4` | `4` | `27` | `3` | `12` (`192`) | **`192 / 192`** | `4.25` (`[1, 7]`) | `11.75` |
| `4` | `8` | `27` | `3` | `12` (`192`) | **`192 / 192`** | `4.08` (`[2, 6]`) | `11.92` |
| `4` | `16` | `27` | `3` | `12` (`192`) | **`192 / 192`** | `3.00` (`[1, 4]`) | `13.00` |
| `4` | `24` | `27` | `3` | `12` (`192`) | **`192 / 192`** | `0.67` (`[0, 2]`) | `15.33` |
| `5` | `8` | `81` | `1` | `12` (`192`) | **`192 / 192`** | **`16.00`** (`[16, 16]`) | `0.00` |
| `5` | `16` | `81` | `1` | `12` (`192`) | **`192 / 192`** | **`16.00`** (`[16, 16]`) | `0.00` |
| `5` | `24` | `81` | `1` | `12` (`192`) | **`192 / 192`** | **`16.00`** (`[16, 16]`) | `0.00` |
| `5` | `32` | `81` | `1` | `12` (`192`) | **`192 / 192`** | **`16.00`** (`[16, 16]`) | `0.00` |

---

## 2. Crucial Geometric Phenomenon (`r=4` Subspace Saturation!)

Look at rows `(4, 4)` through `(4, 24)`:
- Why do identifiable queries drop from **`4.25`** (at `k=4`) down to **`0.67`** (at `k=24`)?!
- Because a rank-`4` hyperplane contains **`27` total points** (`27 - 4 = 23` unseen in-plane identifiable queries remain when `k=4`, out of `77` disjoint candidates -> `~4.25/16` sampled randomly!). By `k=24`, **almost the entire `27`-point hyperplane has already been shown as support (`27 - 24 = 3` unseen in-plane points remain out of `57`)**, so uniform disjoint query sampling lands overwhelmingly outside the hyperplane (`15.33 / 16` unresolved)!
- And at **`r=3, k=8`**, only **`9 - 8 = 1` unseen point** even *exists* inside the rank-`3` plane!
- **Design Lock Enforced:** We do **not** fabricate balanced ambiguity cells where finite-field geometry forbids them; instead we report exact realized `(identifiable, unresolved)` counts per world and separately preserve `r=5` (`16/16` identifiable) alongside `r=3,4` under-determined boundary regimes!
