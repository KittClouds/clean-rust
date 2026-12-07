# Associative Mathematical Contract (`WM-01B · Stage B4-Math`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Module Scope:** `src/associative_register/` (`mod.rs`, `operators.rs`, `ledger.rs`, `am6.rs`, `experiments.rs`)
- **Execution Gate Notice:** This contract governs mathematical identity verification (`AM0..AM6`, `WB-NC33..WB-NC39`) and controlled synthetic experiments (`AM-A..AM-E`). Natural-language comparative evaluation on `DA-REG` / `DA-SELECT` is strictly gated behind `WB-G9` (target-blind exact incumbent first).

## 1. State Space & Norm Invariants

Let $S_t \in \mathbb{R}^{d_v \times d_k}$ be a row-major `f64` associative matrix, with key $k_t \in \mathbb{R}^{d_k}$, value $v_t \in \mathbb{R}^{d_v}$, and query $q \in \mathbb{R}^{d_k}$.

- **Zero-norm tolerance (`WB-NC35`):** $\epsilon_0 = 10^{-12}$ (configurable via `AssociativeConfig::zero_norm_eps`).
  - If $\|k_t\|_2 \le \epsilon_0$, any write or erasure is explicitly rejected (`ZeroNormPolicy::RejectError`) or skipped as an audited no-op (`ZeroNormPolicy::SkipNoOp`) with **zero state mutation**.
  - If $\|q\|_2 \le \epsilon_0$, both raw and normalized reads return $0 \in \mathbb{R}^{d_v}$ with **zero state perturbation**.
- **Non-finite & overflow guard (`WB-NC36`):**
  - Every scalar gate, key, value, and query element must satisfy `x.is_finite()`. Any `NaN` or `±Inf` is rejected before touching $S_t$.
  - Updates are staged into `scratch_matrix` and verified finite (and $\le \text{max\_frobenius\_norm}$ when configured) before committing to $S_t$, guaranteeing bitwise preservation on any failed update.
- **Bounded norm diagnostics:**
  - Frobenius norm: $\|S_t\|_F = \sqrt{\sum_{i,j} S_{t,ij}^2}$.
  - Spectral norm estimate: $\|S_t\|_2 = \sigma_{\max}(S_t)$ via deterministic power iteration (`spectral_norm_estimate`), satisfying $\|S_t\|_2 \le \|S_t\|_F$.

## 2. Exact Operator Definitions (`AM0..AM6`)

### `AM0` — Outer-Product Accumulator
$$S_{t+1} = S_t + \beta_t v_t k_t^T, \qquad \beta_t \ge 0$$

### `AM1` — Global Decay Accumulator
$$S_{t+1} = (1 - \delta) S_t + \beta_t v_t k_t^T, \qquad \delta \in [0, 1],\; \beta_t \ge 0$$
Idle step (no write): $S_{t+1} = (1 - \delta) S_t$.

### `AM2` — Normalized Delta Rule
Given $\|k_t\|_2 > \epsilon_0$, define $\hat{k}_t = k_t / \|k_t\|_2$ ($\|\hat{k}_t\|_2 = 1$).
$$S_{t+1} = S_t + \beta_t (v_t - S_t \hat{k}_t) \hat{k}_t^T, \qquad \beta_t \in [0, 2]$$
**Exact analytical read perturbation identity:** for any query $q \in \mathbb{R}^{d_k}$,
$$\Delta \hat{v}(q) = S_{t+1} q - S_t q = \beta_t (v_t - S_t \hat{k}_t) (\hat{k}_t^T q)$$
- For $q \perp \hat{k}_t$: $\Delta \hat{v}(q) = 0$ (orthogonal preservation).
- For $\beta_t = 1$ and $q = \hat{k}_t$: $S_{t+1} \hat{k}_t = v_t$ (exact one-shot write).

### `AM3` — Reliability-Gated Normalized Delta (`Surprise != Truth`)
Four explicitly decoupled quantities:
- Base write rate $\beta_t \in [0, 2]$
- Confidence $c_w \in [0, 1]$
- Reliability $r_{tw} \in [0, 1]$
- Read output gate $g_t \in [0, 1]$

