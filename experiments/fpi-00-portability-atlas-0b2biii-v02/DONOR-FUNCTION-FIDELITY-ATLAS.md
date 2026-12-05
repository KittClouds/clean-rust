# Donor Function Fidelity Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Screen S2 Evaluation (`<= 5 pp` acc drop, `<= 0.05` CLL increase, `<= 0.05` TV vs `G14_Donor_Ref`)

| Direction & Cohort | `G14 Donor` (`acc / cll`) | `G05 OrthGauge` (`Delta acc / Delta cll / TV`) | `G08 VecRidge` (`Delta acc / Delta cll / TV`) | `G09 / G10 Reader & Hybrid` (`Delta acc / Delta cll / TV`) | `G13 Portable Soft` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `04->05` `Pop_C_K (216)` | `0.6233 / 0.7276` | `-0.2121 / +0.3259 / 0.2970` (**FAIL**) | `-0.1762 / +0.2838 / 0.2970` (**FAIL**) | `-0.0217 / +0.0285 / 0.0155` (**PASS**, 96.8% cov) | `+0.0043 / -0.0019 / 0.0260` (**PASS**) |
| `04->05` `Pop_C_Gn (89)` | `0.6067 / 0.7616` | `-0.1917 / +0.2620 / 0.2780` (**FAIL**) | `-0.1854 / +0.2632 / 0.2813` (**FAIL**) | **`0.0000 / 0.0000 / 0.0000` (EXACT PASS)** | `+0.0042 / -0.0071 / 0.0261` (**PASS**) |
| `05->04` `Pop_C_K (216)` | `0.5576 / 0.8106` | `-0.0825 / +0.1967 / 0.2495` (**FAIL**) | `-0.0836 / +0.1751 / 0.2788` (**FAIL**) | `-0.0026 / +0.0042 / 0.0023` (**PASS**, 99.5% cov) | `+0.0052 / -0.0014 / 0.0309` (**PASS**) |
| `05->04` `Pop_C_Gn (89)` | `0.5428 / 0.8348` | `-0.1278 / +0.2133 / 0.2400` (**FAIL**) | `-0.1103 / +0.2041 / 0.2631` (**FAIL**) | `-0.0140 / +0.0151 / 0.0080` (**PASS**, 97.8% cov) | `+0.0063 / -0.0090 / 0.0329` (**PASS**) |

## 2. Incompatible-Operation Directional Margins (`Pop B`)

- **`04 -> 05`:** `PK_Incompat` (`598` dis-q): `G09/G10` `+0.285942` margin (`0.612040` donor acc) vs `G05` `+0.082700`, `G01` `-0.000889`, `G15_Recip` `-0.223735`. `PG_Incompat_Novel` (`300` dis-q): `G09/G10` `+0.137792` vs `G05` `+0.085356`, `G01` `+0.001063`.
- **`05 -> 04`:** `PK_Incompat`: `G09/G10` `+0.210826` (`0.543478` donor acc) vs `G05` `+0.053338`, `G01` `+0.001337`. `PG_Incompat_Novel`: `G09/G10` `+0.271346` (`0.593333` donor acc) vs `G05` `+0.027626`, `G01` `+0.000834`.
