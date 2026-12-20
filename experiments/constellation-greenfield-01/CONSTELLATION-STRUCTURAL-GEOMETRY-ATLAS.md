# CONSTELLATION · INDEPENDENT STRUCTURAL GEOMETRY ATLAS (`C03`, `C04`)

Evaluated independently from semantic vectors on `H0-SCALE`'s `471`-span rooted AST subgraph (`10` deep docs) and Kammi's `304`-node V3 lineage DAG (`162` edges, `22` multi-parent nodes, max in-degree `2`).

## Baselines vs Compact Dimensions (`H0-SCALE` AST)
- **Exact Tree LCA:** `rmse = 0.0000`, `pearson_r = 1.0000`, `parent_child_auroc = 1.0000`, `sibling_auroc = 0.9999`
- **Ancestry Prefix:** `rmse = 0.1694`, `pearson_r = 0.9952`, `parent_child_auroc = 1.0000`
- **Scalar Depth Diff (`2 B/item`):** `rmse = 6.7091`, `pearson_r = -0.0255`, `parent_child_auroc = 0.0945` (cannot distinguish unrelated same-depth spans)

| Dim | Euc Bytes | Euc RMSE | Euc `r` | Euc PC AUROC | Lorentz Bytes | Lor RMSE | Lor `r` | Lor PC AUROC |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `k=2` | 4 B | 2.3333 | 0.6993 | 0.9440 | 6 B | 3.8116 | 0.0185 | 0.5275 |
| `k=4` | 8 B | 1.2993 | 0.8526 | 0.9896 | 10 B | 3.3033 | 0.1764 | 0.6293 |
| `k=8` | 16 B | 0.6090 | 0.9591 | 0.9982 | 18 B | 3.1834 | 0.2317 | 0.6900 |
| `k=16` | 32 B | 0.2819 | 0.9876 | 0.9996 | 34 B | 3.1368 | 0.3440 | 0.7487 |
| `k=32` | 64 B | 0.1786 | 0.9946 | 1.0000 | 66 B | 3.1163 | 0.4792 | 0.8617 |

## Findings (`C03` & `C04`)
1. **MDS-Initialized Euclidean Excels on Shallow Document Trees:** At `k=8` (`16 B/item` FP16), Euclidean hits `pearson_r = 0.9591` and `parent_child_auroc = 0.9982`, whereas gradient-fit Lorentz hyperboloid stays at `pearson_r = 0.2317` (`poincare_stereographic` matches Lorentz identically).
2. **DAG Multi-Parent Preservation:** Kammi V3's `22` multi-parent nodes cannot be tree-forced without breaking edge topology; symbolic DAG adjacency is preserved explicitly, where Euclidean `k=8` reaches `pearson_r = 0.7818` (`PC AUROC = 0.9858`).
3. **Sidecar Cost (`C04`):** FP16 Lorentz `k=8` requires `90720` B (`0.59%` of semantic FP32), builds in `258.5 us`, prepares `J q` in `0.2 us`, and scans in `85.1 us` (linear) / `206.6 us` (`acosh`). Yet integer `exact_tree_lca_scan_5040` runs in **`3.7 us`** with zero distortion.
