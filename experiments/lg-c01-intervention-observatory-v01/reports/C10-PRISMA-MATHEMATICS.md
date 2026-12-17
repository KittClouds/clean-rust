# C10 · PRISMA-00 Mathematical Note & Verification

- **Module:** [c10_prisma00.py](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/substrates/vesper/experimental_bridges/c10_prisma00.py) | **Receipt:** [c10_06_prisma_receipt.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission10/c10_06_prisma_receipt.json)

## 1. Part A · Deterministic Distinguishability
- **Kernel Intersection Identity:** For exact channels $q: \Omega \to Y_q$ and $r: \Omega \to Y_r$,
  $$\ker(q, r) = \ker q \cap \ker r.$$
  Verified constructively on XOR worlds `(a, b, c)`: `ker(a)` and `ker(b)` intersect identically with `compose_channels(q_bit_a, r_bit_b)` (`ker_intersection_exact = True`).
- **Consequence Factoring Theorem:**
  $$\ker q \subseteq \ker c \iff \exists \bar c:\ c = \bar c \circ q.$$
  Single bit `a` leaves `f_q_alone = False` (constructively emits counterexample pair where `a` matches while `a ^ b` differs); joint pair `(a, b)` yields `f_qr_joint = True` without enumerating Bell-number partitions ($B_n$).

## 2. Part B · Stochastic Markov Kernels & Blackwell Dominance
- Channels are finite row-stochastic matrices $Q: \Omega \to \Delta(Y)$ with optimal Bayes ceiling $A^*(Q, C) = \sum_y \max_c \sum_{w: C(w)=c} P(w) Q(w, y)$.
- Dominance $Q_1 \succeq_{\mathrm{Bw}} Q_0 \iff \exists$ row-stochastic $G$ with $Q_1 G = Q_0$ solved via Nesterov simplex-projected gradient (`tol = 1e-4`).
- **Verified Reproduction of Pylara's Channel Incomparability & Garbling (`3` states, equal prior):**
  - **Task 1 (`[0, 1, 1]`):** $A^*(Q_A) = \mathbf{0.9500}$ vs $A^*(Q_B) = 0.6667$.
  - **Task 2 (`[0, 0, 1]`):** $A^*(Q_A) = 0.6667$ vs $A^*(Q_B) = \mathbf{0.9500}$.
  - **Garbling Check:** $Q_A \succeq_{\mathrm{Bw}} Q_A^{\mathrm{garbled}}$ passes with `max_abs_residual = 0.0`, dropping Task 1 accuracy from **`0.9500` to `0.8317`**. Neither $Q_A$ nor $Q_B$ dominates the other (`max_abs_residual = 0.45` both ways; `incomparable_reproduced = True`).

## 3. Part C · Compact Factored Scaling (No Bell-Number Materialization)
- Instead of materializing the full $B_n$ lattice ($B_8=4,140$, $B_{12}=4.21\times 10^6$, $B_{20}=5.17\times 10^{13}$), `PRISMA-00` evaluates $\mathcal V(R \mid Q) = A^*(Q, R, C) - A^*(Q, C)$ directly over compact row-stochastic matrices ($O(N \cdot |Y_Q||Y_R|)$).
- Across $N \in \{8, 16, 32, 64\}$, `A_star_Q = 0.5000`, `A_star_QR = 0.9232`, **`V_R_given_Q = +0.4232`**, **`net_value = +0.2732`** (at `512` to `4,096 B`, `< 0.1 ms`), failing compactness only for incompressible arbitrary joint reward tables.
