# CAPABILITY LEDGER · `SBP-00`

Verified empirical capabilities established under isolated CPU-only synthetic experiments (`CUDA_VISIBLE_DEVICES="-1"`, `torch_num_threads=2`, zero `CLAUDIA-GF` / FPI contact).

## 1. Analytical Information Survival (`exp_a_analytical.py`)
- **Adaptive Selective + Bounded Aggregation (`selective_bounded_adaptive_topk_sat`)** under $N_{\text{irr}}=1024$ Gaussian distractors (`A1`): **`0.8812` 3-class accuracy** (`mean_norm = 0.9962`), outperforming `uniform_mean` (`0.2500`), `softmax_tau1_0` (`0.2500`), `unbounded_sum` (`0.4000`, `mean_norm = 62.3827`), and static-threshold `selective_bounded_static_gate` (`0.6438`).
- **Multi-Round `fp16` Stability (`A2` at `T=32`)**: `selective_bounded_convex` maintains `mean_norm = 0.5000`, `mean_cycle_leak = 0.0000`, `mean_snr = 9286.2561`, `nonfinite_rate = 0.0` across 32 cyclic iterations in `float16`.
- **11-Operator Eval & Margin Preservation (`A3`)**: `11_selective_bounded_evidence` achieves **`0.9850` eval accuracy** (`signal_to_nuisance_norm_ratio = 0.2768`) vs `0.6350` for L2-norm and LayerNorm mean pooling.
- **Anti-Shortcut Recovery (`A4`)**: `selective_bounded_conjunctive` solves all four anti-shortcut regimes at **`1.0000`** (`weak_evidence_acc=1.0`, `conjunctive_acc=1.0`, `alternative_or_acc=1.0`, `defeater_unknown_acc=1.0`).

## 2. Relational Graph Extrapolation (`exp_b_relational.py`)
- **Zero-Overlap Split Verification**: Canonical graph signature overlap between `TRAIN` (`480` worlds) and all `15` evaluation splits (`DEV_IN`, `DEV_SIZE_64`, `DEV_SIZE_128`, `DEV_DENSITY`, `DEV_DEPTH_18`, and `10` paired-world cohorts) verified at **`0`**.
- **CPU-Learned `sbp_learned_dual_bounded` (`3,655` params)** trained solely on `TRAIN`: achieves **`1.0000` accuracy across ALL 15 evaluation splits** including `DEV_SIZE_128` (`1.0000`), `DEV_DENSITY` (`1.0000`), `DEV_DEPTH_18` (`1.0000`), `PAIR1_V24_HIGH_DENS` (`1.0000`), `PAIR3_SPARSE_LONG` (`1.0000`), `PAIR4_SHARED_HUB` (`1.0000`), and `PAIR5_CYCLIC` (`1.0000`).

## 3. Tensor Binding & Selective Revision (`exp_c_tensor_binding.py`)
- **Exact Orthogonal Multi-Step Recall (`C1`)**: Up to exact rank occupancy ($K = d_r = 32$), `ortho_distinct` sustains **`1.0000`** accuracy across 1-, 4-, and 8-step re-encoding compositions (`gram_leak_per_key = 0.0`).
- **Colliding-Role Revision (`C2`, $\cos(r_0, r_1) = 0.96$)**: `6_selective_gated_residual_slot` achieves **`1.0000` target revision accuracy**, **`1.0000` retention of uninvolved $K-1$ keys**, and **`0.0004` relative norm drift**.
- **Beyond-Rank Scaling (`C3`)**: `expanding_sparse_slot_acc` sustains **`1.0000`** at $K=48, d_r=24$ ($K/d_r = 2.0$), whereas dense bilinear drops to `0.8194`.

## 4. Hillclimbing, Factorials, & Associative State (`exp_d_hillclimb.py`, `exp_e_associative.py`)
- **`D1` 2×2 Factorial (`Sel=1_Bnd=1`)**: Only joint Selectivity + Boundedness achieves `1.0000` across all 4 graph regimes AND `1.0000` on `tensor_colliding_rev_joint_acc` (while reaching `0.7400` on noisy `distractor_n512_acc`).
- **`D3` Adversarial Hardening (`Iter4_CoherentSelectiveBounded_DualSlot`)**: Achieves **`1.0000` on 9/11 adversarial stressors**, `0.9500` on `Adv03_IncoherentWeakDistractors`, and `0.9000` on `Adv01_DistractorFlood_N1024`.
- **Expedition E (`4_selective_bounded_cov`)**: Preserves **`1.0000` quiescent core retention** after 80 consecutive distractor writes (`0.0000` distractor leak, `core_to_distractor_snr = 10000.0`), cleanly erases superseded key 0 (`0.0000`), and writes revised + distribution-shift keys to **`1.0000`** at constant spectral norm `1.0000`.
