# Negative-Data Ledger

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Per Camp III's honesty contract, every negative empirical outcome, rejected arm, pre-run defect, and counterexample is preserved intact:

1. **Refuted Hypothesis — Orthogonal Cross-Seed Operator Equivalence (`Decision A` NOT SUPPORTED):**
   - `G05 OrthGauge` and `G06 MatrixALS` both fail Screen S2 (`acc drop 13–21 pp > 5 pp`, `TV 0.24–0.30 > 0.05`) and Screen S4 (`held-out action err 48.1%–51.6% > 10%`). Root cause localized to sample Gram non-isometry (`Z` `0.7138`, `E_post` `0.6988`).
2. **Rejected Arm — Condition-Bounded Nonorthogonal GL (`G07`):**
   - Rejected pre-evaluation in **both** directions (`cond_in = 3,162.7 / 2,209.2`, `cond_out = 3.47M / 6.42M > 100.0`) because `E_post` has effective rank `~3.8` (`cond 20k–65k`). Zero Pop C inference performed on rejected matrices (`0%` coverage).
3. **Refuted Brute-Force Rescue — High-Dimensional Vectorized Ridge (`G08`, `66,048` params):**
   - Achieves only `0.421–0.474` acc (`~11–18 pp` behind donor), rejects `3/89` `04->05` `Pop_C_Gn` norms, and blows up full-space reader compatibility (`15.83x / 13.40x`).
4. **Refuted Naive Identity — Raw Cross-Seed `P` (`G01`, `Decision D` NOT SUPPORTED):**
   - Collapses to chance (`0.321–0.350` acc, `PK_Incompat` margin `-0.0009 / +0.0013`).
5. **Measured Compilation Ceiling — Asymmetric Norm Rejections (`G09/G10`, `Decision F`):**
   - `2/89` (`05->04` `Pop_C_Gn`), `7/216` (`04->05` `Pop_C_K`), `1/216` (`05->04` `Pop_C_K`), and `2%–5.6%` across `Pop B` exceed `P_max = 4.0` and are recorded honestly as rejected (`P_installed = 0`), never clipped.
6. **Billed Development Run Failure (`task-4305`):**
   - First runner aborted in `0.5 CPU-s` due to missing `scipy` dependency; fixed via pure-NumPy Hungarian matcher (`camp3_core.py`), billed in `RESOURCE-LEDGER.jsonl`.
7. **Economic Negative Result:**
   - No neural transport mechanism breaks even against exact `GF(3)` Gaussian elimination (`1.0000` acc, `0.078125 s`).
