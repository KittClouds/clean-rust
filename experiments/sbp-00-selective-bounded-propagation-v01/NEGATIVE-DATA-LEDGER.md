# NEGATIVE-DATA LEDGER · `SBP-00`

Empirical negative results, failed baselines, boundary ceilings, and refuted shortcuts recorded without omission.

1. **Uniform Normalization Collapse (`exp_a`, `exp_b`)**:
   - `A1` (`N_irr=1024`): `uniform_mean` accuracy collapses to **`0.2500`** (`signal_cosine = 0.0302`, `mean_norm = 0.0608`). `softmax_tau1_0` and `softmax_tau0_2` likewise score **`0.2500`** at $N=1024$ (`softmax_tau0_2` preserves cosine `0.5702` but shrinks signal norm to `0.1450` below decision boundary).
   - `B` Learned `mean_learned_mp` (`3,655` params): drops from `0.6833` (`PAIR1_V24_LOW_DENS`) to **`0.4833` (`PAIR1_V24_HIGH_DENS`)** and **`0.5667` (`PAIR4_SHARED_HUB`)**, whereas increasing size at fixed low density (`PAIR2_LOW_DENS_V16 -> V96`) only moves `0.7167 -> 0.7000`. High edge density, not node count alone, causes mean pooling dilution.
2. **Unbounded Sum & Norm-Only LayerNorm Failures (`exp_a`, `exp_b`, `exp_d`)**:
   - `A1` (`N_irr=1024`): `unbounded_sum` explodes in norm (`mean_norm = 62.3827`, `acc = 0.4000`).
   - `A2` (`T=32, fp16`): `unbounded_residual` hits `mean_norm = 1383.732`, `mean_cycle_leak = 1096.3171`; `expansive_rho1_18` hits `mean_norm = 115.9151`; `contractive_rho0_82` vanishes to `mean_norm = 0.0010`.
   - `B` Learned `sum_learned_mp`: drops on `DEV_DENSITY` (`0.8167`) and collapses on deep chains (`DEV_DEPTH_18 = 0.6000`, `PAIR3_SPARSE_LONG = 0.6667`).
   - `B` Learned `residual_layernorm_mp`: stalls at `0.6667` (`DEV_IN`), `0.6500` (`DEV_SIZE_128`), `0.6667` (`DEV_DENSITY`), `0.7000` (`DEV_DEPTH_18`).
   - `A3`: `3_l2_norm_mean` and `4_layernorm_mean` tie at **`0.6350`** eval accuracy (amplifying high-variance nuisance).
3. **FAS $R^2$-vs-Decision-Margin Decoupling (`exp_a A3`)**:
   - Rank-16 linear SVD compression achieves **`reconstruction_r2 = 0.9954`** (and rank-48 reaches `0.9991`), yet decision margin collapses to **`0.0011`** (`acc = 0.3325`, random 3-class chance). High variance-$R^2$ is not sufficient for readout survivability.
4. **Selectivity Without Boundedness / Dual-Polarity (`exp_d D1`, `D2`)**:
   - `Sel=1_Bnd=0` (`D1`) scores `1.0000` on deterministic graph topology, yet fails `distractor_n512_acc` (**`0.4000`**) and `tensor_colliding_rev_joint_acc` (**`0.7000`**).
   - `D2` ablations: removing selectivity drops graph accuracy from `1.0000` -> **`0.3333`**; removing dual polarity drops `1.0000` -> **`0.6667`** (blind to defeaters); removing conjunctive min drops `1.0000` -> **`0.8333`**.
   - Learned `gated_mean_learned_mp` (`exp_b`): solves `DEV_DENSITY` (`1.0000`) yet drops to **`0.6667` on `DEV_DEPTH_18` and `PAIR3_SPARSE_LONG`** and `0.7500` on `DEV_SIZE_128` without bounded dual-polarity state retention.
5. **Non-Orthogonal Role Composition Collapse (`exp_c C1`)**:
   - Under $\rho = 0.25$ at $K=8$ (`occupancy=0.25`), 1-step recall is `1.0000` (`cos=0.9086`), yet 8-step re-encoding collapses to **`0.4437`** (`0.1727` at $K=32$). Mixed shared fillers degrade even 1-step accuracy at $K=32$ (`0.8141`) and 8-step (`0.3453`).
6. **Uniform Decay & Trace-Norm Associative Catastrophe (`exp_e`)**:
   - Over 80 distractor bursts, `2_uniform_decay_lam0_92` reduces uninvolved quiescent core keys from `1.0` to **`0.0013`** (`0.0009` final, `SNR = 0.0`). `3_trace_normalized_cov` likewise crushes core retention to **`0.0017`** (`0.0010` final, `SNR = 0.0`).
7. **Hard Capacity & Statistical Tail Ceilings (Irreducible Limits)**:
   - **Rank Ceiling (`exp_e`)**: Pushing $K=48$ keys into rank-32 selective bounded covariance $P \in \mathbb{R}^{32 \times 32}$ raises `unseen_noise_probe_energy` to **`0.7059`** vs stored `mean_key_energy = 1.2436` (subspace exhaustion without sparse slot expansion).
   - **Extreme-Value Score Tail (`exp_d D3 Adv01`)**: Even `Iter4_CoherentSelectiveBounded_DualSlot` drops from `1.0000` to **`0.9000`** at $N=1024$ Gaussian distractors ($\sigma=0.28$), because single-scalar score order statistics $\sigma\sqrt{2\ln N} \approx 1.04$ occasionally exceed the gating floor (`0.55`).
   - **Host Telemetry Detail (`sbp_common`)**: `priority_below_normal` returned `False` and `rss_mib` returned `-1.0` due to 64-bit Windows `ctypes.windll.kernel32.GetCurrentProcess` default `c_int` return truncation; `CUDA_VISIBLE_DEVICES="-1"` (`cuda_available=False`) and `torch_num_threads=2` verified active in every run.
