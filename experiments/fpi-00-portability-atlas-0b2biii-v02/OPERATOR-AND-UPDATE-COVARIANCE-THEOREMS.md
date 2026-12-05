# Operator and Update Covariance Theorems

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## Theorem M1: Bilinear Operator Covariance & Row-Major Vectorization

Let $P_D \in \mathbb{R}^{16 \times 16}$ map input latent $z_D \in \mathbb{R}^{16}$ to post-core output $e_D = P_D z_D$. For any invertible coordinate changes $z_R = G_{\text{in}} z_D$ and $e_R = G_{\text{out}} e_D$ ($G_{\text{in}}, G_{\text{out}} \in GL(16)$):

$$P_R = G_{\text{out}} P_D G_{\text{in}}^{-1} \implies P_R z_R = G_{\text{out}} P_D z_D = G_{\text{out}} e_D.$$

Under **C row-major** flattening $\text{vec}_{\text{row}}(X) = [X_{0,:}, X_{1,:}, \dots, X_{15,:}] \in \mathbb{R}^{256}$:

$$\text{vec}_{\text{row}}(G_{\text{out}} P_D G_{\text{in}}^{-1}) = \left(G_{\text{out}} \otimes G_{\text{in}}^{-T}\right) \text{vec}_{\text{row}}(P_D).$$

- **Orthogonal Specialization ($G_{\text{in}} \in O(16)$):** $G_{\text{in}}^{-T} = G_{\text{in}}$, so $T = G_{\text{out}} \otimes G_{\text{in}} \in O(256)$.
- **Assumptions & Verified Counterexamples (Preflight `13/13`):** Fails under wrong transposition ($G_{\text{out}}^T$ vs $G_{\text{out}}$), Fortran column-major flattening (`W2` detected diff), or nonorthogonal omission of $\cdot^{-T}$ (`F06` preflight fixture detected).

## Theorem M2: Plastic Update Commutator

Consider one rank-1 plastic step $\Delta P_s = \eta\, e_s \otimes z_s$. Under invertible transforms $z_R = G_{\text{in}} z_D$, $e_R = G_{\text{out}} e_D$:

- **Orthogonal invariance:** If $G_{\text{in}} \in O(16), G_{\text{out}} \in O(16)$ and normalized inputs match, then $G_{\text{out}} (e_D z_D^T) G_{\text{in}}^T = e_R z_R^T$ (**idealized commutator $= 0.0$**).
- **Nonorthogonal defect:** When $G_{\text{in}} \notin O(16)$, $\Delta P_R = e_R z_R^T = G_{\text{out}} (e_D z_D^T) G_{\text{in}}^T \neq G_{\text{out}} \Delta P_D G_{\text{in}}^{-1}$ (**F07 nonorthogonal commutator mismatch verified**).
- **Empirical Finding:** Even orthogonalized real traces (`20261204` vs `20261205`) violate $G_{\text{in}} z_D = z_R$ & $G_{\text{out}} e_D = e_R$ pointwise (sample Gram diff `0.7138`/`0.6988`), yielding **measured step-$t=3$ commutator Frobenius discrepancy `0.53885` (`04->05`) and `0.53711` (`05->04`)**.

## Theorem M3: Reader Interface Compatibility

For contrast readout $r_s = A_s p_s + c_s$ ($A_s = D W_{s,P} \in \mathbb{R}^{10\times 256}$), an operator transport $p_R = T p_D$ preserves query predictions if and only if $A_R T = A_D$ and $c_R = c_D$ on all admissible $p_D$. Empirical check (`G05`): $\|A_R T_{G05} - A_D\|_F / \|A_D\|_F = 1.375977$ (`04->05`) and `1.255440` (`05->04`) — complete reader incompatibility.
