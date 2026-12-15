# AE-03 Architectural Recommendation

**Qualification Status:** `HOLD` (`RESEARCH_EVIDENCE_ONLY`, pre-confirm).  
**Primary Finding:** Project Alpine Ettin should **build correspondence-first, slot-equivariant functional memory feeding algebraic `SourceMap` composition**, layered under a **Three-Clock (`core`, `e`, `d`) nonlinear adaptive substrate** (`H3_SEAM` / `H4_PLASTIC_CTM` / `H6_RECURLOOP_ASYM`).

## 1. Non-Negotiable Structural Principles Proven by AE-02
1. **Never Collapse Support into Unkeyed Bags (`B6/B6b`):** Keyed `(verb -> functional slot)` addressing is required (`C_pair` jumps `0.0000 -> 1.0000`, `unkeyed_ablation = 0.0620`).
2. **Enforce Slot-Pair Permutation Equivariance (`C7_EQUIV_EDGE`):** Weight-sharing over `(r_out, c_in)` pairs eliminates brittle slot-index memorization (`L1` & `D5-8` jump `0.0000 -> 1.0000` with `+1.0000 [+1.0, +1.0]` paired bootstrap gain).
3. **Preserve Algebraic `SourceMap` Composition (`FX1` over `FX2/FX3/FX4`):** Even exact coordinates fed to a learned MLP executor (`FX2`) fail depth 2..8 composition (`L1 = 0.0067`, `D5-8 = 0.0000`), whereas exact stochastic/coordinate composition (`a_{G o F}(j) = a_F(a_G(j))`) yields `1.0000` across unseen depths `5..8` and preserves `G o F != F o G`.
4. **Substrate Choice (`AE-02E`):** Once correspondence is lossless and equivariant, **all** nonlinear hosts (`H0_GRU`, `H1_CMM`, `H2_FPI`, `H3_SEAM`, `H4_PLASTIC_CTM`, `H6_RECURLOOP_ASYM`) achieve `1.000` on `L0`, `L1`, and `D5-8` (`L2 = 0.88..0.96`). For AE-03 adaptive continuity, **`H3_SEAM` (norm-guarded error plasticity + slow/fast state + Three-Clock `d`)** or **`H6_RECURLOOP_ASYM` (`92.04%` L2, bounded asymmetric fast/slow streams)** is recommended over `H0_GRU` because norm-bounded error updates plus explicit developmental trust `d_clock` natively protect consolidated skills against spurious outlier corruption (`d`-necessity diff `5.33764` vs `CR1` `0.0`).

## 2. Open Engineering Targets Before AE-03 Confirmation
1. **Posterior/Set-Level Decoding for `WITHHELD`/`CONFLICT` Ambiguity:** Replace per-slot marginal argmax with joint hypothesis posterior sampling / abstention scoring (`abstain_head` failed on `CT10` conflict in neural organs; `ExactS0v2` achieved `460/460` using exact Bayesian marginalization).
2. **Syntactic Front-End Robustness (`CT13`):** Harden AST extraction/parsing for paraphrased/negated clauses (`C2` scored `0.38` on `CT13_unfamiliar_syntax`).
3. **Quiet-Host Timing Re-Verification:** Re-run latency benchmarks on `< 15%` CPU busy host to promote provisional timings (`0.21-0.46 ms/ep` GPU).
