# ORRÆA × CRYSTALLIS Rollback & Operational Runbook

## Switching Back to Sovereign Default
1. Stop CRYSTALLIS daemon instance and start `phoenix-embedd --profile legacy --dim 768 --ort-dylib <path>` (or restore `numerical_pipe` to Sovereign daemon pipe).
2. Remove any `compatible_numerical_spaces` bridge entries from `HostConfig` if strict Sovereign isolation is desired.

## Index & Generation Rollback
- Failed or aborted `ingest_chapter_manuscript` runs never flip the active `NumericalTq4` generation (`status = 'active'` remains untouched).
- Frozen `.phxe1` / `.phxq1` stores are opened read-only and never mutated.

## Custody & Corruption Checks
- `c6b_frozen_v1.crbin` is verified on every load against full 64-hex `FROZEN_C6B_BLAKE3`. Corrupted bundles fail closed before pipe startup.
