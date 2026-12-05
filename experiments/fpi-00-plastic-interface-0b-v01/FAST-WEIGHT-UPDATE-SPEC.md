# FAST-WEIGHT-UPDATE-SPEC · `fpi-00-plastic-interface-0b-v01`

**Posture:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)

---

## 1. Exact Definition of Experience-Dependent Transformation $P_t$

To isolate operator plasticity $P_t$ cleanly from content storage $M_t$:
- **Rank & Parameterization:**
  $P_t = \{ P_{t,0}, P_{t,1} \} \in \mathbb{R}^{2 \times 16 \times 16}$ (`512` mutable floats = `2,048` bytes total), indexed cleanly by public world-local context $c \in \{0, 1\}$ (preserving immutable `Context 1` invariance cleanly when context $0$ shifts!), PLUS a smooth learned context gate $\gamma_c = \sigma(\text{Gate}_\theta(h_\tau, x_t, c)) \in [0, 1]$ modulated by the query's world-local context.
- **Inference Coupling (Within-Event Ticks $\tau = 1 \dots T_{\text{within}}$):**
  At each within-event refinement step $\tau$:
  1. Form operand vector $a_{t,\tau} = \tanh(W_a [h_{t,\tau-1}; \, x_t; \, m_q]) \in \mathbb{R}^{16}$ (normalized via LayerNorm / unit norm clip).
  2. Apply plastic transformation: $u_{t,\tau} = P_{t, q_{\text{ctx}}} \, a_{t,\tau} \in \mathbb{R}^{16}$.
  3. Advance controller state: $h_{t,\tau} = \text{GRU}_\theta\big([x_t; \, m_q; \, u_{t,\tau}], \, h_{t,\tau-1}\big)$.
  Note that when $P_t \equiv 0$, $u_{t,\tau} = 0$ identically, yielding exact architectural parity with `CMM_Ctrl`!

---

## 2. Bounded Fast-Weight Update Rule & Feedback Association

### Strictly Delayed / Source-Time Triggered Updates (Zero Oracle Leaks)
1. **At `observe` / `predict` of step $s$:**
   - Compute $M_{\text{read}}(M_s, q_s)$ and controller output $p_s$.
   - Store a compact immutable snapshot in `trace_fifo[event_handle]`:
     `(k_src in R^16, a_src in R^16, local_ctx_src, qry_addr_src, p_src)` — **containing ZERO step clocks, zero true labels, and zero future info**.
2. **At `on_feedback(FeedbackItem(source_handle, source_key, true_value))` (`due_step = s + lag`):**
   - Look up `source_handle` in `trace_fifo` and verify `source_key == qry_addr_src` (fail closed `NC_15` otherwise).
   - Compute source prediction residual $\delta_{\text{err}} = \text{onehot}(y_{\text{true}}) - p_{\text{src}} \in \mathbb{R}^3$ AND learned error-projection vector $e_{\text{post}} = W_e \delta_{\text{err}} + W_m (h_{\text{fb}} \odot k_{\text{src}}) \in \mathbb{R}^{16}$.
   - Apply **Delta-Rule / Normalized Outer-Product Fast-Weight Update** ONLY to block $c = \text{local\_ctx\_src}$:
     $$P_{t+1, c} \leftarrow \text{Clip}_{P_{\max}}\!\left( (1 - \lambda_P) P_{t, c} + \eta_t \, g_{\text{upd}} \, \frac{\big(e_{\text{post}} - P_{t, c} \, a_{\text{src}}\big) \, k_{\text{src}}^\top}{\|k_{\text{src}}\|_2^2 + \epsilon} \right)$$
     where $\eta_t \in [0, \eta_{\max}]$ (`eta_max <= 0.5`), $\lambda_P = 0.02$ decay keeps runaway growth bounded, $g_{\text{upd}} = \sigma(w_g^\top [|\delta_{\text{err}}|; m_{\text{conf}}])$ gates surprises (`POISON_BURST` / supersession modulation), and $\text{Clip}_{P_{\max}}$ projects $\|P_{t+1, c}\|_F \le P_{\max} = 4.0$.
3. **Why Normalized Delta Outer-Product:**
   - Setting $\eta_t = 0$ mathematically disables ALL $P_t$ mutations (`CI-01` exact parity `<= 1e-5` with `CMM_Ctrl`).
   - Dividing by $\|k_{\text{src}}\|_2^2 + \epsilon$ enforces bounded single-step shift matching `note_604c8151c0894362` (Schlag/Irie delta fast weights), preventing large norms under rare features.
   - Partitioning $(P_{t,0}, P_{t,1})$ per world-local context enforces **`Context 1` orthogonality** under selective `CONTEXT_BOUND` mutations (`NC_09` key-recoding equivariant).

---

## 3. Stability, Reset & Cost Accounting

| Property | Contract Constraint |
|---|---|
| Reset Semantics (`arm.reset()`) | Zeroes $P_t \leftarrow 0$, $M_t \leftarrow 0$, $h_0 \leftarrow 0$, purges `trace_fifo`. Identical-order & world-order invariant (`NC_14`). |
| Weight Freezing (`TUNE`/`CONFIRM`) | All slow weights $\theta, \phi, W_a, W_e, W_m, w_g$ have `requires_grad = False` and SHA-256 verified invariant (`NC_07`). Only runtime $(M_t, P_t)$ evolve per episode. |
| Per-Event Inference Compute (`W64, T=4`) | `T_within = 4` GRU passes + `4` `16x16` matvecs (~`135k` MACs/event, ~`1.1–1.6 ms/event` estimated on 2 CPU threads). |
| Per-Feedback Learning Compute | Single normalized rank-1 `16x16` delta outer-product (`~1.2k` FLOPs per feedback item, `< 0.01 ms`). |
