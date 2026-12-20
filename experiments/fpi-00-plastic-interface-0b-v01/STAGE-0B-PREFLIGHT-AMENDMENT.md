# STAGE-0B-PREFLIGHT-AMENDMENT · `fpi-00-plastic-interface-0b-v01`

**Campaign:** `fpi-00-plastic-interface-0b-v01` (Stage `0B.1` Preflight Amendment)  
**Governing Review:** `note_efcbc5173d9243a9`  
**Posture:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)  
**Rule:** Preserves all nine original Stage `0B` design artifacts unchanged as v01; establishes strict mathematical and causal locks (`Lock 01`–`Lock 09`) plus a bounded `DEV_TRAIN`-only pilot instrument prior to any full-run authorization request.

---

## Lock 01 — Consistent Fast-Weight Coordinates & Stability Bounds
- **V01 Mismatch Fixed:** Original `FAST-WEIGHT-UPDATE-SPEC.md` read $P_{t, q_{\text{ctx}}} a_{t,\tau}$ during inference while applying `(e_post - P a_src) k_src^T` during update (`k != a` oblique update).
- **Locked Single-Operand Coordinate ($z \equiv a \equiv k$):** Define a single pre-plastic projection $z_{t,\tau} \in \mathbb{R}^{16}$ produced by `Proj_z` and normalized cleanly via smooth norm bounding ($\|z_{t,\tau}\|_2 \in [z_{\min}=0.25, z_{\max}=1.0]$). Both inference ($u_{t,\tau} = P_{t,q_{\text{ctx}}} z_{t,\tau}$) and the delayed update use this **identical coordinate**. Any future test of $k \ne a$ must be declared separately as an *oblique read/write* mechanism, never labeled the standard normalized delta rule.
- **Exact Ordering & Stability Bounds:** On feedback to context block $c = \text{local\_ctx\_src}$ (leaving non-target block $1 - c$ strictly untouched):
  1. Pre-decay: $Q_c = (1 - \lambda_P) P_{t, c}$ ($\lambda_P = 0.02$).
  2. Normalized Delta Correction: $R_c = Q_c + \alpha_t \frac{(e_{\text{post}} - Q_c z_{\text{src}}) z_{\text{src}}^\top}{\max(\|z_{\text{src}}\|_2^2, z_{\min}^2) + \epsilon}$ ($\epsilon = 10^{-4}$, $\alpha_t = \eta_0 g_{\text{upd}} \in [0, 0.5]$).
  3. Bounded Projection: $P_{t+1,c} = \text{Clip}_{P_{\max}}(R_c)$ (`P_max = 4.0` Frobenius norm). $\|e_{\text{post}}\|_2 \le e_{\max} = 4.0$. Report realized step norm $\|\Delta P\|_F$ and clipping frequency explicitly. Bounded $\|P\|_F \le 4.0$ bounds the instantaneous operator only; recurrent stability rests on GRU gates and $\lambda_P$.

## Lock 02 — Exact No-Mutation Semantics (`CI-01` & `CI-02`)
- **Zero-Plasticity (`CI-01`, $\eta_0 = 0$) and Freeze-$P$ (`CI-02`, post-trigger):** Bypass the **entire** $P$ update pipeline (skip pre-decay, delta update, sham, AND projection).
- Distinguish **`freeze-P`** ($P_{t+1} \equiv P_t$ exact bitwise identity preserving nonzero learned $P_t$) cleanly from *`eta=0` with ongoing decay*. Verify BOTH `P_0 = 0` parity against matched `CMM_Ctrl` (`<= 1e-5`, identical graph & inputs) AND nonzero-$P$ freeze preservation (`max_diff == 0.0`).

## Lock 03 — Complete Executable Update Specification
- **Remove Unused Gate $\gamma_c$:** Removed from all inference equations; context selectivity operates cleanly via block routing $P_{t, q_{\text{ctx}}}$ + scalar plasticity gate $g_{\text{upd}} \in (0, 1)$.
- **Resolve `h_fb` Dimension Incompatibility:** Replaced the `W` vs `16` mismatched `h_fb` Hadamard term with the clean **source-only learned error projection** $e_{\text{post}} = \text{clip}_4(2.0 \tanh(W_e \delta_{\text{err}})) \in \mathbb{R}^{16}$ ($W_e \in \mathbb{R}^{16 \times 3}$, $\delta_{\text{err}} = \text{onehot}(y_{\text{true}}) - p_{\text{src}}$) and scalar gate $g_{\text{upd}} = \sigma(w_g^\top [|\delta_{\text{err}}|; m_{\text{conf,src}}; \delta_{\text{obs\_match,src}}])$ (`70` fixed update params total, zero arrival-time width mismatch!).
- **Locked Source Snapshot & Ordering:** Stores final within-event tick $\tau = T_{\text{within}}$ operand $z_{\text{src}} = z_{s, T_{\text{within}}}$ and $p_{\text{src}}$. Per-step sequence: `observe` (valid obs write to $M_t$) $\to$ within-event `CTM` unroll $\tau=1\dots T$ $\to$ `predict` lock $\to$ `on_feedback` (handle verification, duplicate exclusion, source-order recency `M` write, target-context `P` delta update, handle purge; zero tail steps `56..63`).

