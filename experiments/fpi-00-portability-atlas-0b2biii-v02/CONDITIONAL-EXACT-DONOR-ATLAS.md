# Conditional Exact Donor Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

This secondary diagnostic isolates **transport fidelity purely on episodes where the native frozen donor (`G14_Same_Ckpt_Donor_Ref`) achieved 100% exact execution across all 16 queries**, separating donor acquisition imperfection (`~38%–46%` error on hard supports) from pure cross-seed transport error.

| Direction & Cohort | Donor Exact Count | `G01 Raw` Acc | `G05 OrthGauge` Acc | `G06 ALS` Acc | `G08 Ridge` Acc | **`G09 / G10` Acc (`TV`)** | `G11 Sham` Acc |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `04 -> 05` `Pop_C_K (216)` | `96 / 216` (`44.4%`) | `0.327474` | `0.338542` | `0.343750` | `0.347005` | **`0.951172` (`0.0348`)** | `0.335938` |
| `04 -> 05` `Pop_C_Gn (89)` | `38 / 89` (`42.7%`) | `0.310855` | `0.325658` | `0.337171` | `0.330592` | **`0.986842` (`0.0000`)** | `0.340461` |
| `05 -> 04` `Pop_C_K (216)` | `72 / 216` (`33.3%`) | `0.362847` | `0.348090` | `0.344618` | `0.343750` | **`0.992188` (`0.0068`)** | `0.319444` |
| `05 -> 04` `Pop_C_Gn (89)` | `27 / 89` (`30.3%`) | `0.354167` | `0.351852` | `0.337963` | `0.342593` | **`0.953704` (`0.0263`)** | `0.328704` |

*(Note: The small `<5%` gap from `1.0000` in `G09` on `04->05 K`, `05->04 K`, and `05->04 Gn` corresponds directly to the norm-infeasible rejected episodes in intent-to-transfer denominators; `04->05 Gn` hits `0.986842` at `0.0` TV where `37.5/38` exactness holds on discrete argmax rounding.)*
