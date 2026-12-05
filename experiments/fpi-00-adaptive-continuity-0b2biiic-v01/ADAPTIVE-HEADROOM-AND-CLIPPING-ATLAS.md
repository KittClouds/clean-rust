# Adaptive Headroom & Clipping Atlas (`Gate 07`)

Testing whether lower initial installation norm (`c = 2.5` vs `4.0`) drives same-host continuation gains independently of subspace selection.

## 1. Feasibility of `c = 2.5` Installation Ceiling (`p_vis` Never Scaled)

- Across both seeds (`20261204`, `20261205`) and both populations (`Pop_K_216`, `Pop_G_85`), **`||p_vis|| <= 2.5` holds on `100%` (`602 / 602` specimens)**: `mean ||p_vis|| = 1.697 / 1.750` (`04 K / 04 G`) and `1.502 / 1.465` (`05 K / 05 G`). Thus zero episodes required rejection under the `2.5` ceiling.

## 2. Full Native vs Radial Attenuation `c = 2.5` & Crossed (`k = 0, 16, 64`) Outcomes (`Resolving B4`)

| Panel | `Full (c=4.0)` `||P||` / Clips / CLL | `Full_Radial (c=2.5)` `||P||` / Clips / CLL | `C-PCA_k16 (c=4.0)` CLL | `C-PCA_k16 (c=2.5)` CLL |
|---|---|---|---:|---:|
| `20261204 Pop_K` | `2.410` / `4` / `0.7446` | `2.347` / `2` / `0.7458` | `0.7482` | `0.7491` |
| `20261204 Pop_G` | `2.419` / `1` / `0.7213` | `2.362` / `0` / `0.7219` | `0.7255` | `0.7260` |
| `20261205 Pop_K` | `2.299` / `0` / `0.8203` | `2.271` / `0` / `0.8202` | `0.8217` | `0.8215` |
| `20261205 Pop_G` | `2.317` / `0` / `0.8393` | `2.293` / `0` / `0.8390` | `0.8396` | `0.8394` |

- **Finding (`Decision E` Not Primary Driver in Same-Host Clean Regime):** Unlike `III-DYN` (`72.2%` immediate step-0 clipping at `||P|| = 4.0`), native clean-host `P_pref` naturally sits at `||P|| = 2.30–2.42` (`1.58–1.70` free norm headroom, `0–4` clips total across `S=4` steps). Clamping `c = 4.0 -> 2.5` reduces the few `20261204` clips (`4 -> 2`, `1 -> 0`) with negligible net effect (`-0.0003` to `+0.0012` nat CLL). Same-host developmental loss under `Vis_Only_k0` / `C-RND` therefore reflects **missing nullspace structure**, not excess installation norm.
