# Resource Contract (`sbp-03-authority-of-change-v01`)

- **Compute Environment:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `OMP/MKL/OPENBLAS/NUMEXPR_NUM_THREADS=2`, Python `-B` (`sys.dont_write_bytecode = True`, zero `__pycache__`).
- **Windows Scheduling:** Verified `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`) via 64-bit Win32 handles.
- **Memory Guardrails:** Process-tree peak RSS `<= 2.0 GiB`, host free RAM `>= 2.0 GiB` checked before each stage.
- **Execution Time Cap:** Cumulative cap `<= 7,200 s` (`2 hours`), serialized runs (zero concurrent heavy GPU/foreign jobs touched).
- **Storage Guardrails:** Individual `.json <= 2 MiB`, `.csv <= 256 KiB`, `<= 40` `.json`/folder, append-only `RESOURCE-LEDGER.jsonl`, `EXPOSURE-LEDGER.jsonl`, and `DEVELOPMENT-ITERATIONS.jsonl`.