## Lock 04 — Differentiable Learning-to-Learn Instrument (`DEV_TRAIN` Only)
- During `DEV_TRAIN`, the 64-step chronological episode unrolls **differentiably** through out-of-place functional $P_t$ updates (`next_P_c = clip((1-lam)*P_c + ...)` — zero in-place autograd mutations!), propagating subsequent prediction losses $\mathcal{L}_{t'}$ ($t' > t_{\text{due}}$) smoothly into $W_e, w_g, W_z$. Full episode horizon `T_bptt = 64` (no premature truncation), smooth norm projection subgradient, AdamW (`lr=3e-3, wd=1e-4`), grad clip `2.0`. Future targets enter ONLY offline losses and post-lock `on_feedback` deliveries (`NC_01` firewall preserved). All slow weights frozen via SHA-256 checksum on `DEV_TUNE` and `DEV_CONFIRM` (`NC_07`).

## Lock 05 — Exact Matched Controls ([`MATCHED-CONTROL-ROSTER-v02.json`](./MATCHED-CONTROL-ROSTER-v02.json))
- Fixes v01's `+512`/`+1024` `T1/T4` parameter drift via shared unified cell weights (`W=64` fixed: `43,457` `PlasticCTM`, `43,387` `CMM_Ctrl`, `43,899` `CMM_MatchedFixedP`, `41,931` identical-param `CTM_Base` at BOTH `T=1` & `T=4`; `Exact_B6_Frozen_Control` exact `6,491` `lr=0` init parity with `StaticClassifier` by zeroing `key_oh` columns `[:, 64:]`, plus `B6b_KeyDeltaSGD` local-delta reference!). Architecture-package contrasts (`R0 -> R1 -> CTM -> CMM -> PlasticCTM`) remain cleanly separated from single-checkpoint isolated causal contrasts (`CI-01..CI-05`).

## Lock 06 & Lock 07 — Selective Modification & Causal Intervention Precision
- Context-partitioned $P_{t,0}, P_{t,1}$ does not automatically prove functional isolation because updates interact through shared $h_\tau$, $M_t$, and `OutHead`. Stage `0B` explicitly measures **protected-context (`Context 1`) logit shifts, KL divergence, and downstream accuracy** during targeted `Context 0` mutations.
- Interventions prospectively separate fixed step (`t=24`) from post-switch-delivery triggers (flag kept strictly out of learner inputs), log residual `h_tau` / `trace_fifo` content during `CI-04` (`reset_M`), match `CI-05` sham Frobenius norm **post-decay and post-clipping**, hold `CI-07` fork branches identical up to `due_step` with fixed future feedback across `genuine/withhold/sham` probes, and interpret `CI-01..CI-10` as attribution diagnostics rather than requiring unanimous positive effects.

## Lock 08 & Lock 09 — 8-Part Byte ABI, Metric Conventions, `10,800 CPU-s` Option & `TRAIN`-Only Pilot
- Full 8-category state/activation byte accounting in [`FAST-WEIGHT-MATHEMATICAL-LOCKS.json`](./FAST-WEIGHT-MATHEMATICAL-LOCKS.json); distinguishes `6,561 = 3^8` independent-slot lattice vs `3` `GLOBAL` / `9` `CTX_BOUND` (`12` generator / `21` local recoded states) vs `PublicHistorySolver_Diag` (`960` stronger-prior rules — diagnostic reference, NOT universal epistemic ceiling); reconciles `A0_Uniform` `547/73,728` (`0.742%`) hard-`MATCH` `inf` rate; and couples the **`10,800 CPU-s` expanded budget option** ([`REVISED-RESOURCE-FEASIBILITY.md`](./REVISED-RESOURCE-FEASIBILITY.md)) with a **`DEV_TRAIN`-only 7-check Pilot Contract** ([`PILOT-EXECUTION-CONTRACT.json`](./PILOT-EXECUTION-CONTRACT.json)).
