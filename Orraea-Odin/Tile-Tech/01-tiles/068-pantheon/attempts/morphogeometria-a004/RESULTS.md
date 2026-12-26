# RESULTS · `PANTHEON · MORPHOGEOMETRIA-a004` (*The Geometry of Faculties*)

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Runtime:** **`90.226 s`** (`45 s` broad `10×8` discovery = `10,100` sweeps + `45 s` hillclimb = `22,704` iters / `12` accepts + `64` untouched confirmation seeds)  
**Unit Test:** `1/1` passed (`624.3 µs`, `0` leaks) · **Independent Python 3 Oracle:** **`MG4_ORACLE_OK=True`**

## 1. Faculty × Geometry Pareto Winners (`GEOMETRY-PARETO-FRONTS.csv`)
| Faculty | Raw Best (pm) | Net-Utility Pareto Winner | `FANO_7` (pm) | Δ Raw vs `FANO_7` |
| --- | --- | --- | ---: | ---: |
| `GLASSWING` | `G00_FANO` (`1,000`) | `G05_HYPERCUBE` (`u=946`) | `1,000` | `0` |
| `CHRONOSPINDLE` | `G07_COMPLETE` (`1,000`) | `G02_STAR` (`u=919`) | `955` | **`+45`** |
| `HOLO` | `G07_COMPLETE` (`1,000`) | `G02_STAR` (`u=894`) | `970` | **`+30`** |
| `CAP` | `G02_STAR` (`945`) | `G02_STAR` (`u=909`) | `929` | **`+16`** |
| `SYNAPTOGENESIS` | `G02_STAR` (`932`) | `G02_STAR` (`u=896`) | `840` | **`+92`** |
| `CROWN` | `G07_COMPLETE` (`990`) | `G07_COMPLETE` (`u=864`) | `910` | **`+80`** |
| `TUBULINA_AXON` | `G02_STAR` (`304`) | `G02_STAR` (`u=268`) | `200` | **`+104`** |
| `CATBOX` | `G02_STAR` (`915`) | `G02_STAR` (`u=879`) | `800` | **`+115`** |

## 2. Heterogeneous vs. Homogeneous Anatomy (`64` Untouched Confirmation Seeds)
| Anatomy | Mean Accuracy | Net Utility | Total Comm Edges |
| --- | ---: | ---: | ---: |
| `RANDOM_HETERO` | `790‰` | `722` | `91` |
| `ALL_RING` | `814‰` | `772` | `56` |
| `ALL_COMPLETE` | `822‰` | `696` | `168` |
| `ALL_STAR` | `824‰` | `788` | `48` |
| `ALL_FANO` | `825‰` | `741` | `112` |
| **`DISCOVERED_HETERO`** `[5,2,2,2,2,7,2,2]` | **`871‰`** | **`821`** | **`66`** |
| **`HILLCLIMBED_HETERO`** `[5,2,3,2,2,7,2,3]` | **`871‰`** | **`821`** | **`66`** |
