# GF1-P0 First Light · Negative and Stop Ledger

**Run:** `GF1-P0-FIRST-LIGHT-20261203-01`  
**Qualification:** HOLD

- A direct-script `prepare` invocation exited zero without running the sealed orchestrator function. The follow-up population audit correctly stopped because no attempt existed. This was an invocation no-op, not a population or scientific failure. The same sealed `main()` was then invoked explicitly; population preparation and independent audit passed. See `GF1-P0-PREPARE-NOOP-DIAGNOSTIC-v01.json`.
- The model-phase resource preflight stopped at `HOST_TOTAL_MEMORY_BELOW_FLOOR`. The sealed check used `GlobalMemoryStatusEx`: 34,239,672,320 bytes against a 34,359,738,368-byte floor (short by 120,066,048 bytes). A separate post-stop physical-module query returned 34,359,738,368 bytes; it does not override the frozen check.
- No tokenizer, model weights, CUDA context, feature extraction, parity panel, predictions, or truth opening occurred in the stopped model phase. Encoder rows/batches and GPU seconds were all zero.
- This is an engineering resource-measurement stop only. It establishes no task-performance result, negative or positive. Do not retry, alter the floor, or reinterpret the measurement under this run identity.
