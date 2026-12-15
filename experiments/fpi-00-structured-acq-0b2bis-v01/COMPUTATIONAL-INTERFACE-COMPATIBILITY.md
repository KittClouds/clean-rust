# FPI-00 Stage 0B.2B-I-S — Computational Interface Compatibility (`Gate 07`)

## 1. Per-Representation Compatibility Contracts

| Representation | Input Coordinates Required | Output Coordinates | Semantics of State | Compression Loss |
|---|---|---|---|---|
| **`R0` / `R4` (`GF(3)` RREF)** | Discrete `x in GF(3)^4`, `y in {0,1,2}` | Exact 3-class posterior `[p0,p1,p2]` | Consistent linear affine constraint manifold | `0` bits (sufficient statistic for full uniform prior) |
| **`R1` (`omega in GF(3)^5`)** | Identified point tuple `x` | Deterministic class `y in {0,1,2}` | Identified coefficient vector `(w, b)` | Drops unresolved correlation/nullspace if `r < 5` |
| **`R2` (`P(omega)` rank-1)** | Unit-norm encoded $z(x) = \frac{1}{\sqrt{17}}[x, 1, \sqrt{16-\|x\|^2}, 0..]$ | `(P z)_0` -> `round(2 sqrt(17) (Pz)_0) mod 3` | Real-embedded row vector `0.5 * omega_pad` | Cannot represent rank`<5` uncertainty without joint tracker |
| **`R3` (`P_n` orthogonal store)** | Support canonical `z_j = e_{j-1}`; Query requires external decoder + solver | Column slots `(j -> u(y_j))` | Exponentially decaying label table `(alpha/(1+eps))*0.98^(n-j)*u(y_j)` | Cross-talk breaks arbitrary `z_j`; repeated overwrites mix old values |
| **Native `P1_PlasticCTM_FastP_T4_W64`** | `32`-dim one-hot + `M[8]` + learned `tanh(proj_z([h,x,m]))` | `h -> out_head -> logits(3)` | Learned latent fast matrix `P` + recurrent `h` + `M` | `out_head` is **linear-logit**, lacking modular wrap-around (`mod 3`) and `h` drifts across queries without reset (`Gate 01 Q2`) |
| **Misspecified Real-Linear OLS** | `[x0, x1, x2, x3, 1]` treated in $\mathbb{R}^5$ | Continuous `w . x + b` snapped to `{0,1,2}` | Real least-squares vector | Destroys modular `mod 3` periodicity (`B0..B2` acc `0.343–0.466`, CLL `2.47–3.03`) |

## 2. Five-Property Boundary Separation (`Outcomes A–D`)

1. **Mathematical representability:** Verified for `R2` (`243/243` rank `<= 1`), `R1/R4` (`243/243`), and character arithmetic (`19,683/19,683`).
2. **Adaptive reachability:** Verified constructively for **`R3`** under unchanged `apply_P_delta_update` with privileged `(W_e, b_e, W_g)` on canonical orthogonal `z_j = e_{j-1}` (`max err = 2.40e-8`, **Outcome A**), **NOT** directly reachable into `R2` rank-1 or arbitrary non-orthogonal `B2` without an explicit elimination solver (**Outcome E** for repeated/non-orthogonal interference without gate control).
3. **Learned accessibility:** Predecessor Stage `0B.2B-I-D` proved gradient descent on unchanged `P1_PlasticCTM_FastP_T4_W64` does **not** spontaneously discover this interface structure (`Decision_E`, `TUNE` at chance `0.306–0.341`).
4. **Native execution (`Outcome D`):** Even when `P` encodes clean label signals (`R3`) or exact affine inner products (`R2`), native `P1` routes `u_p = P z` back into a `GRUCell` (`gru_obs`) and single continuous `nn.Linear(..., 3)` readout without a periodic/modular readout (`mod 3` or Fourier character product) or recurrent isolation (`Q2`).
5. **Transfer compatibility:** Zero native checkpoint mutation or injection occurred in Stage `0B.2B-I-S`. Cross-interface reuse requires matching coordinate encodings and readouts declared explicitly in Gate 09.
