# FPI-00 Stage 0B.2B-III-T0 — Independent Donor & Recipient Acquisition Atlas (`Gate 03`)

All `432` donor and recipient instances across the `216` locked pairs completed support acquisition independently (`0` cross-instance state sharing, `0` slow-weight updates, `0` evaluator coefficients leaked).

| Specimen | Cohort (`54` pairs each) | Donor `Native / Clean P-only` Acc | Donor `Joint_u` Exact | Recip `Native / Clean P-only` Acc | Recip `Joint_u` Exact | Acq CPU |
|---|---|---:|---:|---:|---:|---:|
| **`K_M11_s20261204`** | `Pair_K_Compat` | `0.6609 / 0.6551` | `44.4%` (`24/54`) | `0.6192 / 0.6227` | `44.4%` (`24/54`) | `0.094 s` |
| **`K_M11_s20261204`** | `Pair_K_Incompat` | `0.6250 / 0.6435` | `44.4%` (`24/54`) | `0.6250 / 0.6435` | `44.4%` (`24/54`) | `0.094 s` |
| **`K_M11_s20261204`** | `Pair_G_Compat` | `0.6238 / 0.6377` | `46.3%` (`25/54`) | `0.6447 / 0.6343` | `46.3%` (`25/54`) | `0.125 s` |
| **`K_M11_s20261204`** | `Pair_G_Incompat` | `0.5405 / 0.5382` | `31.5%` (`17/54`) | `0.5394 / 0.5382` | `31.5%` (`17/54`) | `0.125 s` |
| **`K_M11_s20261205`** | `Pair_K_Compat` | `0.5544 / 0.5683` | `33.3%` (`18/54`) | `0.5313 / 0.5162` | `31.5%` (`17/54`) | `0.109 s` |
| **`K_M11_s20261205`** | `Pair_K_Incompat` | `0.5532 / 0.5532` | `31.5%` (`17/54`) | `0.5532 / 0.5532` | `31.5%` (`17/54`) | `0.094 s` |
| **`K_M11_s20261205`** | `Pair_G_Compat` | `0.5903 / 0.5648` | `35.2%` (`19/54`) | `0.5845 / 0.5903` | `38.9%` (`21/54`) | `0.109 s` |
| **`K_M11_s20261205`** | `Pair_G_Incompat` | `0.5590 / 0.5602` | `33.3%` (`18/54`) | `0.5590 / 0.5602` | `33.3%` (`18/54`) | `0.125 s` |

In every cohort, source Donor clean `P-only` execution matches post-transplant Donor `P` execution on identical common queries with **`0.0` max probability difference** ([PAYLOAD-INTEGRITY-AND-RESET-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/PAYLOAD-INTEGRITY-AND-RESET-RECEIPTS.json)).
