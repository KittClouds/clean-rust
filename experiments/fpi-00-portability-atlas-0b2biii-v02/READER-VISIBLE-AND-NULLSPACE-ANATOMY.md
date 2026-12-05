# Reader Visible and Nullspace Anatomy

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Using the orthogonal decomposition $P = P_{\text{vis}} + P_{\text{null}}$ where $p_{\text{vis}} = \Pi_{\text{row}(A_s)} p$ (`10` dimensions) and $p_{\text{null}} = (I_{256} - \Pi_{\text{row}(A_s)}) p$ (`246` dimensions) across `Pop_C_G_Novel_89`:

| Seed | Mean $\|P_{\text{vis}}\|_F$ | Mean $\|P_{\text{null}}\|_F$ | Mean $\|P_{\text{tot}}\|_F$ | Visible Squared-Energy Fraction | $P_{\text{vis}}$ vs Native Max Prob Diff | $P_{\text{null}}$ vs Empty Max Prob Diff |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `20261204` | `1.81924` | `2.42134` | `3.09418` | **`37.37%` (`0.373661`)** | `2.9802e-07` | `1.1921e-07` |
| `20261205` | `1.59073` | `2.51874` | `3.03588` | **`30.18%` (`0.301839`)** | `2.0862e-07` | `1.4901e-07` |

## Scientific Caution

Although **`62.6%–69.8%` of $P$'s squared Frobenius energy (`norm ~ 2.42–2.52`)** contributes `< 1.5e-7` probability change at H0 execution (`p_null` behaves identically to `P=0`), **never infer that nullspace directions are unnecessary for future plastic learning (`H1+`)**. Because PlasticCTM reads $e_{\text{post}} = P z$ before computing downstream error updates, nullspace entries shape `e_post` (even `G09` has `104%–107%` operator action error!), which governs subsequent gradient/plastic trajectories.
