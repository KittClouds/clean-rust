# RESOURCE-CONTRACT · `CLAUDIA-GF-A01`

- **Execution Hardware:** **CPU ONLY** (`CUDA_VISIBLE_DEVICES="-1"`, zero GPU allocation, `torch.cuda.is_initialized() == False`).
- **Thread Cap:** Maximum **2 computational threads** (`OMP_NUM_THREADS=2`, `MKL_NUM_THREADS=2`, `OPENBLAS_NUM_THREADS=2`, `NUMEXPR_NUM_THREADS=2`, `torch.set_num_threads(2)`, `torch.set_num_interop_threads(1)`).
- **Process Priority & Serialization:** Strictly **1 Python compute process at a time** (serialized), with Windows `BELOW_NORMAL_PRIORITY_CLASS` (`0x00004000`) verified via `kernel32.GetPriorityClass`.
- **Memory Limits:** Target incremental process-tree RSS ceiling `<= 2.0 GiB` (`2,048 MiB`); verify host free physical RAM `>= 2.0 GiB` prior to launch (`kernel32.GlobalMemoryStatusEx`).
- **Cumulative Execution Budget:** `120` wall/CPU review minutes initial budget (`src/common/resource_guard.py` logs elapsed wall, CPU user+kernel time, peak working set, and host RAM to `RESOURCE-LEDGER.jsonl` on every run).
- **Bytecode Suppression:** Always invoke Python with `-B` and set `sys.dont_write_bytecode = True`.
- **Resource Taxonomy:** Distinguish persistent model parameter bytes, exported state bytes, internal transient activation/buffer memory, external codebook/cache bytes, and wall/CPU compute time.
