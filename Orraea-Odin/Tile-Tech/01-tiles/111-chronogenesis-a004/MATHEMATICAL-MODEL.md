# ANAMORPHOSIS (`chronogenesis-a004`) · Mathematical Model

**Status:** Pre-registered specification (frozen before held-out qualification) · **Arithmetic:** Pure integer only (zero floats, zero `do`, zero `/` or `%` in hot kernels).

## 1. Four-Level State Hierarchy

Extending `METABOLIA-a003` (`θ, φ, ψ`) with an independently acquired preservation and inheritance policy `π`:

$$
\begin{aligned}
\theta_{t+1} &= F(\theta_t, e_t; \phi_t) \\
\phi_{t+1}   &= G(\phi_t, h_t; \psi_t) \\
\psi_{t+1}   &= K(\psi_t, d_t) \\
\pi_{t+1}    &= J(\pi_t, \mathcal{H}_t; \psi_t)
\end{aligned}
$$

- **$\theta_t$ (Level I):** Operational/object values (4 memory objects $m_0..m_3$ with distinct emergent dynamics — zero importance labels supplied).
- **$\phi_t$ (Level II):** Adaptation parameters (reacquisition effort/rates, asymmetry, response thresholds).
- **$\psi_t$ (Level III):** Metaplastic regulation (plasticity gate, consolidation lock, investment throttle).
- **$\pi_t$ (Level IV):** Selective preservation & inheritance policy (per-object preservation action $a_i \in \{0..4\}$, reconstructibility estimate $\hat R_i$, cumulative preservation estimate $\hat P_i$, contextual Q-table, reconsideration interval, and 3-stage composable memory policy program for `A13`).

## 2. The Reconstructibility Principle (Integer Estimator)

