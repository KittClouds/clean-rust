# Resource Contract (`sbp-04-ff-mosaic-memory-frontiers-v01`)

- **Compute Environment:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `OMP/MKL/OPENBLAS/NUMEXPR_NUM_THREADS=2`, Python `-B` (`sys.dont_write_bytecode = True`, zero `__pycache__`).
- **Windows Priority:** Verified `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`) in every stage runner.
- **Memory & Host Floor:** Process-tree peak RSS `<= 2.0 GiB`; host free RAM `>= 2.0 GiB` verified at launch.
- **Execution Time:** Cumulative budget `<= 7,200 s` (`2 hours`), serialized runs.
- **Files & Logs:** JSON `<= 2 MiB`, `<= 40` `.json`/folder, append-only `RESOURCE-LEDGER.jsonl`, `EXPOSURE-LEDGER.jsonl`, `DEVELOPMENT-ITERATIONS.jsonl`.
