# ORBITAL II · Geodesic Recruitment (`Stream D`)

**Scope:** Angle-matched Spherical Logarithmic Feedback ($\exp_q(\alpha \hat v_S)$ with $v_S = \sum_j w_j \log_q(a_j)$) vs Projected Euclidean Control ($\exp_q(\alpha \hat v_E)$, isolating the curvature factor $\theta / \sin\theta$), Normalized Rocchio, Static Two-Stage Graph Expansion, Graph-Free Pseudo-RF, and Bounded Relationship Channel Census on `h0` & `h0_scale` (exposed DEV datasets; `H1` untouched).  
**Sources:** [`geodesic.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-kernels-v2/src/geodesic.rs), [`stream_d_geodesic.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_d_geodesic.py), and [`stream_d_geodesic_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_d_geodesic_results.json).

---

## 1. Retrieval Comparison Across Equal Seed & Frontier Budgets

Seed pool = Top-`8` cosine hits; 1-hop graph frontier = up to `128` unique AST/V3 neighbors; angle displacement matched across `alpha in {0.12, 0.20, 0.30}` rad (`cos(q, q_new) = 0.9928, 0.9801, 0.9553` identically across Euclidean and spherical arms):

| Policy | H0-SCALE Gemma (`R@10 / MRR / nDCG / new`) | H0-SCALE Jina (`R@10 / MRR / nDCG / new`) | H0 Gemma (`R@10 / MRR / nDCG`) | H0 Jina (`R@10 / MRR / nDCG`) |
|---|---:|---:|---:|---:|
| `ordinary_cosine` | `0.5833 / 0.5747 / 0.4776 / 0` | `0.5556 / 0.5594 / 0.4648 / 0` | `0.7708 / 0.8583 / 0.7176` | `0.7292 / 0.8925 / 0.6967` |
| `static_seeded_graph_only_pool` | `0.5833 / 0.5751 / 0.4778 / 0` | **`0.6250 / 0.5594 / 0.4938 / 5`** | `0.7708 / 0.8583 / 0.7176` | `0.7250 / 0.8875 / 0.6935` |
| `static_seeded_graph_boost_003` | `0.5833 / 0.5543 / 0.4651 / 1` | `0.6111 / 0.5636 / 0.4870 / 4` | `0.7708 / 0.8583 / 0.7181` | **`0.7542 / 0.8925 / 0.7086`** |
| `graph_free_rf_alpha_0.20` | `0.5833 /` **`0.5948 / 0.4882`** `/ 0` | `0.5694 / 0.5544 / 0.4616 / 2` | **`0.8125 / 0.8833 / 0.7475`** | `0.7333 / 0.8125 / 0.6718` |
| `graph_free_rf_alpha_0.30` | **`0.5972`** `/ 0.5779 / 0.4836 / 1` | `0.5694 / 0.4721 / 0.4180 / 3` | **`0.8125`** `/ 0.8333 / 0.7121` | `0.7333 / 0.8167 / 0.6727` |
| `angle_matched_proj_euclid_a0.12` | `0.5833 / 0.5723 / 0.4819 / 0` | `0.5625 /` **`0.5650 / 0.4697`** `/ 2` | `0.7708 / 0.8583 / 0.7158` | **`0.7542 / 0.8925 / 0.7091`** |
| `angle_matched_spherical_log_a0.12` | `0.5833 / 0.5480 / 0.4718 / 0` | `0.5625 / 0.5580 / 0.4645 / 2` | `0.7708 / 0.8583 / 0.7158` | **`0.7542 / 0.8925 / 0.7091`** |
| `angle_matched_proj_euclid_a0.20` | `0.5694 / 0.5705 / 0.4671 / 0` | `0.5486 / 0.5608 / 0.4627 / 2` | `0.7708 / 0.8583 / 0.7158` | `0.7375 / 0.8675 / 0.6996` |
| `angle_matched_spherical_log_a0.20` | `0.5694 / 0.5497 / 0.4599 / 0` | `0.5486 / 0.5400 / 0.4473 / 2` | `0.7708 / 0.8583 / 0.7158` | `0.7375 / 0.8675 / 0.6996` |

`clipped_spherical_log_a020_max80deg` matched unclipped `a=0.20` identically (no antipodal pairs existed inside the 1-hop graph frontier).

## 2. Optional Typed Relationship Channel Census (`D3`)

Centered cross-covariance coherence compared against shuffled edge targets (`h0_scale`, `5,040` spans):

| Channel | Edge Count | Gemma Centered / Shuffled / Excess | Jina Centered / Shuffled / Excess |
|---|---:|---:|---:|
| `ast_sibling` | `2,062` | `+0.3780 / +0.0043 /` **`+0.3737`** | `+0.3354 / -0.0017 /` **`+0.3371`** |
| `ast_parent` | `4,200` | `+0.1686 / -0.0071 /` **`+0.1757`** | `+0.1639 / -0.0045 /` **`+0.1684`** |
| `v3_kind_9` | `8` | `+0.3934 / +0.1335 / +0.2599` | `+0.3514 / +0.0680 / +0.2834` |

## 3. Empirical Verdict

- **Spherical log weighting ($\theta / \sin\theta$) provides NO advantage over angle-matched projected Euclidean feedback:** Recall@10 ties across every tested `(dataset, model, alpha)` pair (`0.5833` / `0.5694` / `0.5625` / `0.5486`), while MRR and nDCG slightly *degrade* vs projected Euclidean on `h0_scale` (`0.5723 -> 0.5480` Gemma at `alpha=0.12`; `0.5608 -> 0.5400` Jina at `alpha=0.20`) because upweighting angularly distant graph neighbors amplifies coarse `ast_parent` heading drift (`+0.17` coherence vs `ast_sibling` `+0.37`).
- **Discrete graph neighborhoods beat continuous steering on Jina (`0.6250` R@10, `+5` new hits at cost of `22.6` extra dot evals without a second global scan)**, whereas **lightweight `graph_free_rf` (`1` extra scan)** beats graph feedback on Gemma (`0.8125` `h0`, `0.5972` `h0_scale`).

---

## 4. `ast_sibling`-Filtered Graph Expansion & Feedback on `h0_scale` ([`closing_checks_cd.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/closing_checks_cd.py))

