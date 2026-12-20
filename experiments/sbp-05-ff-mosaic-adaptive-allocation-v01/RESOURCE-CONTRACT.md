# Resource Contract (`sbp-05-ff-mosaic-adaptive-allocation-v01`)

- **Compute Environment:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `OMP/MKL/OPENBLAS/NUMEXPR_NUM_THREADS=2`, Python `-B` (`sys.dont_write_bytecode = True`, zero `__pycache__`).
- **Windows Scheduling:** Verified `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`).
- **Host Memory:** Peak tree RSS `<= 2.0 GiB`, host free RAM `>= 2.0 GiB`.
- **Actual Dtype Honesty:** Arrays stored/counted at their declared operative dtype (`float32` = `4 B/elem`, `float64` = `8 B/elem`, `int8` = `1 B/elem` + scale); `Stage 0` asserts exact runtime array `.nbytes` matches declared allocation tables.
- **Files & Logs:** JSON `<= 2 MiB`, `<= 40` `.json`/folder, append-only ledgers (`RESOURCE-LEDGER.jsonl`, `EXPOSURE-LEDGER.jsonl`, `DEVELOPMENT-ITERATIONS.jsonl`).
