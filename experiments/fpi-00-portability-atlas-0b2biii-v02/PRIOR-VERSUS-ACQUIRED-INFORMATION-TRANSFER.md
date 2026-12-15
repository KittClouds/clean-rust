# Prior versus Acquired Information Transfer

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Separates static recipient architectural priors (`c_R`, `A_R`) from dynamically acquired plastic state (`P_D`):

1. **Static Recipient Bias Baseline (`G00_Empty`, $P_R = 0$):**
   - `Pop_C_K`: `0.336806` (`05` recipient) / `0.340856` (`04` recipient) — pure uniform ternary chance ($\ln 3 \approx 1.0986$ nats CLL).
   - `Pop B` incompatible margin: `0.000000` (`0` directional preference).
2. **Recipient Bias Offset Transfer (`c_D - c_R`) at Empty Donor ($P_D = 0 \to P_0 = A_R^+(c_D - c_R)$):**
   - Measured in Gate 06: `empty_donor_compiled_norm = 0.09142` (`04->05`, `admissible: True`), `0.08716` (`05->04`, `admissible: True`) — purely calibrating static reader offset differences, contributing zero rule discrimination.
3. **Rule-Specific Acquired Signal Transfer (`G09/G10` vs `G11_Sham` / `G00`):**
   - `G11_Sham_P` (`unrelated rule P_D`): `0.3374 / 0.3299` on `Pop_C_K`, `0.3385 / 0.3111` on `Pop_C_G_Novel`, and `-0.0001 / -0.0013` `PK_Incompat` margin (`chance`).
   - Sham compiled control (`Gate 06` max unrelated accuracy): `0.5037` (`04->05`) and `0.4747` (`05->04`) across random shams vs **`G09` `+0.2755 / +0.1529` (`04->05` / `05->04` `Pop_C_G_Novel` gain over empty)** and **`+0.2859 / +0.2108` `PK_Incompat` causal donor margin**.
   - **Conclusion:** Virtually `100%` of `G09`/`G10` gain is rule-specific acquired information carried in `r_D - c_D = A_D p_D`, not recipient bias transfer.
