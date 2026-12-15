# Ternary Affine Acquisition World Contract (`GF(3)^4 -> GF(3)`)

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Domain Specification:**
  $$\text{Input: } x = (x_0, x_1, x_2, x_3) \in \mathbb{F}_3^4, \qquad f_{w,b}(x) = (w \cdot x + b) \bmod 3, \quad w \in \mathbb{F}_3^4,\; b \in \mathbb{F}_3,\; y \in \{0, 1, 2\}.$$

---

## 1. Exact Combinatorial & Rank Bounds (Verified on Code)

- **Input Space Size:** `|F_3^4| = 3^4 = 81` distinct input vectors.
- **Hypothesis Space Size:** `|F_3^5| = 3^5 = 243` distinct `(w, b)` parameterizations, realizing **`243` mathematically distinct functions** on `F_3^4` (`bijection_holds = True` verified in [`EXACT-HYPOTHESIS-PARITY-RECEIPTS.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-witness-0b2bi-v01/EXACT-HYPOTHESIS-PARITY-RECEIPTS.json)).
- **Augmented Rank Bound:** Representing every labeled point `(x_i, y_i)` as row $a(x_i) = (x_{i,0}, x_{i,1}, x_{i,2}, x_{i,3}, 1) \in \mathbb{F}_3^5$ yields linear constraint $a(x_i) \cdot (w, b) \equiv y_i \pmod 3$:
  - Under the **full uniform affine prior (`243` rules)**, a consistent support set of augmented rank `r in {1..5}` leaves exactly:
    $$N_{\text{compatible}} = 3^{5 - r}$$
    compatible `(w, b)` rules (`N_compat = 9` at `r=3`, `3` at `r=4`, `1` at `r=5`).
  - A rank-`r` augmented affine subspace has linear dimension `r - 1` and therefore contains **at most `3^{r-1}` distinct points**: `max_pts(r=3) = 9`, `max_pts(r=4) = 27`, `max_pts(r=5) = 81`.
  - Impossible cells (`(3, 10)`, `(4, 28)`, `(4, 3)`) are **rejected at construction (`ValueError`)**.

---

## 2. Support / Query Separation & Invariance Guarantees

1. **Zero Mathematical Combination Overlap:** `SupportInputs intersect QueryInputs = empty`, with `|QueryInputs| = k_qry = 16` distinct vectors per world.
2. **Zero Surface Identity Overlap:** Support and query phases receive disjoint surface-slot vocabularies per split (`support_surface_tokens intersect query_surface_tokens = empty`).
3. **Zero Repeated-Input Inflation:** Distinct support count `k_supp` counts mathematically unique vectors `x in F_3^4`; duplicates never increment `k_supp` or rank.
4. **Independence from Incidental Cues:** `(w, b)` is drawn independently of lexical token strings, surface order, and episode handle IDs. Support presentation order encodes no target leakage.
5. **Restricted vs Full Prior Separation:** Under any restricted rule partition (e.g., linear maps `b = 0`, `81` rules), $N_{\text{compatible}}$ can differ sharply from $3^{5-r}$ (`full_prior = 3` vs `restricted_b0 = 1` on `x_3 = 1` hyperplane verified in [`EXACT-HYPOTHESIS-PARITY-RECEIPTS.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-witness-0b2bi-v01/EXACT-HYPOTHESIS-PARITY-RECEIPTS.json)), so restricted splits ALWAYS use exact enumeration over the declared split subset rather than $3^{5-r}$.
