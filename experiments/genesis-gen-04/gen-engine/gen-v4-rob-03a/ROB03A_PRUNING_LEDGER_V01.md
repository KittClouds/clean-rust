# ROB-03A Pruning Ledger v01

| Direction | Decision | Reason |
|---|---|---|
| Exact-equivalence stabilizer for whitespace, title case and separators | Pruned (no work needed) | Parity holds exactly (E0). |
| Case normalization to remove all-caps effect | Not pursued; owner decision | The all-caps change follows designed token protection (`scan_token_spans`), which is intended for identifiers. Changing it would alter the identifier contract. |
| Generic OOV removal or suppression | Pruned | OOV additions change no coverage or delivery in the parent (exact zero dilution). |
| Coverage-dilution correction (uniform-weight model) | Pruned | The parent's law is exact with visible idf weights; the uniform-weight model is not the parent. |
| Depth-competition stabilizer for in-vocabulary additions and typos | Retained as candidate for narrow ROB-03C design | Strong-witness losses from structural-depth competition appear in five (in-vocabulary common addition) and six (typo) fresh audit roots. Exploratory breadth count only. |
| Hyphen-join compound handling | Retained as unresolved (class U) | Compound-span semantics are not settled by the frozen classes. |
| Acquisition-cap (K_A) effects | Pruned for this population | K_A binds in 61 accepted queries, removed no strong witness, and prefix reconstruction matched 981/981. |
| Menu-rank discrimination for directional changes | Retained as a diagnostic, not a stabilizer | Ranking is sensitive (new-need above old-need), membership is not discriminated because the menu exceeds the relevant population. |
| Latency and allocation claims | Not pursued in this flight | Counters and timing are unavailable in this run. ROB-03B owns the capacity and allocation frontier. |
| Query widening beyond 32 groups | Not pursued | Out of scope (ROB-03B). |
| Relationship or identity extraction from perturbation findings | Closed | Out of scope (directive section 26). |
