# GF1-P0 First Light · Resource Stop Closeout

**Run:** `GF1-P0-FIRST-LIGHT-20261203-01`  
**Disposition:** `PRESERVED_STOP_RESOURCE_GATE`  
**Qualification:** HOLD

The sealed contract and independent pre-model audit passed. The 32-state DEV-A population passed independent audit. Model-phase preflight then stopped at `HOST_TOTAL_MEMORY_BELOW_FLOOR`: Windows `GlobalMemoryStatusEx` reported 34,239,672,320 bytes against the frozen 34,359,738,368-byte floor, a shortfall of 120,066,048 bytes.

A separate physical-module query after the stop reported 34,359,738,368 bytes installed. That observation does not override the measurement method bound by v01. The attempt remains stopped; no in-place correction or retry is permitted under this identity.

The failure occurred before tokenizer/model/CUDA contact. No parity, features, predictions, or scoring were produced. Thus First Light has no task-performance result. Resumption requires a new owner authorization and a versioned contract that prospectively binds the host-memory measurement semantics and a fresh run identity.

The population and all receipts are preserved under `attempt-01`. The accompanying scientist handoff and negative ledger record scope and next decision.
