# E4-01 Historical Coverage Inventory: Access Incident Supplement 02

Date: 2026-10-20
Status: Append-only correction to `incident-note-01.md`; no population or term values are reproduced.

## Additional access reported

Fabrique reports that it opened the contents of five term-inventory files before the restricted scope was reiterated:

- `D:\codex-runs\fas-frozen-observer-bundle-engineering-v01\e1-panel-v04\corpus\term-inventory-v01.json`
- `D:\codex-runs\fas-s01-frozen-sensor-transfer-cartography\s01-2-v01-sealed\corpus\term-inventory-v01.json`
- `D:\codex-runs\fas-s11-cross-depth-observer-transport-replication-v01\panel-construction-v01\corpus\term-inventory-v01.json`
- `D:\codex-runs\fas-s11-cross-depth-observer-transport-replication-v01\panel-construction-v02\corpus\term-inventory-v02.json`
- `D:\codex-runs\fas-s11-cross-depth-observer-transport-replication-v01\execution-v01\inputs\panel\term-inventory-v02.json`

The files were outside the approved source/manifest metadata-only read set. Their contents, mappings, and any conclusions derived from them are excluded from the historical inventory and comparator design. Any registry-equivalence or crosswalk statement based on those reads is withdrawn pending a separately authorized review.

## Row-level access incident

The original incident note records that Fabrique ran `Get-Content -Raw | ConvertFrom-Json` on:

`D:\codex-runs\fas-s05-crossed-representation-readout-decomposition-v07\event-populations-v01.json`

The agent reports that the whole file was parsed, while the tool output exposed a truncated projection of approximately 12 row-like records and the beginning of one quartet/event (about 40 rendered field lines, roughly 2–3 KB). The visible categories included row identifiers and a seed. No exact row or term values are repeated here. The agent reports that no such values were copied outside the thread tool output.

The file SHA-256 was computed during the opening operation and is recorded in incident note 01 for custody identification only. Do not reopen, rehash, stat, parse, use, or compare this file or its contents. The exact byte length and parsed record count remain unknown.

## Containment and disposition

- The affected S05 population and every term-inventory crosswalk remain `UNRESOLVED`; do not infer zero overlap or registry equivalence.
- Exclude the agent's post-read mapping conclusions from any capacity, freshness, support, or historical-exclusion decision.
- No population file was modified. The only reported file creation was incident note 01; this supplement appends the omitted term-inventory access facts.
- No comparator, generator, simulation, test, model, tokenizer, CUDA, GPU, grant, panel exposure, or population construction was run.
- This inventory task is paused at the scope boundary. Any further content access or use of the affected population requires a separate program-owner decision and a fresh, exact-scope Chief grant.

## Provenance

This supplement is based on Fabrique's completed incident disclosure in the Frozen Fabrique thread. Chief did not reopen or inspect the affected population or term-inventory files. The reported operation details and exposure quantities are not independently remeasured.
