# Resolving versus Redundant Evidence Atlas

Separates genuine rank-increasing mathematical information (`Resolving`: `rank 4 -> 5` at event `t=4`) from matched-experience step/decay exposure (`Redundant`: `rank 4` unchanged across all `4` suffix steps):

| Scope & Arm | **Resolving `unr_acc` (`rank 4 -> 5`)** | **Redundant `unr_acc` (`rank 4 -> 4`)** | Resolving `det_cll_delta` | Redundant `det_cll_delta` |
| :--- | :--- | :--- | :--- | :--- |
| Same-Ckpt `04 Pop_K` `H01` | **`0.640625`** (`+31.5 pp vs Frozen`) | `0.344329` (chance) | `+0.016761` | `+0.022807` |
| Same-Ckpt `04 Pop_G` `H01` | **`0.644118`** (`+29.1 pp vs Frozen`) | `0.364706` (chance) | `+0.022794` | `+0.004849` |
| Same-Ckpt `05 Pop_K` `H01` | **`0.564236`** (`+24.2 pp vs Frozen`) | `0.344329` (chance) | `+0.017073` | `+0.011640` |
| Same-Ckpt `05 Pop_G` `H01` | **`0.563235`** (`+22.6 pp vs Frozen`) | `0.363235` (chance) | `+0.021514` | `+0.004561` |
| Cross-Seed `04->05 K` `X01 G09` | **`0.225694`** (`severe interference`) | `0.346644` (chance) | `+0.055308` | `+0.052920` |
| Cross-Seed `04->05 K` `X02 G10` | `0.291667` | `0.327546` | `+0.063634` | `+0.045366` |
| Cross-Seed `04->05 K` `X04 G05` | `0.437500` | `0.354167` | `-0.017057` | `-0.020471` |
| `Exact GF(3)` Incumbent | **`1.000000`** | `0.333333` Bayes opt | `0.000000` regret | `0.000000` regret |

**Key Conclusion:** Same-checkpoint learning (`H01`) is **100% driven by resolving rank `4->5` information** (redundant stays at `0.33–0.36` Bayes chance with minimal drift), whereas cross-seed `X01` actively *mis-learns* specifically when given the novel coordinate `e_m` (`0.2257 < 0.3466`)!
