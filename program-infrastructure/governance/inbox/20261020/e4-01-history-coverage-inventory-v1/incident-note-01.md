# E4-01 Historical Coverage Inventory: Access Incident 01

Date: 2026-10-20
Status: Preserved; no experiment or source artifacts modified.

## Affected file

- Path: D:\codex-runs\fas-s05-crossed-representation-readout-decomposition-v07\event-populations-v01.json
- SHA-256 already computed during the opening operation: 3637a78e6d48d66c0c8c4106a3984d9c5dc2a38beb2289cada91e98d0ee6e4bb
- Byte length: not observed. Do not reopen or re-stat this file for this incident note.

## Operation and exposure estimate

A PowerShell metadata-extraction command called Get-Content -Raw | ConvertFrom-Json and recursively emitted selected identifier fields. The file was parsed in full by the process; the tool output was truncated. The exact file byte length and total parsed record count were not captured and will not be recovered by reopening it.

Approximately 12 row-like records and the beginning of one quartet/event record were visible to the model, about 40 rendered field lines (roughly 2–3 KB of text). The visible fields included numeric context/entity IDs, a world-seed field, and generated event/quartet identifiers. Their values are intentionally not repeated here and are excluded from the inventory and all comparator design.

The same command also computed the file SHA-256 above. No population body was written or changed.

## Containment

- Do not read, hash, reopen, or use this file's contents for tuple enumeration, membership checks, freshness decisions, or comparator design.
- Keep the S05/related population-coverage classification unresolved pending an authorized source/metadata-only closure path.
- No generator, simulation, test, model, tokenizer, CUDA, or GPU operation was run. No grant, exposure, or experiment execution was requested.
- All other work in this task remains limited to sealed manifests, receipts, protocols, source identities, and registry metadata; no further term-inventory contents will be read.
