# RESOURCE CONTRACT · `SBP-02`

- **CPU-Only Enforcement:** `CUDA_VISIBLE_DEVICES="-1"` set before PyTorch import (`torch.cuda.is_available() == False`, `torch.cuda.device_count() == 0`).
- **Concurrency & Priority:** `OMP_NUM_THREADS=2`, `MKL_NUM_THREADS=2`, `OPENBLAS_NUM_THREADS=2`, `torch.set_num_threads(2)`, `torch.set_num_interop_threads(1)`, serialized process execution, Windows `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`) verified via `GetPriorityClass`.
- **Memory & Time Envelope:** Peak RSS cap `2.0 GiB` (host free RAM floor `>= 2.0 GiB`), soft flight execution ceiling `2` cumulative hours, live `GetProcessMemoryInfo` & `GlobalMemoryStatusEx` logged per run to `RESOURCE-LEDGER.jsonl`.
- **Zero Bytecode Pollution:** `python -B` + `PYTHONDONTWRITEBYTECODE=1` enforced with `0` `__pycache__` check.
