# RESEARCH CHARTER · `SBP-00 · Selective Bounded Propagation`

**Campaign ID:** `sbp-00-selective-bounded-propagation-v01`  
**Operator:** `Hildi` | **Science Lead:** `Scientist 1`  
**Environment:** Isolated CPU-only execution (`CUDA_VISIBLE_DEVICES=""`, `torch.set_num_threads(2)`, `BELOW_NORMAL` process priority).

## Mission & Core Questions

Investigate whether selective and bounded state updates share quantifiable mathematical laws across additive aggregation, repeated iterative composition, relational graph inference, tensor-product binding/unbinding, and fast associative state revision — without forcing heterogeneous mechanisms into a premature single theory.

## Five Experimental Expeditions

1. **Expedition A (`A1–A4`):** Analytical deterministic instruments (`exp_a_analytical.py`) isolating distractor accumulation ($D\epsilon B$ vs $\sqrt{D}\epsilon B$), multi-round composition stability, all 11 normalization/compression operators, and anti-shortcut weak-evidence recovery.
2. **Expedition B (`B1–B2`):** Independent 3-valued (`TRUE / FALSE / UNKNOWN`) synthetic relational graph environment (`exp_b_relational.py`) decoupling world-size from graph-density across 9 fixed operators and CPU-trained small models on family-disjoint `TRAIN`/`DEV`.
3. **Expedition C (`C1–C3`):** Tensor-product binding, role non-orthogonality, cross-binding leakage, selective revision, and fixed-rank vs expanding-basis scaling (`exp_c_tensor_binding.py`).
4. **Expedition D (`D1–D3`):** `2×2` factorial mechanism development (Selective × Bounded), single-component ablation attribution, and 11 adversarial stress tests + counterexample logging (`exp_d_hillclimb.py`).
5. **Expedition E (Optional):** Synthetic adaptive covariance-memory diagnostic $P(t+1) = \lambda P(t) + \eta z(t) z(t)^T$ vs selective bounded associative updates (`exp_e_associative.py`).
