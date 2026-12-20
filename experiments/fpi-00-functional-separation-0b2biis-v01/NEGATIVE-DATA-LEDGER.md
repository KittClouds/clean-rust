# FPI-00 Stage 0B.2B-II-S — Negative Data, Limitations & Watchdog Ledger

## 1. Negative Empirical Findings & Scientific Boundaries (`FPI-00-0B2BII-SEPARATION-V01`)

1. **Ordinary Recurrent State Alone Carries Zero Operation Identity (`h-only` Collapse):** Resetting `P -> 0` while preserving `h_end` (`S100`) collapses accuracy to chance across both seeds and all populations (`Pop_K`: `0.3594 / 0.3403`, `Pop_G`: `0.3394 / 0.3259`, `Pop_G_Novel`: `0.3160 / 0.3021`), recovering **`0` exact complete operations (`joint_omega = 0.0`)** everywhere.
2. **Retained `M` Has Zero Direct Query Readout Effect (`M-only == Empty` Bitwise):** Under `K_M11`'s declared `C_omega(h, P)` readout ABI, `S010` (`M-only`) is bitwise identical (`0.0` diff) to `S000` (`Empty`), and `S101` (`h+P`) is bitwise identical (`0.0` diff) to `S111` (`Native`). *(Boundary caveat: this does not establish that `M` was irrelevant during support-time acquisition.)*
3. **Norm/Spectrum-Preserving Sham `P` Collapses Completely:** Applying pre-locked signed orthogonal row/column permutations (`Q_L P Q_R`, max spectrum diff `<= 1.19e-6`, Frobenius diff `<= 4.8e-7`) drops accuracy to chance (`0.316–0.358`; `5`-seed mean `0.323–0.340`), and adding native `h_end` (`h + Sham_P`) still fails (`0.324–0.346`).
4. **Cross-Seed Disjointness of `7/18` Novel Exact Operations (`Jaccard = 0.0`):** Each seed recovers `7/18` exact `joint_omega` operations in `Pop_G_Novel` (and `P-only` preserves `7/7` in both), **yet the `7` episodes are 100% disjoint between seeds (`0/14` overlap, `Jaccard = 0.0`)**, showing seed-specific learning fragility in upstream `K_M11` acquisition.
5. **`R-Hard` (`5 B`) Proper-Loss Collapse (`CLL > 10` nats):** Discarding distributional uncertainty blows up query Clipped Log Loss from `0.73–0.81` (`R-Soft`) to **`10.15–12.39`** (`R-Hard`), and neither `R-Hard` nor `R-Soft` retains continued plasticity or evidence-retraction state.
6. **Sample Size & Host-Substrate Boundary:** `Pop_G_Novel` remains a small (`18` episodes / `14` clusters) previously opened stratum (`Qualification: HOLD`). `P-only` remains strictly host- and coordinate-bound (`C_omega` + `G1` frame).

## 2. Resource & Predecessor Compliance Record ([RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/RESOURCE-LEDGER.jsonl))

- **Predecessor Noncompliance Preserved:** `0B.2B-I-CM` `Fit_R_M01_s20261204` host-RAM breach (`739.55 MiB < 2,048 MiB`, `NONCOMPLIANT_TRANSIENT_HOST_RAM_FLOOR`) and `65.0 CPU-s` failed billing preserved; `0B.2B-I-G` (`37.8907 CPU-s`) noted as boundary-checked rather than in-phase periodic.
- **Current Stage Billed Failed Setup Attempts (`2.0 CPU-s`):** `3` rapid fail-fast import/key setup runs on `run_0b2biis_gate00_02.py` conservatively billed at **`2.0 CPU-s`**.
- **Clean Stage Execution (`PASS`):** Gates `00–02` (`0.7969 s`) + Gates `03–11` (`~16.42 s`) + billed dev (`2.0 s`) = **`19.2188 / 300.0 CPU-s`** (`280.7812 s` unused), `max_inc_rss = 28.707 MiB`, **`min_avail_ram = 8,599.54 MiB >= 2,048 MiB`** across `23` `0.25 s` periodic + boundary samples (`compliant: true`).
