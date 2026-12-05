# First-Event Computational Anatomy (`Gate 11`)

Inspects event `t=0` of the **Resolving** suffix before trajectories accumulate multi-step divergence across initially `H0` reader-equivalent states (`max |H0 prob diff| <= 2.98e-7`):

## 1. Same-Checkpoint First Event (`H01` vs `H02 Visible-Only` vs `H03 Vis+Rnd`)

| Seed & Cohort | `z_src_diff` (`H01` vs `H02`) | `e_post_diff` | `p_src_tv` | `alpha_diff` | **Forced Linear Disp** (`H01` vs `H02`) | **Closed-Loop Actual Disp** (`H01` vs `H02`) | Local FD Sensitivity (Mean / Max) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `04 Pop_K (216)` | `0.458840` | `0.765967` | `0.170974` | `0.002077` | `0.439335` | **`1.652112` (`3.76x`)** | `0.196505 / 0.413685` |
| `04 Pop_G (85)` | `0.436246` | `0.617807` | `0.149563` | `0.001357` | `0.398551` | **`1.687526` (`4.23x`)** | `0.170443 / 0.341197` |
| `05 Pop_K (216)` | `0.457377` | `0.818792` | `0.172140` | `0.004985` | `0.538497` | **`1.940470` (`3.60x`)** | `0.211311 / 0.494173` |
| `05 Pop_G (85)` | `0.458255` | `0.668093` | `0.150458` | `0.004514` | `0.586782` | **`1.999493` (`3.41x`)** | `0.266011 / 0.388815` |

## 2. Cross-Seed First Event (`X01 G09` vs `X02 G10 Hybrid` vs `X03 RndNull` — Joint Admitted)

| Dir & Cohort | `z_src_diff` (`X02` vs `X01`) | `e_post_diff` | `p_src_tv` | `Closed-Loop Disp` (`X02` vs `X01`) | `Closed-Loop Disp` (`X02` vs `X03`) | Step-0 `p_src_acc` (`X01 / X02 / X03`, `04->05 K`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `04->05 Pop_K` | `0.389873` | `0.720524` | `0.148486` | `1.662451` | `1.741402` | `0.3611 / 0.4213 / 0.3796` |
| `04->05 Pop_G` | `0.363331` | `0.561619` | `0.127250` | `1.591347` | `1.577208` | `—` |
| `05->04 Pop_K` | `0.431360` | `0.623512` | `0.130954` | `1.661918` | `1.730508` | `—` |
| `05->04 Pop_G` | `0.476242` | `0.555076` | `0.132082` | `1.822619` | `1.885753` | `—` |

Notice all three levels of evidence stay cleanly separated: **forced transition** proves linear observability (`0.40–0.59`); **local FD & closed-loop response** prove nullspace perturbations reshape `proj_z -> gru_obs -> out_head -> w_e` immediately (`1.6–2.0` disp); and **causal continuation** determines whether that response helps (`H01` CLL `-0.02–0.05` nats; `X02` vs `X01/X03` `-0.11–0.13` nats) or still fails cross-seed `Class P4`.
