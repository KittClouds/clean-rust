# PROMETHEUS-a001 · Failure Ledger

1. **Aggregate topology & ablation ties (`161/256` and `169/256`):** no aggregate functional separation observed under synchronous zero-delay ring delivery and mostly symmetric observer noise.
2. **`P06_NEMESIS_SEARCH` lower mean (`137/256` vs `166/256`):** unguided random 4-step register mutations frequently hurt performance compared to structured `P01–P05`.
3. **Single-trial `best_prog` overfitting risk:** `best_prog = 0x573` (`256/256`) was selected on a single trial rather than a multi-habitat holdout panel.
4. **Local ABI-matched kernels:** `main.odin` mirrored `Axon_Event_64`, Belnap merge, and NEMESIS register logic locally rather than directly importing donor packages.
