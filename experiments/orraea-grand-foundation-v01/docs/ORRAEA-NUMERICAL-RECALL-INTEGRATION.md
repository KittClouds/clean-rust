# ORRÆA · Numerical Recall Integration (`The Plug` + 4-Bit TQ4 + Exact Shortlist)

**Implementation:** [plug.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/plug.rs), [index.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/index.rs), [organs.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/organs.rs)

## 1. Space Passport & Wire Protocol Verification

`PlugConnection::connect` communicates over Windows named pipes using `phoenix-embed-wire` against `phoenix-embedd.exe` (`phoenix-embed/jina-embeddings-v5-text-nano-retrieval`, 768 dimensions, `inner_product_f32`, `unit_l2`, `symmetric`). On handshake, `PlugConnection` independently recomputes `BLAKE3(SPACE_DOMAIN || passport_json)` using domain tag `b"memory-ascent-vector/numerical-space/v1"` and rejects any mismatched `space_id` or `dimension`.

## 2. Quantized Storage & Shortlist Refinement (`First Breath` Inheritance)

- **Index Construction (`index::build_domain_representations_with_cache`)**: Current source/record text is embedded in bounded batches (`<= 32` items, `<= 480,000` payload bytes per IPC call) into normalized `f32` vectors, then quantized into 4-bit packed nibble codes (`tq4_codes`, two coordinates per byte mapped linearly across `[-scale, +scale]`) alongside scalar `tq4_scale` and optional `exact_f32` little-endian slab in `numerical_vector_entry`.
- **Two-Stage Retrieval (`organs::gather_all_organs`)**:
  1. `q_vec = p.embed_query(&prepared.original_query)` embeds the query live on `The Plug`.
  2. Every eligible `StoredNumericalEntry` (pre-filtered by domain ACL, `space_id`, branch, perspective/disclosure, currentness, and temporal bounds) is scored via fast quantized inner product (`score_tq4_dot`).
  3. The top `shortlist_depth` candidates are refined with `exact_dot_f32_le` against `exact_f32` when stored (`exact_backed=true`), explicitly annotated in `OrganContribution::note` as `"shortlist only, not global exact"`.

## 3. Graceful Degradation Guarantee

`phoenix-embedd.exe` runs out-of-process (preserving Win32 256 MiB deterministic Job ceilings for Memory Ascent host/organ boundaries). When `plug` is `None`, disconnected, or no active `NumericalTq4` generation matches `p.space_id_hex`, `NumericalPlug` records `OrganExecutionStatus::Unavailable` and `RecallPacket::completeness = RecallCompleteness::PartialOrganUnavailable` while returning complete deterministic lexical, temporal, and graph results.
