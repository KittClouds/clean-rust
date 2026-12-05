# SCIENTIST HANDOFF · FIREFLY III (`SBP-02 · Atlas of Selective Change`)

**Campaign:** `sbp-02-atlas-selective-change-v01` | **Parent:** `research:run:sbp-01:firefly2:20261201T2158Z` (unchanged)  
**Charter Verified:** Base Camp v1.0 `note_44de1f452ed947b4` (`rev: 1`, `content_sha256: 13fea195702a1d594d6edb7658e5d8a92245cac102fe1b043f071610054daec4`).  
**Runtime:** Strictly CPU-only (`CUDA_VISIBLE_DEVICES="-1"`, `cuda_available=False`, `BELOW_NORMAL_PRIORITY_CLASS=0x4000`, `2` threads, live RSS, `0` `__pycache__`).

---

## Direct Answers to the 17 Scientist Handoff Questions (`Section 17`)

1. **Did the independently implemented mathematical reference reproduce the predicted exact selective-update conditions?**  
   **Yes (`World A` & `World B`).** In `float64`, `G04_clean_exact_dual` matched $\|u^*\|_2 = 1/\sqrt{1-\rho^2}$ to $10^{-10}$ across all feasible cosines ($\rho=0.96 \implies 3.5714285714$, `E_target = 2.66e-16`, `L_max = 2.67e-16`; $\rho=0.99 \implies 7.0888120501$, `E_target = 4.57e-16`), and verified impossibility (`feasible=False`, `r_norm=0`) at $\rho=1.0$ and in-span `CE-02`.
2. **Which geometric quantities best predicted selective revision difficulty?**  
   **Target residual norm $\|r_j\|_2 = \|(I - P_{-j}) k_j\|_2$** (governs minimum update effort $\|u^*\|_2 = 1/\|r_j\|_2$ and noise gain $\|u^*\|_2 \cdot \sigma/\sqrt{d}$) together with **full address-matrix effective condition number**.
3. **Was pairwise cosine similarity sufficient, or did collective address geometry reveal additional failure regimes?**  
   **Pairwise cosine is completely insufficient (`World B #2/#3`, `CE-02`, `CE-03`).** With `8` orthonormal protected keys in $d=16$, $k_0 = \frac{1}{\sqrt{8}}\sum e_i$ has mild pairwise cosine `0.3536` yet $r_0 = 3.8 \times 10^{-16}$ (exact impossibility); adding a `0.015` orthogonal component preserves pairwise cosine `0.3535` while blowing up $\|u^*\|_2 = 66.67$ (`cond = 133.34`).
4. **Under which conditions did exact inversion become noise-sensitive?**  
   Leakage scaled monotonically as $\|u^*\|_2 \cdot \sigma/\sqrt{d}$ (`World C` at $\rho=0.88$: `L_mean = 0.0 -> 0.0251 -> 0.0828 -> 0.1717` across $\sigma \in \{0, 0.03, 0.10, 0.20\}$) AND amplified into **`0.8758` cumulative drift** across `100` unrelated noisy writes (`World D D5`).
5. **Did regularized updates produce a meaningful fidelity-interference advantage over simpler delta updates?**  
   **Over naive `G02_ordinary_delta`, yes (`L_mean = 0.1278` vs `0.6434` at $\sigma=0.20, \rho=0.88$); over unregularized noisy exact dual `G04_noisy`, only conditionally (`H01.3` qualified!).** At $\rho=0.88, \sigma=0.20$, `G05_reg_lam0.1` lowered `L_mean` by `25.6%` (`0.1278` vs `0.1717`, short of the `30%` target) at `E_target = 0.3299`. **Crucial surprise (`CE-04`, `Iter1`):** under high collinearity ($\rho=0.96, \sigma=0.10$), isotropic `G05` **increased** neighbor leakage (`0.3785` vs `0.0974` for `G04_noisy`!) because $\lambda I$ tilts $u_\lambda$ toward correlated neighbor $k_1$.
6. **Could selective mechanisms preserve unrelated associations across repeated revision sequences?**  
   **Yes for sparse / residual-isolated mechanisms (`G08`: `0.0000` drift across 100 unrelated `D5` and 100 correlated alternating `D2` updates).** Unanchored noisy dense matrix updaters all drifted severely over 100 unrelated updates (`G02 = 1.1682`, `G04_noisy = 0.8758`, `G05 = 0.6567`).
7. **When did apparent preservation merely reflect failure to perform the requested update?**  
   **`G00_no_update` (`L=0, E_target=1.0`) and over-regularized `CE-05` (`\lambda=3.0`: `L=0.1910` solely because `E_target_failure = 0.7958`, `u_norm = 0.2049`).** This proves why target effect and protected leakage must never be collapsed.
8. **How did capacity, address geometry, and observational noise interact?**  
   When $K/d \to 1.0$, random-key residual norm $\|r_j\|_2$ shrinks (`0.944 -> 0.829 -> 0.144` in $d=16$ `World B`), raising $\|u^*\|_2$ (`1.06 -> 1.21 -> 6.95`) and multiplying estimation noise proportionally until $K/d > 1$ makes dense linear isolation impossible (`r_j = 0`, `CE-07`: `address_acc = 1.0`, `dense_readout_cos = 0.5446`).
