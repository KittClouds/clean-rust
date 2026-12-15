# Compression Lifecycle & Complete Economics Pareto Frontier (`Gate 13`)

Every compressed format decodes into native `1,024 B` FP32 `P` prior to unchanged `PlasticCTMFastPW64` continuation (`~193,088 B` runtime parameters + resident `P` — no resident active-memory savings claimed).

## 1. Measured Payload, Basis Overhead, and Amortization Thresholds

| Format | Coeff `B` | Canon Packet (`+28B`) | G1 Packet (`+64B`) | Coeff Red `%` | Dev Basis `B` (`256*k*4`) | Amortize `n` (Dev Only) | Amortize `n` (Dev + `V` `10,240B`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `Vis_Only_k0` | `40` | `68` | `104` | `96.09%` | `0` | `0.00` | `10.41` (`11+`) |
| **`C-PCA_k4` (Locked)** | **`56`** | **`84`** | **`120`** | **`94.53%`** | **`4,096`** | **`4.23` (`5+`)** | **`14.81` (`15+`)** |
| `C-PCA_k8` | `72` | `100` | `136` | `92.97%` | `8,192` | `8.61` (`9+`) | `19.36` (`20+`) |
| **`C-PCA_k16`** | **`104`** | **`132`** | **`168`** | **`89.84%`** | **`16,384`** | **`17.81` (`18+`)** | **`28.94` (`29+`)** |
| `C-PCA_k32` | `168` | `196` | `232` | `83.59%` | `32,768` | `38.28` (`39+`) | `50.24` (`51+`) |
| `C-PCA_k64` | `296` | `324` | `360` | `71.09%` | `65,536` | `90.02` (`91+`) | `104.09` (`105+`) |
| **`LR_SVD_H0_r1`** | **`168`** | **`196`** | **`232`** | **`83.59%`** | **`0`** | **`1` (immediate)** | `0 B` dev basis |
| **`LR_SVD_H0_r2`** | **`296`** | **`324`** | **`360`** | **`71.09%`** | **`0`** | **`1` (immediate)** | `0 B` dev basis |
| `Exact GF(3)` (Incumbent) | `30` | `30` | `66` | exact minimal | `0` | `1` (`0.0156–0.0625 CPU-s`) | exact `0.0` regret |

- `LR_SVD_H0_r1` (`168 B`) and `LR_SVD_H0_r2` (`296 B`) avoid any shared `k`-basis storage (`0 B`), whereas `C-PCA_k4` (`56 B`) achieves higher per-episode savings once `n >= 5` payloads share the fixed `4,096 B` basis (`>= 15` if `V` is stored rather than extracted from frozen `C_omega`). Exact `GF(3)` RREF remains strictly dominant on this symbolic family (`30 B`, `1.000` acc, `0.0` regret).
