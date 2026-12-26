# PRISM Negative Results & Idealization Boundaries (Tag: Tempest)

1. **Hamming Cost vs. Acquisition Cost:** `P0..P2` measure coordinate/representation weight (`R_S`). Without equivariance, `R_S` does not equal developmental acquisition cost `D_S` (`P3` explicitly decouples them: `R_G(a*) = 1` with `Gamma_seq = +26` vs `R_I(a*) = 6` with `Gamma_halving = 0`).
2. **Idealized Unbilled Frames vs. Charged Carry Rent:** Unbilled frames (`I U {1^n}`) look universally dominant (`n=8: 837 < 948 < 1024`). Billing even `+1` carry rent reverses dominance for every `b <= n/2`.
3. **Finite-Shelter Eviction Hysteresis (`V2-2` `LRU-2`):** While an *unbounded* `Cold-H` bank clamps `T_cum <= 1` forever (`V(4) = 226/255`), a realistic capacity-2 `LRU-2` bank suffers `3` evictions across `A -> B -> C -> A`, spiking `T_cum` to `6` (Stage 2) and `4` (Stage 4 return to `A`) and dropping `V(4)` from `197 -> 181`.
4. **Non-Closure of Involutions (`P6`):** `G1^2 = G2^2 = I` yet `order(G2 * G1) = 4`. In-place composition destroys self-inverseness and locks in asymmetric return debt.
5. **Non-Involution `easier != harder` (`P0..P2` control):** Random non-involution `G in GL(n, F_2)` breaks pointwise symmetry (`easier != harder`) while still strictly conserving $Z_G(z) = (1+z)^n - 1$.
6. **Chamber `P4` / `P4-ext` Scope:** Calibration rulers of deterministic Mealy behaviors, not FST learners. `P4-ext` samples `4,096` `3-state` machines (not exhaustive `3^6 * 2^6 = 46,656` raw machines).
7. **Four Reversibility Grades:** Algebraic (`G^2=I`), functional (output restored), developmental (`P_S` restored), and historical (trajectory identity) remain strictly distinct; `P5..P6` never conflates them.
8. **Mid-Run Bugs Caught & Fixed:** `pr_rat_mul` denominator swap (`g1`/`g2`) caught by exact rational assert; `verify_prism.py` `vfr` bug (`w <= b` vs `lf <= b`) caught by cross-verification.
