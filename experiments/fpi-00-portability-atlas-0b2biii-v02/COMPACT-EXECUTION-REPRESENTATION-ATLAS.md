# Compact Execution Representation Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Compares executable representations at `H0` (`Pop_C_G_Novel_89`):

| Representation | Wire Size | Resident Target Host Dependency | `04 -> 05` Acc (`CLL`) | `05 -> 04` Acc (`CLL`) |
| :--- | :--- | :--- | :--- | :--- |
| **`R-Hard` (`5 B`)** (from `II`, not standalone re-fit) | `5 B` (`w0..w3, b`) | Needs external GF(3) DP or reader lookup | *(Failed proper loss in `Stage II`)* | *(Failed proper loss in `Stage II`)* |
| **`G13_Portable_Soft` (`R-Soft`) + `G1`** | **`60 B` (`+ 36 B G1`)** | Zero recipient `P` & zero `19,260 B` `C_omega` core (`36 B` metadata + `GF(3)` compose) | **`0.610955` (`0.754475`)** | **`0.549157` (`0.825867`)** |
| **`G09_Reader_Bridge` (`R-P`)** | `1,024 B` | Requires donor `10,280 B` `(A_D, c_D)` + recipient `19,260 B` `C_omega` | `0.606742` (`0.761595`, 100% cov) | `0.528792` (`0.849929`, 97.8% cov) |
| **`G10_Hybrid_Bridge` (`R-P + Gauge`)** | `1,024 B` | Same as `G09` + `2,048 B` (`G_in, G_out`) | `0.606742` (`0.761595`) | `0.528792` (`0.849929`) |
| **Exact `GF(3)` RREF Incumbent** | **`30 B`** | Exact algebraic elimination (no neural weights) | **`1.000000`** (`0.078125 s` total) | **`1.000000`** (`0.078125 s` total) |

`G13` proves **Decision E**: compact `60 B` soft coefficient beliefs travel across hosts cleanly without any neural state alignment or norm ceiling rejection (`100%` coverage).
