# CASTING-ENCODER-DECODER-CONTRACT-V01

Stage C-02 (The Casting) · Attempt `genesis-foundry-i-casting-20261205-v01`

This contract describes the native GNRF v2 writer and owned decoder as implemented in the isolated successor workspace at the measured source state. The byte layout is in `GNRF-V2-FORMAT-SPECIFICATION-V01.md`; this document covers the entry points, the write and open procedures, the refusal behaviour and the limits of each.

## 1. Entry points

All v2 operations are explicit. The v1 operations are unchanged.

| Operation | Location | Behaviour |
|---|---|---|
| `NativeIndex::write_compiled_v2(&self, path, max_artifact_bytes) -> Result<CompiledArtifactIdentity>` | `workspace/crates/genesis-core/src/native.rs` | Writes a GNRF v2 artifact to a new file and returns its identity. |
| `NativeIndex::open_compiled_v2(path, expected_generation_id, expected_configuration_id, expected_generation_sha256, expected_artifact_sha256, limits)` | `native.rs` | Reads the file into owned bytes, then opens through the bytes path. |
| `NativeIndex::open_compiled_v2_bytes(bytes, …same expectations…, limits)` | `native.rs` | Admits caller-owned bytes. The primary activation path. |
| `NativeIndex::source_index_build_count()` | `native.rs` | Process-wide count of source-to-index builds (instrumentation for the zero-builder requirement). |
| `CompiledArtifactIdentity { format_version, generation_sha256, artifact_sha256, artifact_bytes }` | `native.rs` | Returned by a successful write. |
| `CompiledAdmissionLimits { max_artifact_bytes, max_section_bytes, max_decoded_state_bytes, max_records, max_string_bytes }` | `native.rs` | Caller-supplied admission limits (see the admission contract). |
| `NativeIndex::supported_compiled_format_versions()` | `native.rs` | Returns `[1, 2]`. |

The v1 entry points (`write_compiled`, `open_compiled`) and the v1 framing (`compiled_format.rs`, `GNRF0001`) are unchanged in behaviour. The only edit to `compiled_format.rs` is the module declaration for `v2`.

## 2. Write procedure (`write_compiled_v2`)

1. Compute the configuration fingerprint from the configuration identifier.
2. Recompute the logical generation digest (`logical_manifest_sha256`) from the generation identifier, the configuration identifier and the source bindings.
3. Encode the metadata section (`encode_metadata_v2`): tag, generation identifier, configuration identifier, configuration fingerprint, multi-field flag, source count and source records, in that order.
4. Encode the state section (`refinery_state_binary_v2_bytes` → `binary_v2::encode`). The encoder receives a `DenseState` built from the index by `state_from_index`, so every persisted vector is copied into that structure before encoding. This is the transient materialization measured in `CASTING-STAGING-ANATOMY-V01.md`.
5. Call `compiled_format::v2::write_new(path, metadata, metadata_records, state, state_records, max_artifact_bytes)`:
   - the file is created with `create_new`, so an existing path is never overwritten;
   - the superheader, the two directory entries and the padding are written in canonical order (metadata at offset 184; state at the next multiple of 8; padding bytes zero);
   - the file is synchronized with `sync_all` before success is reported;
   - on any error after creation, the partial file is removed.
6. Re-read the complete written file and compute its SHA-256 (`sha256_file`). The artifact digest is therefore computed over the final bytes, not over the buffers.
7. Return `CompiledArtifactIdentity`.

Measured consequences: the writer allocates the whole state as one owned encoding buffer before the first byte reaches the file, and it performs one additional full read of the artifact to compute the digest.

Not implemented: incremental section encoding, bounded writer buffers, incremental hashing during the write, power-loss durability guarantees, directory synchronization, and fault-injected cleanup tests.

## 3. Open procedure (`open_compiled_v2_bytes`, reached by `open_compiled_v2` after reading the file)

`open_compiled_v2` reads the file into a buffer reserved with `try_reserve_exact`, confirms that no bytes follow the declared artifact length, and then calls the bytes path. The bytes path performs the following steps in order:

1. Check the supplied byte count against `max_artifact_bytes`.
2. Compute the whole-artifact SHA-256 and compare it with `expected_artifact_sha256`, before any structural parsing.
3. Validate the superheader, the section directory, section digests, section overlap and alignment, canonical zero padding, and the end of the file (`compiled_format::v2::validate` with `max_artifact_bytes` and `max_section_bytes`).
4. Build a decode budget from `CompiledAdmissionLimits` (`DecodeLimits { max_decoded_bytes ← max_decoded_state_bytes, max_records, max_string_bytes }`).
5. Decode the metadata section with the budget. Check the generation identifier and the configuration identifier against the expected values, and check the configuration fingerprint.
6. Recompute the logical generation digest from the decoded metadata and compare it with `expected_generation_sha256`.
7. Build the source bindings and require them to be strictly ordered by document identifier.
8. Decode the state section with the budget. `DenseIndex::from_refinery_binary_v2_state` charges the runtime materialization estimate (see the admission contract) before it materializes the vectors, and checks that the decoded engine's document identifiers, text lengths and document count match the source bindings.
9. Only after all steps succeed is an `Index` constructed and wrapped in `NativeIndex`. A failed open returns an error and no index value.

The source-to-index builder is not called on this path. `builder_calls_during_open` is recorded as 0 in all twelve measurement records (`CASTING-ECONOMICS-EXTRACT-V01.json`).

## 4. Refusal behaviour

The writer refuses:

- a configuration outside the Refinery snapshot vocabulary;
- a query engine whose parameters differ from the registered frozen configuration (variant fingerprint mismatch);
- GEN-V3 query states and entropy-bearing states (`"GEN-V3 and entropy query states are not supported by this format revision"`);
- an existing output path (`create_new`);
- an artifact larger than `max_artifact_bytes`.

The opener refuses, with an error and no partially restored index: a byte count above the admission limit, a whole-artifact digest mismatch, any structural framing defect, a section digest mismatch, a generation or configuration identity mismatch, a logical digest mismatch, a source binding that is not strictly ordered, document and length mismatches between the sources and the decoded state, and any decode budget overrun.

## 5. Known contract limitations

- **Reported format version.** `NativeIndex::capabilities()` returns `compiled_format_version: 1` for every index, including an index opened from a v2 artifact (`native.rs`, the `capabilities` function). The field is therefore not a reliable statement of the artifact format for v2. `supported_compiled_format_versions()` returns `[1, 2]` correctly. This defect was found after the measurements were made. It was recorded and not repaired inside the measured source, so that the release is exactly the measured code. It is listed as residual R-01 in `CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`.
- **Canonical state dependency.** The `DenseState` copy is a complete second representation of the state during writing. This is the principal transient cost (`CASTING-STAGING-ANATOMY-V01.md`).
- **Digest pass.** The writer's artifact digest requires a re-read of the file.
- **Durability.** The writer synchronizes the file. It does not synchronize the containing directory, and it does not claim power-loss durability (directive §9.1).
- **Decoded-memory accounting** is a model of the runtime materialization, not a measurement of allocator usage (see the admission contract).
