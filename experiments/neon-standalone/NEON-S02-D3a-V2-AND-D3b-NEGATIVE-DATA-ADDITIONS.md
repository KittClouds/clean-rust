# NEON-S02-D3a-v2 & `D3b-v2` Negative-Data Ledger Additions

Appended strictly in accordance with the `NEON-STANDALONE` negative-data preservation contract (all prior `S00`–`S02-D3` entries preserved untouched).

---

### `ND-S02D3V2-01` — Uniform Document Mean-Pooling Suffers Severe Length Dilution on Multi-Paragraph Passages Even With Zero Truncation (`MAX_SEQ_LEN = 1024`)
- **Source:** [s02d3a_v2_ablation_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_v2_ablation_results.json) (`length_shift_non_neon_120`)
- **Finding:** Expanding `LFM3-1.7B-Base` context from `384` to `1024` tokens eliminated `120/120` truncations (`0/120` truncated at `1024`), yet `z_compatibility` accuracy on `120` padded non-Neon `W11–W12` documents (~`480` tokens of operational preamble surrounding a `~25`-token decisive clause) only moved from `40.8% -> 42.5%` (`V2-B`) and `42.5% -> 45.0%` (`V2-D`). Mean-pooling over all document tokens washes out localized relational clauses in long technical passages.

### `ND-S02D3V2-02` — Learned Two-Stage Axis Conditioning Alone (`V2-C`) Does Not Eliminate Cross-Head Logical Inconsistencies
- **Source:** [s02d3a_v2_ablation_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_v2_ablation_results.json)
- **Finding:** In the 2x2 factorial ablation on `W11–W12 / T_test_v2`, feeding predicted axis probabilities into Stage 2 (`V2-C`, `+768` params) without explicit logical consistency still left `26` cross-head inconsistencies on `Data-Base LFM3-Frozen` (`88.13%` vs `V2-A = 89.65%`, `+4/-10`) and `18` on `Data-ModBal`. Explicit operation-aware logical consistency (`V2-B`/`V2-D`) was required to drive inconsistencies to `0` (`94.70%`, `+22/-2` `V2-B` and `35/36 = 97.22%` CF `V2-D`).

### `ND-S02D3V2-03` — Learned `48`-Dim CPU Control Fails `G2` on Fresh `W11–W12` and Regresses Authentic-80 on Zero-Shot Neon Transfer
- **Source:** [s02d3a_v2_ablation_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_v2_ablation_results.json), [s02d3b_v2_neon_transfer_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3b_v2_neon_transfer_results.json)
- **Finding:** `CPU-Combined` failed `G2` across all `Data-Base` and `Data-ModBal` cells (`12/36 = 33.3%` `V2-A`, `18/36 = 50.0%` `V2-B/D` on `W11–W12`, held back by `F01 = 68.1%` on unseen passive templates). On zero-shot `body_only` Neon DEV, `Data-Base__CPU-Combined__V2-B` regressed below `B3` (`78.04%` vs `78.36%`, `-0.32 pp`) and `B5` (`77.86%` vs `77.96%`), crashing authentic-80 corpus contribution (`34.82% -> 30.85%` over `B3`, `38.39% -> 30.46%` over `B5`).

### `ND-S02D3V2-04` — Frozen `LFM3-1.7B-Base` `V2-B` Transfers Positively Zero-Shot Over Matched Controls But Misses the `83.1613%` Target and Leaves `27/83` Resolvable `P_q` Inversions
- **Source:** [s02d3b_v2_neon_transfer_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3b_v2_neon_transfer_results.json)
- **Finding:** On the single frozen `body_only` Neon transfer pass (`beta = 0.50`), `Data-Base__LFM3-Frozen__V2-B` achieved `80.24%` over `B3` (`+1.88 pp [-0.95, +5.40]`; `+6.81 pp [+2.73, +11.62]` vs `LFM3-Random`) and `78.43%` over `B5` (`+0.47 pp [-0.39, +1.49]`), missing the `83.1613%` developmental target by `-2.92 pp` (`-4.73 pp` over `B5`). Resolvable `P_q` inversions moved only from `28 -> 27/83` over `B3` (`31 -> 34/83` over `B5`, `Q17` `1/1` unfixed), OOD candidate abstention was only `1.66%` (`9/543`), and `B5` authentic-80 subset-nDCG regressed `-1.09 pp` (`55.30%` vs `56.39%`). (Secondary `beta = 0.25` sensitivity reached `81.01%`, `+2.65 pp [+0.44, +5.84]` over `B3`, still `-2.15 pp` below target.)

### `ND-S02D3V2-05` — Executable GPU Inference Economics (`372.3 ms` / `3.38 GB` VRAM) Do Not Justify Promotion Over the Sub-Millisecond CPU Stack
- **Source:** [s02d3b_v2_neon_transfer_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3b_v2_neon_transfer_results.json) (`AMD-13`)
- **Finding:** Full executable `LFM3-1.7B-Base` + `V2-B` readout inference cost `372.25 ms` median per query (`621.81 ms` p95, `98.59 ms` unbatched per candidate, `3,377.8 MiB` allocated / `4,380 MiB` reserved VRAM) — **`197.54 ms / pp` and `1,792.5 MiB / pp`** over `B3` (`0.514 ms` CPU) and only `+0.37 pp` above `D2_DetRel_PureCues` (`79.87%` at `1.961 ms` CPU). Under current pooling and zero-shot OOD calibration, GPU semantic reranking is not economically justified on Neon DEV.
