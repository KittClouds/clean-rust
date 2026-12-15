# GF1-P0 First Light · Corrected Negative and Stop Ledger v02

**Run:** `GF1-P0-FIRST-LIGHT-20261203-01`  
**Disposition:** `PRESERVED_STOP_INFORMATION_BOUNDARY_AND_RESOURCE_GATE`  
**Qualification:** HOLD

1. The direct-script `prepare` command was a no-op because the sealed orchestrator lacks a `__main__` entrypoint. Its follow-up audit failed on an absent manifest. The same sealed `main()` was later invoked explicitly; no source or contract was changed. See `GF1-P0-PREPARE-NOOP-DIAGNOSTIC-v01.json`.
2. Population preparation read escrowed `DEV-A-TRUTH.jsonl` to count construction cells. The independent population auditor read the same escrow before any prediction commit and used construction labels, valid-action identities and hidden graph edges. This violates the sealed post-commit truth-opening rule. Runtime did not receive those values, and no model was loaded. See `GF1-P0-BOUNDARY-INCIDENT-CORRECTION-v01.json`.
3. Model-phase preflight stopped at `HOST_TOTAL_MEMORY_BELOW_FLOOR`: `GlobalMemoryStatusEx` reported 34,239,672,320 bytes versus 34,359,738,368 required (short by 120,066,048 bytes).
4. No tokenizer, model weights, CUDA context, feature extraction, parity panel, predictions, prediction commit, or task scoring occurred. No action-performance or relational-understanding claim was established.
5. This identity is permanently stopped. Any further model contact requires a new owner authorization and a new contract that prospectively resolves both the truth-access ordering and host-memory measurement semantics.
