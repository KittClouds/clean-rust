# Scientist handoff · GF1-P0 First Light

**Disposition:** `PRESERVED_STOP_RESOURCE_GATE`  
**Qualification:** HOLD

The v01 contract sealed and passed its pre-model audit. The 32-state DEV-A population (eight per cell; 1,152 candidate rows) passed independent identity and leakage audit. The model phase then stopped before tokenizer/model/CUDA contact because the sealed `GlobalMemoryStatusEx` total-memory measurement was 34,239,672,320 bytes, below the 34,359,738,368-byte floor.

This is not a model-performance result. No observer scored, no parity comparison ran, no predictions were committed, and no DEV-A truth was opened. The population remains developmental material under its original partition; no fitting or qualification claim follows.

**Smallest next decision:** if First Light is to resume, issue a new authorization for a versioned contract that explicitly defines whether the 32-GiB requirement means physical-module capacity or OS-visible total physical memory. Preserve the separate 8-GiB available-memory floor, and bind the selected Windows measurement method before any retry. Use a fresh run identity and seal; v01 remains stopped.
