# Resource Contract (`sbp-02r-robust-selective-change-v01`)

- **Compute Mode:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `OMP/MKL/OPENBLAS/NUMEXPR_NUM_THREADS=2`, `python -B` (`sys.dont_write_bytecode = True`, zero `__pycache__` allowed at exit).
- **OS Process Discipline:** Verified Windows `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`) in every runner via `ctypes` 64-bit Win32 handles.
- **Memory Bounds:** `<= 2.0 GiB` process-tree peak RSS; verify host free RAM `>= 2.0 GiB` before heavy blocks.
- **Time Cap:** Serialized CPU budget `<= 7200 s` cumulative (`2h` proposed carryover, owner override), expected actual runtime `< 60 s`.
- **Library Ingestion Guardrails:** Individual JSON files `<= 2 MiB`, CSV `<= 256 KiB`, `<= 40` `.json` files per leaf folder; `RESOURCE-LEDGER.jsonl`, `EXPOSURE-LEDGER.jsonl`, and `DEVELOPMENT-ITERATIONS.jsonl` maintained append-only for every stage.