Write gain is $\beta_{\text{eff}} = \beta_t \cdot c_w \cdot r_{tw}$, **strictly independent** of prediction surprise $\|v_t - S_t \hat{k}_t\|_2$:
$$S_{t+1} = S_t + \beta_{\text{eff}} (v_t - S_t \hat{k}_t) \hat{k}_t^T, \qquad y_{\text{gated}}(q) = g_t \cdot (S_t q)$$
When $r_{tw} = 0$ or $c_w = 0$, $\beta_{\text{eff}} = 0$ regardless of surprise magnitude (`WB-NC37`).

### `AM4` — Direction-Selective Symmetric Erasure + Separately Authorized Write
1. **Direction-selective symmetric erasure:**
   $$\tilde{S} = S_t (I - \eta_t \hat{k}_t \hat{k}_t^T), \qquad \eta_t \in [0, 1]$$
   Because $I - \eta_t \hat{k}_t \hat{k}_t^T$ is symmetric PSD with eigenvalues in $\{1, 1-\eta_t\} \subseteq [0, 1]$, $\|\tilde{S}\|_F \le \|S_t\|_F$, $\tilde{S} \hat{k}_t = (1 - \eta_t) S_t \hat{k}_t$, and $\tilde{S} u = S_t u$ for all $u \perp \hat{k}_t$.
2. **Separately authorized write:**
   $$S_{t+1} = \begin{cases} \tilde{S}, & \text{if } \text{Unauthorized} \\ \tilde{S} + \gamma_t v_t \hat{k}_t^T, & \text{if } \text{Authorized}(\gamma_t), \; \gamma_t \in [0, 2] \end{cases}$$
When $\eta_t = \beta_t$ and $\gamma_t = \beta_t$ (authorized), $\text{AM4}$ reduces identically to $\text{AM2}$.

### `AM5` — Scope-Conditioned Associative Reset
`Am5ScopedBank` partitions state into disjoint `ScopeId` (`Global`, `Document(u64)`, `Section { doc_id, section_id }`, `Regime(u32)`) sub-registers. Resetting scope $A$ zeroes only $S_A$ while keeping every $S_B$ ($B \neq A$) bitwise invariant (`WB-NC38`).

### `AM6` — Exact Register + Associative Residual Field Combiner
`Am6ExactPlusAssociativeCombiner` combines frozen head logits $(z_e, z_t, z_u)$ from `ExactRegisterSignal` with a bounded, read-gated residual $\Delta z = \text{clamp}(\alpha \cdot g_t \cdot \text{assoc\_read}(q), L_{\max})$. When `suppress_residual_on_exact_hit` is enabled and `exact_witness_hit` is true, $\Delta z = 0$ so exact witness authority takes strict precedence.

## 3. Physical Byte Ledger (`AssociativeMemoryLedger` & `AM-G`)

Every comparator reports an exact 6-part physical byte ledger:
1. `matrix_payload_bytes` (`F64`: $8 d_v d_k$; `F32`: $4 d_v d_k$; `QuantizedI16`: $2 d_v d_k + 8$; `QuantizedI8`: $d_v d_k + 8$)
2. `key_value_buffer_bytes`
3. `projection_encoder_table_bytes`
4. `auxiliary_lookup_dict_bytes`
5. `scratch_state_bytes`
6. `provenance_metadata_bytes`

`AmGPhysicalBudgetHelper::fit_key_dim_within_budget` and `verify_budget_match` enforce exact equal-byte-budget matching for downstream `AM-G`.

## 4. Negative Controls (`WB-NC33..WB-NC39`)

| Control ID | Contract Requirement | Verification |
| --- | --- | --- |
| `WB-NC33` | Dimension mismatch rejection (`k`, `v`, `q`) | Zero state mutation (`to_bits` parity) |
| `WB-NC34` | Parameter domain bounds (`delta`, `eta`, `beta`, `c_w`, `r_tw`, `g_t`, `gamma`) | Atomic rejection before write/erasure |
| `WB-NC35` | Explicit zero-norm key skip/reject & zero read perturbation | Exact zero read; zero state mutation |
| `WB-NC36` | Non-finite (`NaN`/`±Inf`) & Frobenius overflow guard | Atomic rollback; bitwise state preservation |
| `WB-NC37` | `Surprise != truth` & decoupled read gate (`AM3`) | High surprise with `r_tw=0` or `c_w=0` produces zero write |
| `WB-NC38` | `AM4` unauthorized-write separation & `AM5` scope isolation | Contraction only on `Unauthorized`; zero cross-scope leakage |
| `WB-NC39` | Ledger byte parity, quantization bounds, `AM-G` budget fit & `AM6` precedence | Exact sum check; bounded reconstruction error |
