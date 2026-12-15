# Ordinary Computational Comparator Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Every transport claim in Camp III is anchored against strong non-transplanted and symbolic comparators:

| Comparator | Category | Bytes Required | CPU-s (`89` eps) | `Pop_C_G_Novel_89` Acc | `Pop_C_K_216` Acc |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`Exact GF(3) Gaussian Incumbent`** | Task-specific symbolic solver | `30 B` (RREF) | `0.078125 s` | **`1.000000`** | **`1.000000`** |
| `G15_Recip_Self_Acq_Ref` | Native recipient self-learning (`u300`) | `193,088 B` core | Native forward pass | `0.5428` (`05`) / `0.6067` (`04`) | `0.5576` (`05`) / `0.6233` (`04`) |
| `G14_Same_Ckpt_Donor_Ref` | Native donor execution reference | `193,088 B` core | Native forward pass | `0.6067` (`04`) / `0.5428` (`05`) | `0.6233` (`04`) / `0.5576` (`05`) |
| `G13_Portable_Soft` | Compiled `R-Soft` soft beliefs | `60 B + 36 B` | Negligible | `0.6110` / `0.5492` | `0.6276` / `0.5628` |
| `G00_Empty` | Recipient prior without acquired $P$ | `0 B` transmitted | Negligible | `0.3483` / `0.3518` | `0.3368` / `0.3409` |
| `G11_Sham_P` | Unrelated donor negative control | `1,024 B` | Negligible | `0.3385` / `0.3111` | `0.3374` / `0.3299` |

All neural-state bridges (`G05`, `G06`, `G08`, `G09`, `G10`) remain strictly bounded above in accuracy by donor execution (`0.53–0.61`) and well below exact `GF(3)` inference (`1.0000`), preventing any false claim of neural superiority over exact finite-field solving.