9. **Did any dense-versus-sparse crossover survive matched information and resource accounting?**  
   **Yes (`World D` `matched_byte_crossover`, clearing `>= +0.05` margins after fixing `SBP-01`'s `slots.pop` defect!).** At `1,024 B` (`max_slots=6 < 20`): `hybrid_cache_plus_dense` (`0.7633`) > `dense_G02_fixed` (`0.6450`) > `sparse_LRU_repaired` (`0.3500`). At `2,048 B` (`12` slots): `hybrid` (`0.7958`) > `dense` (`0.6542`) $\approx$ `sparse` (`0.6500`). At `4,096 B` (`25 >= 20` slots): `sparse` (`1.0000`) > `hybrid` (`0.7908`, capped at 4 slots) > `dense` (`0.6475`).
10. **Which failures were computational limitations, and which were failures of observability?**  
    - **Mathematical/Computational (`CE-01`, `CE-02`, `CE-07`, `CE-08`):** Linear span dependence ($r_j=0$), rank bottleneck $K>d$, and hard slot eviction (`70%` silent loss at `max_slots=6`).  
    - **Observability (`CE-09`, `World D D4`):** Twin public midpoints forcing `0.50` Bayes error without deferral, and observation noise `q_obs != k` causing `0.06–0.15` no-op drift.  
    - **Instrument Defect (`CE-10`, `Exp 00`):** `SBP-01`'s `slots.pop` stale-index bug (`0.0798` -> `0.4286`).
11. **What is the smallest mechanism that reliably performs selective revision within each identified regime?**  
    - *Well-conditioned clean (`I`):* Exact `G04_clean` SVD residual (`0` extra slots).  
    - *Sufficient-budget repeated noisy (`VI`/`VII` `4096 B`):* Repaired stable-ID cosine-addressed `G08` sparse slots (`0.0` drift).  
    - *Ill-conditioned collinear + tight noise (`III`/`V`):* `Iter2_HybridResCache_Deadband` — regularized dense base + residual gate (`r_j < 0.50` -> `1`-slot sparse override) + no-op deadband (`0.0` error/leak/drift).  
    - *Extreme starvation (`1024 B`):* `hybrid_cache_plus_dense` (`0.7633`).
12. **Which discoveries required learning, if any?**  
    **None in `SBP-02` Expedition 01.** Every geometric law, Tikhonov collinearity trap, 100-step drift, double memory crossover, and `Iter2` improvement was discovered and verified in pure deterministic/stochastic `float64`/`float32` NumPy algebra — directly supporting Base Camp's rule *"Compute where computation is sufficient."*
13. **Which previously held assumptions did the expedition falsify?**  
    (i) Pairwise cosine measures isolation difficulty (`CE-02`/`CE-03`), (ii) isotropic Tikhonov always lowers protected leakage under noise (`CE-04`: leaks `0.3785` vs `0.0974` at $\rho=0.96$), and (iii) `SBP-01`'s `0.0798` vs `0.7536` gap represented exact-dict LRU capacity alone (`0.4286` once `pop` index bug repaired).
14. **Did any mechanism emerge that merits independent extraction as a computational organ?**  
    Yes as a *candidate exploratory organ* (NOT qualified): `Iter2_HybridResCache_Deadband` (inputs: `(q_obs, v_req, deadband_tau, r_min)`; diverts low-residual targets to isolated sparse patch while suppressing no-op estimation jitter).
15. **What new mathematical or computational questions emerged unexpectedly?**  
    How to construct *nullspace-projected* (anisotropic) regularizers that penalize projection onto $k_0$ separately from protected span $K_{-j}$ (avoiding `CE-04`), and how to dynamically trade `dense` matrix bytes for `sparse` cache slots as memory budgets cross $K \cdot 160\text{ B}$.
16. **Which hypotheses should be strengthened, weakened, reformulated, or abandoned?**  
    Strengthen `H01.1`, `H01.2`, `H01.4`, `H04`, and `H06`; **reformulate `H01.3`** to restrict isotropic regularization wins strictly to high-noise / moderate-overlap regimes ($\|u^*\|\sigma/\sqrt{d} \gg \rho$) rather than high-collinearity near-exact settings (`CE-04`).
17. **What is your independent recommendation for the next FIREFLY expedition?**  
    Authorize **Expedition 02 (Evidence & Field-Validity Arbitration)** + adaptive cache-to-dense budget allocation (`OPEN-QUESTIONS.md #2`), keeping `Qualification = HOLD` and reserving plasticity/composition (`Exp 03/04`) until non-stationary field-validity rules and anisotropic regularization are pinned cleanly.

---

## Unexpected Discoveries (`Section 17 & 19`)

1. **Isotropic Tikhonov Collinear Tilt Trap (`CE-04`, `Iter1`):** See [DISCOVERY-LEDGER.md](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/DISCOVERY-LEDGER.md) #1 — scalar $\lambda I$ destroys protected isolation at $\rho=0.96, \sigma=0.10$ (`0.3785` vs `0.0974` exact noisy!).
2. **`SBP-01` `slots.pop()` Defect (`Exp 00`, `CE-10`):** Reconciled `0.0798` vs `0.0786` AND exposed the `0.3889` wrong-write artifact inflating `SBP-01`'s sparse starvation collapse (`0.0798 -> 0.4286` exact `6/14`).
3. **No-Op Noise Walk (`World D D4`):** Repeated zero-change queries destabilize noisy dense updaters (`0.06–0.15` drift) unless gated by a deadband (`Iter2`: `0.0`).
