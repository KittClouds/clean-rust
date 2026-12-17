# Scientific closeout receipt · TR01 GF02 (R00 + R01)

Status: accepted within reported scope, pending independent implementation review. Qualification HOLD. No promotion.

## 1. Historical reproduction is by a transcribed harness
The 1220 recorded per-query metric cells (H0 5 methods × 100, H0-SCALE 6 methods × 120; 0 mismatches) were obtained by `native/src/bin/r00_historical.rs`, which transcribes the method bodies of `experiments/phoenix-hybrid-01/src/geometry.rs` (`span_structural_depth`, `run_workstream_f`) and calls the inherited `phoenix-hyperbolic` kernels on the stored pages and dev queries. **The original executable was not run** (it rewrites its own `reports/`). The adapter was found at git commit `7a1c22fe` (the first commit of those sources, a lab snapshot of 2026-12-05 that collected untracked files). The H0-SCALE receipt does not hash the Rust sources, so the bytes that produced the historical run are not proven; agreement is behavioural. Not reproduced: packed-budget metrics, Lorentz H4/H768 and Hopf methods. Ranked lists were not persisted historically, so equality is on metrics only.

## 2. The 1.72 distortion result: definition, extrema, coverage
- Tree: H0-SCALE joined heading tree, 8488 nodes (469 documents, 2978 sections, 5040 spans) under one **synthetic** root (not authoritative).
- Construction: spherical-code directions, dimension 8, tau = 2 (edge length 2 per unit weight, exact lengths).
- Quantity: rho(u,v) = d_H(u,v) / (tau × d_T(u,v)), where d_H is evaluated in the lowest common ancestor's frame.
- Coverage: **every unordered node pair** of the joined tree: 36,018,828 pairs (exhaustive, not sampled); collisions 0.
- Extrema: rho_min = 0.581934, rho_max = 1.000000. Distortion = rho_max / rho_min = 1.7184. Median rho 0.84595. Neighbour MAP 1.0.
- The 1.72 is a property of the joined tree including the synthetic root's edges. Within documents only (per-document frames, 469 frames, 140,216 within-document pairs, exhaustive): median distortion 1.178, max 1.448. Cross-document distances are not computed in per-document frames (refused).

## 3. Depth and precision boundaries of parent-relative coordinates
- Tested: caterpillar trees, depth 4–128 (branching 3), dimensions [2, 8], tau 0.5–4.0; 60 node pairs per configuration; truth from an independent mpmath composition.
- Local frames (parent-relative): max |error| 5.7e-14 (f64), 5.0e-05 (f32); largest root radius tested 463.
- Global coordinates: f64 Poincaré errors up to 2.6e+02; Lorentz (textbook acosh) f64 up to 5.3e+02. Failures begin around depth 8–16 at tau 2–4.
- Not tested: depth beyond 128, tau beyond 4, dimensions other than 2 and 8 in the precision atlas, pairs beyond 60 per configuration, and extended-precision hyperboloid implementations.

## 4. Operations actually evaluated
- LCA-frame distance, exhaustive: joined H0 and H0-SCALE trees; per-document frames (within document); synthetic reference trees.
- Public pairwise API (`structural_distance`) against the bulk evaluator: **500 sampled index pairs** (`k` from 0 to 499, `i≠j`), max |Δ| 4.3663e-07 for H0-SCALE. **Not exhaustive.** This check was described in the registered deliverables as agreement without the sample size; this receipt is the correction (see `POST-REGISTRATION-CHECKS-a001.json` / `receipts/CORRECTIONS-APPEND-ONLY.md`).
- Anchored product metric D² = αθ² + β(d_H/τ)² on anchored neighbourhoods (H0 all spans as anchors; H0-SCALE every fifth span).
- Refusals (missing membership, incompatible frame, DAG projection): exercised by the 9 control tests; cross-frame numeric distances were **not** computed.
- Composition error along paths: measured in the precision atlas (synthetic trees only).
- Not evaluated: subtree relocation, transport, cones, multiple hierarchies, warps, learned or degree-adaptive placement, real hierarchies other than heading trees, ANN over the product metric.

## 5. Differences between the two full measurement runs
- `results/first-run/` (first pass) and `results/` (recorded run). Compared with `scripts/compare_runs.py` (`receipts/DETERMINISM-CHECK.json`), ignoring timing fields only (`seconds`, `build_seconds`, `local_ns_per_pair`, `global_ns_per_pair`).
- Identical: `R00-REFERENCE.json` (including `outputs_sha256`, checked separately and equal), `R00D-PRODUCT-MANIFOLD.json`, `R01-FRONTIER.json`, `R01-MATH-REFERENCE.json`, `R01-PRECISION.json`, `sweep.jsonl`.
- Differing: `real.jsonl`, only in the two `dag` rows. First pass: `DuplicateNode("null")` (harness bug: node ids were read from a missing key). Recorded run: `MultipleParents("3")` after reading `graph_id`. The bug is corrected in the recorded run only; the first-pass file is preserved as is.
- Timing fields were not compared; wall time and peak working set are in `receipts/RESOURCE-RECEIPTS.json`.

## 6. Mutable or local-only reproduction dependencies
- `D:/thist-tr01-gf-02-data` (60 MB, 48 files): not in git, custody in `manifests/EXTERNAL-DATA-CUSTODY.json`.
- `experiments/phoenix-hybrid-01` corpora and `.phxe1` pages: some untracked (over 10 MB); read-only inputs.
- Cargo target directory: outside the repository (scratchpad), regenerable.
- Path dependencies on `rust-native/phoenix/crates/phoenix-hyperbolic` and `phoenix-native/crates/phoenix-memory-embeddings` (clean at base); `rust/phoenix/crates/phoenix-hyperbolic` for `native-r00d` (clean).
- Scripts contain absolute `D:` and `C:` paths.
- The Library records are outside git and owned by the registrar.

## Unavailable evidence (recorded explicitly)
- Historical binary bytes and artifact IDs (`art_*`) not mapped to files.
- Historical H1 confirmatory packet and protected evaluation sets: not opened or used.
- No independent human or second-implementation review.
