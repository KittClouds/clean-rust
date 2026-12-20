# MATHEMATICAL FRAMEWORK · `SBP-01 · Imperfect Coordinates`

## 1. Five-Stage Operational Decomposition

Each observation $o_t$ with opaque handle $h_t$ exposes only public imperfect coordinates:
$$o_t = \bigl(h_t,\; \tilde{x}_{\text{id}}(t),\; \tilde{x}_{\text{role}}(t),\; x_{\text{feat}}(t),\; \pi_{\text{pol}}(t),\; s_{\text{src}}(t),\; \tau_t,\; r_{\text{rev}}(t)\bigr).$$
Hidden canonical coordinates $(e^*(t), \rho^*(t), \text{rel}^*(t), \text{sup}^*(t))$ remain inside the world simulator.

The computational system executes:
1. **Admission** $\alpha_t \in \{\text{ADMIT}, \text{DEFER}, \text{REJECT}\}$ conditioned on query, provenance, coherence, candidate state, and multifeature plausibility — never equating scalar score magnitude or directional coherence $C = \|\sum_i v_i\| / \sum_i \|v_i\|$ alone with relevance.
2. **Addressing** $a_t \in \{\text{RETRIEVE}(k), \text{ALLOC}(k_{\text{new}}), \text{CANDIDATE\_SET}(\mathcal{C}_t), \text{MERGE}(k_1, k_2), \text{SPLIT}(k), \text{DEFER}\}$, explicitly charging every byte of key storage, tables, collision/provenance metadata, parameters, and optimizer state.
3. **Revision** on selected slots $k \in a_t$:
   $$S_{k}(t+1) = S_k(t) - \operatorname{Remove}(S_k(t), o_t, a_t) + \operatorname{Write}(S_k(t), o_t, a_t)$$
   supporting `PRESERVE`, `SUPPLEMENT`, `REPLACE`, `RETRACT`, `CONFLICT`, and `DEFER`, with separate bounded support and contradiction channels $(p_k, n_k) \in [0, 1]^2$.
4. **Propagation** over graph/memory structure using local (entity/association/update-level) regulation rather than global variance/trace normalization.
5. **Readout** distinguishing `SUPPORTED`, `CONTRADICTED`, `CONFLICT`, `UNKNOWN`, and `DEFERRED` based on **publicly identifiable belief sets** $\mathcal{B}(O_{\le t})$.

## 2. Public Identifiability Principle

When two hidden worlds $W_1, W_2$ produce identical public history distribution $O_{\le t}$, any admissible oracle target is defined over the **equivalence class** $\mathcal{B}(O_{\le t})$ rather than hidden state $W_i$. Impossible disambiguations require calibrated uncertainty (`UNKNOWN` / `CONFLICT` / `DEFER`), not lucky guessing.
