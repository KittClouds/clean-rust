# DISCOVERY LEDGER · `SBP-02`

1. **Tikhonov Regularization Backfires Against Exact Noisy Inversion Under High Collinearity (`CE-04`, `Iter1`):**  
   Contrary to naive intuition (`H01.3`), under $\rho=0.96, \sigma=0.10$ ($d=8$), `G05_reg` ($\lambda=0.25$) leaked **`0.3785`** onto the protected collinear neighbor vs only **`0.0974`** for unregularized `G04_noisy` (`0.4914` vs `0.1093` `E_target`). Adding $\lambda I$ shrinks $\|u\|_2$ by tilting $u_\lambda$ back along $k_0$, directly sacrificing orthogonality to $k_1$ whenever $\|u^*\| \cdot (\sigma/\sqrt{d}) < \rho$.
2. **Pairwise Cosine Blindness to Span Saturation (`World B #2/#3`, `CE-02`, `CE-03`):**  
   In $d=16$ with $8$ orthonormal protected keys, setting $k_0 = \frac{1}{\sqrt{8}}\sum e_i$ produces benign pairwise similarity (`max_pair_cos = 0.3536`), yet exact selective revision is **impossible** ($r_0 = 3.8 \times 10^{-16}$); adding a `0.015` orthogonal component raises update norm to `66.67` while `max_pair_cos` stays `0.3535`.
3. **SBP-01 `0.0798` vs `0.7536` Starvation Collapse Was Amplified by Stale-Index Eviction Bug (`Exp 00`, `CE-10`):**  
   Repairing `slots.pop(lru_idx)` list-index shifting cleanly restored `2_exact_public_key_dict` from `0.0798` (`0.3889` wrong writes) to exact theoretical LRU retention `360/840 = 0.4286` (`0` wrong writes), while confirming that dense binding STILL outperformed repaired sparse LRU under severe 6/14 starvation (`0.7536` vs `0.4286`, and `0.6450` vs `0.3500` at `1024 B` in `World D`).
4. **No-Op Noise Accumulation (`World D D4`, `Iter0`):**  
   Requesting `50` consecutive zero-change updates (`v_req == true readout`) still caused `0.0617–0.1537` drift in noisy delta/dual updaters because `(v_req - M q_obs)` mistakes key-estimation error `q_obs != k` for target value error.
5. **Dual-Polarity Asymmetric Interference Crossover (`World D` `1024 B -> 4096 B`):**  
   Dense matrix binding + small 3-slot cache (`hybrid_cache_plus_dense`) strictly dominated BOTH fixed-byte dense and fixed-byte sparse below capacity (`0.7633` vs `0.6450` / `0.3500` at `1024 B`), proving representational complementarity is genuine when bytes are charged identically.
