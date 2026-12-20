# PH-05 · Evaluation Protocol & Pre-Frozen Fixtures

**Campaign:** `pharos-ph05-confluence-v01`  
**Status:** Frozen prior to test execution and performance screens.

## 1. Synthetic Mechanism Population (Sec 40) & Pre-Frozen Truth
Constructed multi-topic BC1 isolated store + aligned `FixtureAuthority::with_explicit_withdrawals` + registered/proposed graph relations (`DependsOn`, `Supersedes`, `Supports`, `Contradicts`) + aligned L2-normalized 16-D `NativeVectorOrgan` ExactBacked 4-bit generation (`space_primary`, plus mismatching 8-D `space_other` for wrong-space refusal):
- Direct lexical revisions (`literal query match`),
- Alias-only revisions reachable only via Pharos registered identity labels/aliases,
- Structural witness + approximate spelling variation captures,
- Numerical-only semantically aligned revisions (cosine aligned without exact lexical overlap),
- Registered graph chains (`a -> b -> c` via `DependsOn`),
- Decoy / proposed revisions (`Contradicts` / `Supports`, must remain unreached),
- Irrelevant identical-surface decoys (`exact identity without structural obligation`),
- Denied resources (`doc://denied/*`), historical superseded revisions (`r1 -> r2`), and distinct resources with identical payload bytes (`doc://dup-a`, `doc://dup-b`).

Expected evidence sets (`truth_sets`) and coordinate relations (`Equal`, `Contains`, `Overlaps`, `Adjacent`, `RegisteredPath`, `Distinct`) are specified independently before running production Confluence routes (`tests/independent_oracle.rs`).

## 2. Cross-Domain Transfer Observation Bank (Sec 41)
Small permitted non-synthetic cross-domain excerpt bank covering:
- **Narrative domain excerpt:** character alias/merge, attributed speech structural cue + approximate spelling recovery, provenance across superseded draft revisions.
- **Non-narrative technical/regulatory excerpt:** multi-token technical specification identifier (>4 tokens + Unicode), supersession dependency edge, verified UTF-8 interval extraction.
Marked explicitly as cross-domain mechanism transfer observations (not claiming open-web/production NLP recall).

## 3. Hypotheses & Economic Attribution (H1–H6, Arms A–E)
- **H1 (Complementarity):** Compare Arm A (single organ) vs Arm D (selective typed) on compound/alias/graph/numerical obligations.
- **H2 (Computational Conservation):** Measure avoided source reads, avoided organ invocations, avoided separate reverse scans (batched vs separate), and compare coordination overhead `C_route + C_transfer + executed + verify` vs Arm B (independent union) and Arm C (fixed cascade).
- **H3 (Compositional Capability):** Verify Circuit VI compound obligation fails under any single Arm A organ yet succeeds under Arm D/E with full provenance DAG.
- **H4 (Direct-Path Preservation):** Confirm direct `Exact` query triggers `0` GENESIS, `0` Graph, `0` First Breath, `0` Thompson, and `0` Approx calls.
- **H5 (Integrity Conservation):** Pass all 20 Sec 42 controls (permission denials, proposed edges blocked, non-resurrection on withdrawal, cache invalidation on previously-empty source, wrong numerical space refusal).
- **H6 (Bounded Resource Composition):** Measure cold/warm activation, shared cache footprint, SQLite/BC1 handles, and OS process memory across Arms B, D, and E without violating exactness or hiding gateway Job boundaries.
