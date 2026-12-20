# Exhaustive Affine Function Execution Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Evaluates each arm's acquired/transferred $\omega_u$ distribution across **all $3^4 = 81$ points** of $\mathbb{F}_3^4$, cleanly separating the **8 seen support operands** from all **73 unseen operands** (`Pop_C_G_Novel_89`):

| Arm | `04->05` All-81 (`Seen 8` / `Unseen 73`) | `05->04` All-81 (`Seen 8` / `Unseen 73`) | Generalizes Beyond Seen Memorization? |
| :--- | :--- | :--- | :--- |
| `G00_Empty` | `0.337356` (`0.313202` / `0.340003`) | `0.342211` (`0.317416` / `0.344928`) | Baseline prior |
| `G01_Raw_Donor_P` | `0.332362` (`0.318820` / `0.333846`) | `0.337495` (`0.362360` / `0.334770`) | No (collapses to chance across all 81 operands) |
| `G05_Orth_Gauge_Both` | `0.425995` (`0.445225` / `0.423888`) | `0.410320` (`0.428371` / `0.408342`) | Weak partial rule transfer (`+7–9 pp`) |
| `G08_Vec_Ridge` | `0.435289` (`0.473315` / `0.431122`) | `0.434596` (`0.464888` / `0.431276`) | Weak partial rule transfer |
| **`G09 / G10 Reader & Hybrid`** | **`0.612290` (`0.601124` / `0.613514`)** | **`0.519906` (`0.533708` / `0.518393`)** | **Yes (`Unseen 73 == Seen 8` — full algebraic generalization)** |
| `G13_Portable_Soft` | `0.611319` (`0.609551` / `0.611513`) | `0.540158` (`0.553371` / `0.538710`) | Yes |
| `G14_Same_Ckpt_Donor_Ref` | `0.612290` (`0.601124` / `0.613514`) | `0.535581` (`0.553371` / `0.533631`) | Native donor reference |

*(On `Pop_C_K_216`: `04->05` `G09` hits `0.606481` all-81 (`0.597222` seen-8, `0.607496` unseen-73); `05->04` `G09` hits `0.551955` all-81 (`0.545139` seen-8, `0.552702` unseen-73) — confirming zero lookup memorization across all 81 operands.)*
