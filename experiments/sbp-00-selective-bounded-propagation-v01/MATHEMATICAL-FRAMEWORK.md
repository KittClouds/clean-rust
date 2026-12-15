# MATHEMATICAL FRAMEWORK · `SBP-00`

Consider the iterative update across computational rounds $t \in \{0, \dots, T-1\}$:
$$S(t+1) = N\bigl(F(S(t), X(t))\bigr), \qquad m(i) = \sum_{j} g(i,j)\, v(j) = m_{\text{rel}}(i) + m_{\text{int}}(i).$$

## Seven Distinct Failure Regimes (Separated Analytically & Empirically)

1. **Additive Distractor Accumulation:**  
   When $D$ irrelevant sources admit small nonzero gate leakage $g(i,j) \le \epsilon$ with $\|v(j)\| \le B$:
   - **Coherent / Adversarial Bound:** $\|m_{\text{int}}\| \le D\,\epsilon\,B$ (linear growth in $D$).  
   - **Independent Isotropic Scaling:** $\mathbb{E}[\|m_{\text{int}}\|_2^2] \le D\,\epsilon^2 B^2 \implies \|m_{\text{int}}\|_2 = \mathcal{O}(\sqrt{D}\,\epsilon\,B)$, while projection onto a target unit vector $u$ scales as $\mathcal{O}(\sqrt{D}\,\epsilon\,B / \sqrt{d})$ unless correlated.
   - **Zero-Clamp Threshold:** If $g(i,j) = \max(0, \tilde{g} - \tau)/(1-\tau)$ zeroes all sub-threshold distractors ($\tilde{g} \le \tau$), exact $m_{\text{int}} = 0$ even as $D \to \infty$, *provided* no distractor exceeds $\tau$.
2. **Multiplicative Accumulation (Depth Gain/Contraction):**  
   Across $T$ rounds with Jacobian spectral scale $\gamma$ and residual/leakage feedback $\epsilon$: error grows as $\mathcal{O}(\gamma^T)$ when $\gamma > 1$ (exploding / saturation-lock), or signal decays as $\gamma^T \to 0$ when $\gamma < 1$ without unattenuated skip preservation or local re-normalization.
3. **Normalization-Induced Dilution:**  
   Under uniform `mean` or unconstrained `L1`/`softmax` denominator $Z = S_{\text{rel}} + \sum_{j=1}^D g_{\text{int}}(j)$, even uniform/tiny distractor weight $g_{\text{int}} = \epsilon > 0$ makes $m_{\text{rel}}$ attenuate as $\frac{1}{1 + D\epsilon}$ (`1/(D+1)` for uniform mean), crushing decision margins below readout thresholds without destroying vector direction (`cosine = 1` while `||m_rel|| -> 0`).
4. **Saturation-Induced Compression:**  
   Under global `Frobenius` / `L2` budget caps $S \leftarrow S \cdot \min(1, C / \|S\|)$ coupled across *unrelated* slots or channels: growth in busy slots ($K$ active associations $\implies \|S\|_{\text{other}} \propto \sqrt{K}$) scales *down* an isolated clean slot by $C / \sqrt{\|S_{\text{target}}\|^2 + K}$, eroding its margin across rounds even when orthogonal! Local per-node/per-slot bounds eliminate cross-slot coupling.
5. **Directional or Relational Interference (Cross-Binding & Overlap):**  
   In dense graphs or non-orthogonal tensor memory $M = \sum_k r(k) \otimes f(k)$ with role coherence $|\langle r(i), r(j)\rangle| = \rho > 0$, unbinding $r(q)^T M = f(q) + \sum_{k\neq q} \langle r(q), r(k)\rangle f(k)$ incurs $\mathcal{O}(K \rho \|f\|)$ crosstalk even with zero gate leakage ($\epsilon = 0$) and bounded norms. Only orthogonalization / address-conditioned arbitration removes this regime.
6. **Genuine Information Destruction:**  
   Hard clamping ($\tau$ above legitimate weak evidence of norm $w < \tau$), `max`-pooling that erases multiplicity (`1` vs `m` independent witnesses or conflicting evidence pairs `TRUE + FALSE`), or rank collapse ($K > \text{rank}(M)$) destroys information prior to readout.
7. **Readout Incompatibility Despite Retained Information:**  
   A linear/affine shift, norm scale change, or basis rotation preserves mutual information and even high $R^2$ (`0.97+`), yet flips a fixed hyperplane observer (`w^T m < b`) when amplitude/calibration shifts break the readout boundary (`FAS-S07`).
