# STRUCTURAL-COMPUTATION-ATLAS · `CLAUDIA-GF-A02 · CS-01`

**Authoritative Source:** `D:\codex-runs\claudia-gf-a02-first-transplant-v01\cs01_cs02\cs01_cs02_results.json` (`cpu_s: 937.859`, `peak_rss_mib: 1412.75`)  
**Scoring Mode:** Tie-guarded `NC-A04` (`ties = 0` across all `S0..S7` arms) with paired family-cluster 95% CIs (`B = 1000`) relative to native `S0`. Direct public graph inputs (`g["nf"]`, `g["e_ep"]`, `b`) preserved across every arm.

---

## 1. Controlled Feature Population Comparison (`S0` – `S7`)

| Arm | Seam Description | `DEV_IN` | `DEV_DEPTH` | `DEV_SIZE` | `DEV_IN` Delta & 95% CI vs `S0` | `B1` | `B2` | `B3` | `B4` |
|---|---|---|---|---|---|---|---|---|---|
| **`S0_native`** | Native trained `ORG-01` (`4,537` active + `364` unused) | **0.9922** | **1.0000** | **1.0000** | `0.00 pp` (ref) | 0.9688 | 1.0000 | 1.0000 | 1.0000 |
| **`S1_zero_seam`** | Complete zero seam (`tp_node=0, tp_edge=0`) | 0.3584 | 0.7070 | 0.6406 | `-63.38 [-66.50, -60.45]` | 0.0625 | 0.5547 | 0.8164 | 0.0000 |
| **`S2_random_5seeds`** | Untrained composer init (seeds `101..105`) | **0.9580** | **0.9625** (`0.957–0.969`) | **0.9648** | `~ -3.42 pp` | — | — | — | — |
| **`S3a_det39_only`** | ONLY deterministic `tp_node[0:39]`, zero `39:67` & `tp_edge` | 0.4160 | 0.7148 | 0.5898 | `-57.62 [-60.45, -54.59]` | 0.1875 | 0.5664 | 0.7070 | 0.2031 |
| **`S3b_det_public_algebra`** | **Parameter-free binary transitive TP algebra + `0:39`** | **0.9453** | **0.9961** | **0.9609** | `-4.69 [-6.15, -3.42]` | 0.9141 | 1.0000 | 0.9922 | 0.8750 |
| **`S4a_all_scrambled`** | Gaussian noise matched to `S0` std across all `67+26` | 0.1885 | 0.4219 | 0.3438 | `-80.37 [-82.71, -77.93]` | 0.0039 | 0.1758 | 0.5664 | 0.0078 |
| **`S4b_det39_scrambled`** | Keep `0:39` + mag-matched Gaussian noise on `39:67` & `tp_edge` | 0.2861 | 0.6367 | 0.5195 | `-70.61 [-73.34, -67.87]` | 0.0742 | 0.2109 | 0.6758 | 0.1836 |
| **`S5_no_learned_node`** | Keep `tp_node[0:39]` + native `tp_edge[0:26]`, zero `node[39:67]` | 0.9277 | 0.7461 | 0.8516 | `-6.45 [-7.91, -4.98]` | 0.9297 | 1.0000 | 0.7812 | 1.0000 |
| **`S6_no_pairwise`** | Keep native `tp_node[0:67]`, zero pairwise `tp_edge[0:26]` | 0.5195 | 0.8906 | 0.7148 | `-47.27 [-50.20, -44.43]` | 0.2461 | 0.7070 | 0.9219 | 0.2031 |
| **`S7_no_gate_up`** | Native edge nets without `gate_edge_net` / `M1_up` (`node[39:59]=0`) | 0.9609 | 1.0000 | 0.9688 | `-3.13 [-4.20, -2.15]` | 0.9688 | 1.0000 | 1.0000 | 0.8750 |

---

## 2. Mechanistic Attribution Findings (`Q1`, `CS-01 §6.2`)

1. **Deterministic `0:39` unary channels alone do NOT explain random `ORG-01`:** Keeping `tp_node[0:39]` with zero pairwise features (`S3a`) yields only `0.4160` (`+5.76 pp` over zero seam `S1`). Zeroing `tp_edge[0:26]` even while keeping all `67` node channels (`S6`) drops `DEV_IN` to `0.5195` (`B1: 0.2461`, `B4: 0.2031`).
2. **Mathematical TP transitive algebra accounts for the random-organ leap (`CT01` Confirmed):** Parameter-free binary matrix propagation (`S3b`, zero neural weights: `E + 0.5 * T @ E` + `_open_frontier_pair` + `recompute_seam_derived`) achieves **`0.9453` (`DEV_IN`), `0.9961` (`DEPTH`), `0.9609` (`SIZE`)**, within `-1.27 pp` of 5-seed random `ORG-01` (`S2: 0.9580`).
3. **Why `S2` works without training:** Symmetric positive `+0.5` final-layer bias initialization (`sigmoid(0.5) = 0.622`) guarantees positive multi-hop propagation through `T_reach`, `T_cont`, and `_open_frontier_pair`, preserving transitive & completeness signals automatically.
4. **Magnitude-matched noise destroys performance (`S4` falsification):** Replacing `39:67` & `tp_edge` with `S0`-std Gaussian noise (`S4b: 0.2861`, `S4a: 0.1885`) drops far below zero seam (`0.3584`), proving frozen `ORG-02` relies on **structured TP algebra**, not nonzero activation variance.
5. **Trained specialization concentrates in three places (`0.9453 -> 0.9922`):** `(i)` **`r_max_out` / `c_max_out` (`tp_node[59:67]`)** stabilize `B3_DEPTH` (`S5` drops to `0.7812 IN` / `0.7461 D` when `39:67` are zeroed); `(ii)` **`gate_edge_net` / `M1_up`** raise `B4_REVISION` (`S7: 0.8750 -> 1.0000` native); `(iii)` **`B1_COMPLETENESS`** rises from `0.9141` (`S3b`) to `0.9688` (`S0`). *(Out-of-distribution caveat: zeroing `39:67` in `S5` or `tp_edge` in `S6` pushes frozen `node_in`/`edge_in` biases partially off-manifold.)*
