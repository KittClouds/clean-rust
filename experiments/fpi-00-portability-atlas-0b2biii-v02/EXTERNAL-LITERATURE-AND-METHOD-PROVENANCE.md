# External Literature and Method Provenance

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

This file separates externally established mathematical methods from original empirical contributions inside Camp III.

## 1. Externally Established Mathematical & Numerical Primitives

| Method | Classical Provenance | Role in Camp III |
| :--- | :--- | :--- |
| Orthogonal Procrustes problem | Schönemann (1966) SVD polar solution minimizing $\|B - A G^T\|_F$ over $G \in O(n)$ | `G03`, `G04`, `G05`, `G12` alignment of $Z$ and $E_{\text{post}}$ (`16x16`) |
| Linear Sum Assignment | Kuhn (1955) / Munkres (1957) $O(n^3)$ bipartite matcher (pure NumPy) | `G02` Signed-Permutation matcher maximizing $|\langle \cdot, \cdot \rangle|$ over columns |
| Alternating Least Squares on $O(n) \times O(n)$ | Classical bilinear Procrustes block-coordinate sweep | `G06` Matrix ALS minimizing $\sum \|P_R - U P_D V^T\|_F^2$ |
| Tikhonov / Ridge Regression | Hoerl & Kennard (1970) L2-regularized least squares | `G08` 66,048-parameter vectorized map $\text{vec}(P_R) \approx L\,\text{vec}(P_D) + d$ |
| Moore–Penrose Pseudoinverse & Row-Space Min-Norm | Penrose (1955) min-Frobenius preimage $A_R^+ v = A_R^T (A_R A_R^T)^{-1} v$ | `G09` Exact Reader Bridge & `G10` Hybrid nullspace projection $N_R = I - A_R^+ A_R$ |
| Centered Kernel Alignment (CKA) | Kornblith et al. (2019) Frobenius-cosine Gram similarity | Representation similarity audit on paired traces $Z$ (`0.5201`) and $E_{\text{post}}$ (`0.7960`) |
| Exact Gaussian Elimination over $\mathbb{F}_3$ | Standard finite-field linear algebra | Exact GF(3) computational incumbent (`1.0000` acc in `0.078125 s`) |

## 2. Original Empirical & Structural Contributions of Camp III

1. **Quantification of sample-by-sample Gram incompatibility (`0.7138` / `0.6988`)** between independently trained PlasticCTM seeds, proving mathematically why no orthogonal basis change can align learned states without residual distortion.
2. **Exact separation of immediate reader-visible execution (`10`-dim row space, `30%–37%` energy) from `246`-dim nullspace (`63%–70%` energy)** via exact `10x256` contrast factorization $A_s = D W_{s,P}$.
3. **Empirically verified bidirectional Reader Bridge (`G09`) and Hybrid (`G10`)** demonstrating `100%` execution parity within `P_max=4.0` while proving gauge operator non-portability (`Decision B + C + E + F`).
4. **Gate 15 dual-solver verification** pairing SVD pseudoinverse against full-row-rank normal equations + `10/10` synthetic defect witnesses.
