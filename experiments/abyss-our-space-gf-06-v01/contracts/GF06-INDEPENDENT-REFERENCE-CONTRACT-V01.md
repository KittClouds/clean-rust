# GF-06 Independent Reference Contract V01

## Frozen file format

Population files use little-endian fixed-width records. The 36-byte header is GF06POP1, version, role, generation, object count, edge count, consumer count and dimension. Node records are 80 bytes: stable u64 ID, 32 i16 values, u8 visibility mask, reserved zero fields. Edge records are 16 bytes: source/target node indices, u16 relation type, flags and stable u32 source edge ID. Consumer records are 76 bytes: consumer ID, root index, 32 i16 query values, visibility bit, relation mask, k and score-contract tag.

The checked reference loader validates file size and SHA-256 before parsing, validates little-endian format and record counts with checked arithmetic, checks all IDs/endpoints/relations/visibility/query limits, and rejects nonzero reserved fields, duplicates, trailing bytes, cycles where DAG is declared, or any generation/snapshot mismatch. It uses read-only memory mapping and safe zero-copy typed views of fixed records. Any incompatible or incomplete file is refused.

## Independent execution

For each consumer, the reference constructs its own adjacency vectors from the complete frozen edge list. It filters by the consumer relation mask and checks endpoint visibility before traversal. BFS uses outgoing edges sorted by target index, relation type and source edge ID; the first discovered path is therefore the deterministic shortest witness. Traversal is non-empty-path, and the root is excluded even when a cycle would return to it. A separate topological check enforces the fixture's declared DAG contract.

The reference computes each full 32-coordinate dot product with scalar checked i128 accumulation for every reachable visible node, sorts by score descending and object ID ascending, and retains the exact top min(k, eligible_count). Each output record contains consumer ID, source/generation identity, object ID, exact score and the complete source-edge-ID/relation/node witness.

The direct reference performs one independent logical file acquisition and typed graph build per consumer. Its mapped source bytes, parse/index work and arithmetic are charged per consumer. Windows page-cache reuse may affect runtime; physical reads are not inferred from mapped bytes.

## Canonical answer digest

For one consumer answer, SHA-256 is updated with little-endian u64 output count. For every ordered candidate: u32 consumer ID, u64 object ID, signed i128 score as 16 little-endian two's-complement bytes, u32 witness edge count, then for each witness edge u32 source-edge ID, u16 relation ID and u64 target object ID. The output digest binds exact ordered membership, exact score and witness. Python independently recomputes these bytes from the frozen mapped file bytes and compares every role/generation/consumer digest.

## Candidate parity and cost ledger

The common exact scan and common-factor plan must match every independent output digest. Both use a single shared mmap, one shared all-relations CSR and one common acquisition ID bound to the exact file hash and generation. The factor plan additionally checks q_i=q_0+r_i coordinatewise and computes q_0·x once per union candidate, then the consumer-local residual products. Reuse receipts list actual consumers, source ranges, unique source bytes, intermediate identity, generation and retention interval. A reused value is charged once only when the same immutable value is actually consumed more than once.

Cost vectors retain construction, plan validation, acquisition, logical bytes, arithmetic terms/SIMD lanes, CPU/wall distributions, transfer-symbol model, live/retained bytes, validation, evidence serialization/delivery and mutation repair separately. Logical counts are not physical I/O; modeled memory is not observed allocation; modeled communication is not network latency. No scalar aggregate cost is computed.
