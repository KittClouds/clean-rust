# Subspace & Norm Specificity Atlas (`C-OBS` vs `C-PCA` vs `C-RND` vs `RndNormMatch` vs `LR-SVD`)

## 1. Subspace Specificity at Matched Nullspace Norm (`Decision F` Supported)

Holding installed `||P_null||_2` **identical** via `RndNormMatch_*` controls separates retained subspace organization from norm reduction:

| Panel (`Resolving B4`) | `C-OBS_k16` CLL | `RndNormMatch` CLL | Diff `[4,000-rep CI95]` (`orig_rule` on G) | `C-PCA_k16` vs `RndNormMatch` Diff |
|---|---:|---:|---|---|
| `20261204 Pop_K` | `0.7497` | `0.7784` | **`-0.0288 [-0.0469, -0.0134]`** | **`-0.0274 [-0.0438, -0.0132]`** |
| `20261204 Pop_G` | `0.7257` | `0.7486` | **`-0.0229`** (`trans [-0.0568, -0.0141]`; `orig [-0.0396, -0.0157]`) | **`-0.0217`** (`trans [-0.0531, -0.0064]`) |
| `20261205 Pop_K` | `0.8234` | `0.8432` | **`-0.0199 [-0.0382, -0.0063]`** | **`-0.0195 [-0.0338, -0.0075]`** |
| `20261205 Pop_G` | `0.8426` | `0.8564` | `-0.0138` (`trans [-0.0259, +0.0128]`; **`orig [-0.0297, -0.0057]`**) | **`-0.0247`** (`trans [-0.0373, +0.0047]`; **`orig [-0.0512, -0.0159]`**) |

- Both `C-OBS_k16` and `C-PCA_k16` achieve lower proper loss (`~0.014 to 0.029` nats) than random vectors of **exact equal Euclidean norm**.

## 2. Ordinary Statistical `C-PCA` vs Observability `C-OBS` (`Decision C` Supported, `Decision B` Not Supported)

At equal `k`:
- `C-PCA_k4` beats `C-OBS_k4` on Resolving CLL across `4/4` panels (`0.7545 vs 0.7570`, `0.7378 vs 0.7419`, `0.8241 vs 0.8261`, `0.8432 vs 0.8475`).
- `C-PCA_k16` slightly edges `C-OBS_k16` across `4/4` panels (`0.7482 vs 0.7497`, `0.7255 vs 0.7257`, `0.8217 vs 0.8234`, `0.8396 vs 0.8426`), though confidence intervals include `0` on `Pop_K` (`+0.0015 [-0.0007, +0.0041]` on `04`, `+0.0017 [-0.00003, +0.0035]` on `05`).

## 3. Ordinary Matrix `LR_SVD` vs Reader-Restored `LR_SVD_H0`

- **Unrestored `LR_SVD_r1` / `r2`** breaks H0 execution badly (`H0_diff = 0.655–0.692` at `r=1`; `0.036–0.079` at `r=2`) and loses accuracy at `r=1` (`0.484–0.513`). Notice `LR_SVD_r4` (`512 B`) recovers exact rank-4 `P_pref` (`<= 1.79e-7` H0 diff).
- **Reader-restored `LR_SVD_H0_r1` (`168 B` coeffs, `0 B` basis)** and **`LR_SVD_H0_r2` (`296 B`, `0 B` basis)** preserve exact H0 (`<= 3.58e-7`) and reach `0.729–0.844` CLL (`r=1`) and `0.726–0.842` CLL (`r=2`).
