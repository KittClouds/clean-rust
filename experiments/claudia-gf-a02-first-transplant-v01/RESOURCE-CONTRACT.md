# RESOURCE-CONTRACT · `CLAUDIA-GF-A02`

**Initial Bounded Experimental Allocation (Subject to `OWNER:GO`):**

1. **Compute Runtime:**
   - Strictly CPU-only (`CUDA_VISIBLE_DEVICES="-1"`, `cuda_initialized == false` verified).
   - Thread caps (`OMP_NUM_THREADS=2`, `MKL_NUM_THREADS=2`, `torch.set_num_threads(2)`, `torch.set_num_interop_threads(1)`).
   - Verified Windows `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`).
   - Strictly serialized execution (maximum 1 Python compute process active at a time).
   - Bytecode suppressed (`python -B`, zero `__pycache__`).
2. **Memory & Cumulative Review Caps:**
   - Incremental process-tree RSS ceiling target: `<= 2,048 MiB` (`2.0 GiB`).
   - Minimum available host RAM preflight floor: `>= 2,048 MiB` (`2.0 GiB`).
   - Initial cumulative CPU execution review budget: **`120` minutes** (`7,200 CPU s`). Stop, preserve partial state, and request explicit Owner extension if approached.
3. **Bounded Adaptation & Fitting Allocations (Not Scientific Ceilings):**
   - **Interface-only fitting (`I3..I5`):** `<= 25,000` trainable parameters, `<= 1,000` optimization updates per arm.
   - **Local recipient-interface adaptation / joint seam (`I6..I7`):** `<= 50,000` trainable parameters, `<= 1,000` optimization updates per arm.
   - **Pilot before broad runs:** Execute timing & memory pilots on small batches first before scaling to multi-seed or fresh-family sweeps.
4. **Full Cost Accounting (`§12.4`):** Every arm logs `donor_params`, `recipient_params`, `adapter_params`, ephemeral `D_ID=64` allocation, `N x N` dense pair allocations (`tp_edge`, `e_ep`, `E`), `g` construction latency, total end-to-end `ms/root`, peak RSS MiB, and private bytes in `RESOURCE-LEDGER.jsonl` & `INTERFACE-RESOURCE-LEDGER.jsonl`.
