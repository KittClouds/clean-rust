# ABYSS · Our Space · Greenfield I

## GF-00 / GF-01 engineering closeout

**Campaign:** `abyss-our-space-gf-01-v01`  
**Engineering disposition:** bounded GF-01 reference skeleton implemented  
**Scientific qualification:** **HOLD**  
**Next stage:** GF-02 remains unstarted and requires scientist review

## Completed

- Retrieved and hash-pinned the current ORRÆNIX architecture specification and its four mathematical predecessors. The source and predecessor identities are recorded in `SOURCE-MANIFEST-V01.json`.
- Implemented geometry-neutral Rust contracts for namespace-qualified identity, source and revision binding, typed relationships, scope, permissions, generation, operation requirements, precision, tie-breaking, and exact/unknown/unsupported/refused results.
- Implemented independent reference instruments for typed BFS reachability, Boolean transitive closure, strongly connected components, rooted-forest ancestry, lowest common ancestor, weighted tree paths, deterministic binary64 scoring, and exact dyadic dot products.
- Built deterministic synthetic DEV, SELECT, and STRESS populations. Their object, source, relation, scope, and generation identifiers are disjoint and checked by an executable test.
- Compared BFS with the closure oracle for 1,424 ordered pairs: zero mismatches. Independently checked five exact dyadic cases with Python rational arithmetic: zero mismatches.
- Passed 22 Rust unit tests, strict workspace Clippy, and the optimized deterministic result runner. The Rust workspace has no third-party dependencies and makes no semantic encoder calls.

## Census boundary

The full ORRÆNIX archive population was not accessible through the current bounded views. The Library listing returned a 20-record sample; the graph projection contained 32 nodes and 29 typed `produced` relations, was depth-limited and truncated, and was not rooted in ABYSS. These views were excluded from ABYSS counts. Actual archive object, revision, edge, evidence, numerical-payload, update, and completeness statistics remain unavailable.

The three generated populations are synthetic controls, not observations of the archive. Their exact generated contents and summary measurements are retained locally in `results/` and identified in `POPULATION-MANIFEST-V01.json`.

## Environment and repair record

Build output was placed on D: because G: had only 245,760 bytes free and is assigned to another campaign. No campaign-specific hard resource caps were supplied, so disk and memory values are recorded as point-in-time observations; hard process containment was not applied. See `RESOURCE-PREFLIGHT-V01.json`.

The final check initially exposed a Clippy argument-count warning in the synthetic relation builder. Grouping its identity fields into a typed value fixed the warning, and the full run passed. Other early compile diagnostics were corrected during development, but their full compiler transcripts and precise patches were not retained. This limitation is recorded rather than reconstructed. See `results/GF01-REPAIR-ATTEMPTS-V01.json`.

## Limits and next review

This closeout does not establish a complete archive census, mathematical proof, semantic correctness, geometric suitability, candidate-body utility, performance or memory advantage, lifecycle behavior, production readiness, or scientific acceptance. Finite synthetic parity is bounded implementation evidence only. No candidate body was constructed or tuned, no sealed holdout was accessed, and no production source was changed.

Malformed or interrupted persisted-fixture loading remains untested because there is no fixture-file loader in this workspace; generated fixture JSON is output-only.

Scientist review should assess the source-bound requirements, whether the synthetic controls exercise the intended distinctions, and whether the exact arithmetic and traversal semantics match the frozen architecture. Keep qualification on HOLD until that review and the actual source-population limitation are addressed. Do not infer authorization for GF-02 from this closeout.
