# AETHER-MNEMOSYNE · `aether-mnemosyne-a001` Discovery Ledger

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

| ID | Finding | Evidence | Status |
| --- | --- | --- | --- |
| `AM-D01` | Exact 1-step Q4 Integer Delta-Rule (`Σ1+`, `8,192 B`) cures Hebbian contradiction cancellation (`48.82% → 97.02%`) with `max_abs_mdel = 391` (`0` `i16` overflows). | `AM-A001-CAPACITY.csv` | Verified (`ai_only`) |
| `AM-D02` | Exact integer FWHT (`H^2 = 64 I`, `0` mismatches) compresses XOR-convolutional operators **`64×`** (`8,192 B → 128 B`), jumping unseen `4 → 32` generalization from `57.47% → 82.41%` while honestly losing on random recall (`66.72%` vs `100%`). | `AM-A001-SPECTRAL.csv` | Verified (`ai_only`) |
| `AM-D03` | `64 B` of synthesized `16 B` `AM_Fast_Op_16` descriptors yield **`256/256` (`100.00%`)** zero-shot 2/3-hop composition on unseen initial states (`0` norm viols) vs `0/256` `Σ0` KV. | `GATE-RECEIPT.json` (`am_g3_s4a`) | Verified (`ai_only`) |
| `AM-D04` | Calibrated `tri_hop` denoising witness (`500/640/800`) rescues `4` valid chains that briefly dipped at `hop1` (`658..683`) before sharpening at `hop2` (`843..1016`), achieving `124/128` (`96.88%`) / `128/128` (`100.00%`) on charter seeds and **`487/512` (`95.12%`) / `507/512` (`99.02%`)** on fresh `128`-seed held-out. | `AM-A001-RECURRENT.csv` | Verified (`ai_only`) |
| `AM-D05` | Multi-region `Aether_Region_64` lattice over `AXON` `64 B` frames achieves `0 B` dormant traffic, `32/32` stale rejected (`0` leaked), `32/32` echo poisons blocked, `128/128` dups suppressed, and `0` norm violations. | `GATE-RECEIPT.json` (`am_g5_lattice`) | Verified (`ai_only`) |
| `AM-D06` | (`Aether-Ω v2`) Exact 4-fold `LOO` selector (`>= 160/256`, zero test leakage) classifies **`16/16` structured + `16/16` random** (`91.61%` aggregate, `+12.34 pp` vs best fixed arm, `4,160 B` avg = `-49.2%`). | `AM-V2-RECEIPT.json` | Verified (`ai_only`) |
| `AM-D07` | (`Aether-Ω v2`) `512 B` factorized `Σ2+` achieves `100.00%` overwrite & `128/128` 3-hop recovery (`16×` smaller than `8,192 B` dense `Σ1+`); `4 × 16 B` operators expand exact accessibility volume `1 → 5 → 16 → 45` (`0` norm viols). | `AM-V2-RECEIPT.json` | Verified (`ai_only`) |