Filtering 1-hop graph edges by typed channel before expansion or centroid construction cuts fan-out **`3.8x–4.7x`** while improving precision (`MRR/nDCG`) on Gemma and retaining discrete gain on Jina ([`closing_checks_cd.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/closing_checks_cd.json)):

| Edge Filter & Policy (`h0_scale`, `alpha=0.12`) | Gemma Avg Nbrs | Gemma (`R@10 / MRR / nDCG / new`) | Jina Avg Nbrs | Jina (`R@10 / MRR / nDCG / new`) |
|---|---:|---:|---:|---:|
| `all_edges__only_pool` | `22.6` | `0.5833 / 0.5751 / 0.4778 / 0` | `26.2` | `0.6250 / 0.5594 / 0.4938 / 5` |
| `all_edges__proj_euclid` / `spherical_log` | `22.6` | `0.5833 / 0.5723 / 0.4819` vs `0.5480 / 0.4718` | `26.2` | `0.5625 / 0.5650 / 0.4697` vs `0.5580 / 0.4645` |
| `ast_parent__only_pool` | `17.2` | `0.5833 / 0.5751 / 0.4778 / 0` | `21.2` | `0.6111 / 0.5594 / 0.4881 / 5` |
| `ast_sibling__only_pool` | **`6.0`** | `0.5833 / 0.5705 / 0.4776 / 1` | **`5.6`** | `0.6111 / 0.5641 / 0.4881 / 4` |
| **`sibling_plus_v3__only_pool`** | **`6.0`** | `0.5833 / 0.5705 / 0.4776 / 1` | **`5.6`** | **`0.6250 / 0.5641 / 0.4940 / 5`** |
| **`ast_sibling__proj_euclid` / `spherical_log`** | **`6.0`** | **`0.5833 / 0.6045 / 0.4933`** *(tied!)* | **`5.6`** | **`0.5833 / 0.5723–0.5726 / 0.4745 / 2`** |

**Conclusion:** Pruning `ast_parent` drops fan-out from `22.6–26.2` down to **`5.6–6.0` neighbors**, recovers **`all_edges` full `R@10 = 0.6250`** on Jina via `sibling_plus_v3__only_pool` with **4.7x fewer neighbor evaluations** (and higher `MRR/nDCG`: `0.5641 / 0.4940` vs `0.5594 / 0.4938`), and eliminates the `spherical_log` vs `proj_euclid` degradation on both models (`0.6045` Gemma MRR). Discrete `sibling_plus_v3` candidate pooling remains strictly stronger than continuous vector steering on Jina (`0.6250` vs `0.5972`), while Gemma still gets top `R@10` from graph-free RF (`0.5972` vs `0.5833`).
