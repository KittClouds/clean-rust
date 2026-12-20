# Independent History Functional Equivalence

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Evaluates Gate 03 causal-history independence across:
1. **`Pop B · Compatible Cohorts` (`PK_Compat`, `PG_Compat` — matched rule across donor & recipient history):**
   - `04 -> 05`: `PK_Compat` `G09/G10` `0.642361` vs `G14` `0.655093` (`0.9815` cov) and `G15_Recip` `0.516204`; `PG_Compat` `G09/G10` `0.607639` vs `G14` `0.637731` (`0.9630` cov).
   - `05 -> 04`: `PK_Compat` `G09/G10` `0.556713` vs `G14` `0.568287` (`0.9815` cov); `PG_Compat` `0.532407` vs `G14` `0.564815` (`0.9444` cov).
2. **`Pop B · Incompatible Cohorts` (`PK_Incompat`, `PG_Incompat`, `PG_Incompat_Novel` — conflicting rule across donor & recipient history):**
   - `04 -> 05`: `PK_Incompat` (`598` dis-q) `G09/G10` donor margin **`+0.285942`** (`0.612040` donor acc) vs `G15_Recip` `-0.223735`; `PG_Incompat` (`592` dis-q) **`+0.233565`**; `PG_Incompat_Novel` (`300` dis-q) **`+0.137792`** (`0.483333` donor acc).
   - `05 -> 04`: `PK_Incompat` `G09/G10` **`+0.210826`** (`0.543478`); `PG_Incompat` **`+0.183958`** (`0.520270`); `PG_Incompat_Novel` **`+0.271346`** (`0.593333`).
3. **Zero-State Controls (`G00_Empty`, `G11_Sham`):** Confirms recipient history does not leak through frozen bias/weights (`PK_Incompat` margin `0.000` / `-0.0001`).