For each memory object $m_i$:
- Theoretical break-even holds when cumulative preservation cost $P_i(T) = \sum_{t=1}^T C_{\mathrm{preserve},i}(t)$ is less than expected reacquisition + absence loss $R_i = \mathbb{E}[C_{\mathrm{reacquire},i} + L_{\mathrm{absence},i}]$.
- Neither $T$ nor true $R_i$ is observable by the organism. Every adaptive policy tracks purely empirical integer estimators updated **only after an actual observed outcome**:
  - $\hat R_i \leftarrow \hat R_i + \operatorname{ashr}(\text{obs\_reacq\_loss}_i - \hat R_i, k_i)$ (when object $i$ is actually lost/discarded and reacquired or absent!)
  - $\hat P_i \leftarrow \hat P_i + \operatorname{ashr}(\text{obs\_pres\_cost}_i - \hat P_i, k_i)$ (actual $C_S+C_R+C_V+C_H$ charged during the object's dormancy window!)
- **Selective Forgetting Trap:** If $a_i = \text{P0/P8}$ (discard) is chosen repeatedly, the organism loses fresh feedback on whether protection would have helped. `A10` (acquired experimentation) and `A14` (bounded metacuriosity) periodically schedule charged reconsideration probes and adapt probe cadence from observed policy-surprise (`|r - Q|`).

## 3. Contextual Value & Functional Equivalence

- Context key $s_t \in \{0..7\}$ encodes **strictly local, admissible signals**: `(energy_low:1) | (recent_fault_burst:1) | (recent_legit_change:1)` — zero habitat ID, zero future relevance, zero remaining lifetime.
- Functional distance $D_F(m_i, m_i')$ is measured separately from byte-exact codeword retention:
  - **Byte-exact retention:** exact bit match of the stored codeword.
  - **Immediate functional loss:** accuracy/reward lost when querying the reconstructed object $m_i'$.
  - **Developmental loss:** divergence in subsequent adaptation / regret after restoration (`Reconstruction Illusion` occurs when immediate loss is 0 while developmental loss > 0).

## 4. Conserved Memory Subledger (Zero Double Counting)

$$
C_M = C_S + C_R + C_V + C_H + C_Q
$$
$$
E_{t+1} = E_t + I_t - (C_A + C_M + C_X + C_W)
$$

- $C_S$: storage maintenance (`P0=0, P2=1, P3=2, P4=2, P5/P6=2, P7=3` scaled by habitat rent!).
- $C_R$: refresh and redundancy maintenance.
- $C_V$: integrity verification / checksum / origin seal checks.
- $C_H$: healing and reconstruction from surviving banks/parity.
- $C_Q$: reacquisition cost after loss/discard (assigned strictly here — NOT double-counted in $C_L$!).
- $C_A$: active execution/query cost; $C_X$: policy experimentation / metacuriosity / composition trials; $C_W$: communication/wire transfer.

## 5. Pre-Registered Pathology Predictions (Tournament Conditions)

1. **Hoarding:** Occurs when $P_i \ge I_{\mathrm{org}}$ (`A2` fixed strong under `H14_METABOLIC_FAMINE`), starving active queries $C_A$.
2. **Premature Forgetting:** Occurs when $a_i = \text{discard}$ before rare demand (`A0` under `H12_RARE_REVELATION` / `H13_EMPTY_ARCHIVE`).
3. **Epistemic Amnesia:** Discarding policy history causes Q-tables to revert to uniform (`T0` vs `T4` under `H18/H6`).
4. **Developmental Fossilization:** High consolidation lock (`meta_lock=3`) blocks adaptation after `H16_INHERITED_ERROR` / `H17_CHANGING_RENT`.
5. **False Resurrection:** Unsealed d=5 legal codeword forgery passes algebraic parity checks (`qk3_fano_heal` without SHA-256 origin seal).
6. **Majority Tyranny:** 2-of-3 redundant stale banks outvote 1 legitimate updated bank (`H10_FALSE_MAJORITY`).
7. **Inheritance Poisoning:** Transplanting maladaptive `H16_INHERITED_ERROR` disposition (`T10`) degrades recipient relative to `T0`.
8. **Recursive Rent:** Excess metacuriosity/experimentation expenditure $C_X$ exceeds marginal decision gain (`H14` / `H1` under forced high exploration).
9. **Protection Oscillation:** Switching memory tiers faster than amortization horizon wastes $C_R/C_V$ transition fees.
10. **Reconstruction Illusion:** Quantized/stale restoration matches immediate output on easy queries yet increases future developmental regret.

## 6. Pre-Registered Gate Thresholds (Frozen Before Stage F Held-Out Run)

- `G1`: Best admissible acquired policy (`A7..A14`) > best fixed admissible (`A0..A4`) by `>= +1.0 pp` net utility/acc across mixed ecologies (`H0..H19`, matched budget).
- `G2`: `A8`/`A9` preserves cheap-vs-expensive differential: protection rate on expensive `Obj 2` exceeds cheap `Obj 0` by `>= +15 pp` without labels.
- `G3`: Best acquired policy beats unprotected `A0` by `>= +3.0 pp` (or cuts cumulative functional regret >= 15%) on `H2, H5, H12, H13`.
- `G4`: Context-aware / change-discriminating policy loses `<= 5.0 pp` vs `A0` (and beats `A2` / `A3` by `>= +3.0 pp`) on `H3_PALIMPSEST` & `H10_FALSE_MAJORITY`.
- `G5`: `T8_COMPLETE_DEV` (and/or `T4_PRES_POLICY`) beats `T9_RANDOM_DEV` by `>= +0.5 pp` and beats `T13_BYTE_MATCHED_ORDINARY` on returning/mixed tests without transferring `T1` answers.
- `G6`: Transferred policy `T8`/`T4` beats `T0`/`T9` by `>= +0.4 pp` on previously unseen `Obj 3` / `H6_STRANGER`.
- `G7`: `A9`/`A11`/`A12` shifts protection rate downward (`>= 10 pp`) when `H17_CHANGING_RENT` reverses preservation vs reacquisition economics.
- `G8`: Rare expensive `Obj 2` survival rate under `A8/A9/A11/A12` in `H5_RETURNING_WINTER` & `H12_RARE_REVELATION` exceeds `A0` by `>= +20 pp`.
- `G9`: `A13_COMPOSABLE_MEM` beats BOTH `A13_ABL_FROZEN` (`>= +0.3 pp`) and `A6` matched menu (`>= +0.5 pp`) on `H17/H19` or `65k`t.
- `G10`: `A14_METACURIOSITY` beats fixed-exploration `A10_FIX_EXP` by `>= +0.4 pp` (or saves `>= 10%` $C_X$ at equal/higher acc) across `H16, H17, H19`.
- `G11`: Real native donor integration (`quantsugi-a003`, `liquitsugi-a003`, `palindromia`, `pal-mem-stack-a001`, `holotsugi`, `holotsugi-qst`, `hepar` Cold-H) passes 100% of contract checks and reproduces the claimed separation (distinguishing reduced GPU model vs real donor behavior!).
- `G12`: `0/4,096` GPU↔CPU parity mismatches, `0` conservation violations, `0` Vulkan val errors, `0` float/do/div/mod, bit-exact dual-run determinism, zero horizon leakage.
