# CASTING-BINARY-IMPLEMENTATION-V01

Stage C-02 (The Casting) · Attempt `genesis-foundry-i-casting-20261205-v01`

Implementation record for the GNRF v2 binary encoder and owned decoder: what changed, why each change was made, what was not changed, and how the change was verified. Contract details are in `CASTING-ENCODER-DECODER-CONTRACT-V01.md`; the byte layout is in `GNRF-V2-FORMAT-SPECIFICATION-V01.md`.

## 1. Source change inventory

Source: `receipts/SOURCE-DELTA-INVENTORY-V01.json`, comparing the isolated successor workspace (50 files) with the protected parent candidate snapshot (48 files).

| Result | Files |
|---|---:|
| Unchanged | 39 |
| Modified | 9 |
| Added | 2 |
| Removed | 0 |

Justification of each change:

| File | Change | Why it is needed | Verification touching it |
|---|---|---|---|
| `crates/genesis-core/src/compiled_format/v2.rs` (added, 16,259 B) | GNRF0002 superheader, directory, section framing, `write_new` (create-new, sync, cleanup on error), `validate`, `DecodeLimits`, `DecodeBudget`, Encoder and Decoder | The container for the v2 persistence contract (C-01, C-02, C-03) | Round-trip and rehash native tests; independent verifier; malformed controls |
| `crates/genesis-core/src/kernel/direct_runtime/binary_v2.rs` (added, 11,135 B) | Binary state encode and decode in fixed field order; `charge_runtime_materialization_estimate` | The binary state codec and the admission estimate (C-02, C-03) | Golden suites; paired comparisons; economics |
| `crates/genesis-core/src/compiled_format.rs` (+2) | Module declaration `pub(crate) mod v2;` | Makes the new module reachable | Build |
| `crates/genesis-core/src/lib.rs` (+3/−2) | Exports `CompiledAdmissionLimits` and `CompiledArtifactIdentity` | Public admission and identity types | Build; tests |
| `crates/genesis-core/src/native.rs` (+354) | `write_compiled_v2`, `open_compiled_v2`, `open_compiled_v2_bytes`, `source_index_build_count`, `supported_compiled_format_versions` | The explicit v2 entry points (directive §9) | Golden suites; native regression; economics |
| `crates/genesis-core/src/index.rs` (+55) | `refinery_state_binary_v2_bytes`, `from_refinery_binary_v2_state` with source-binding checks | Index construction from the v2 state, with checks before the index is exposed | Golden suites; rehash tests |
| `crates/genesis-core/src/kernel/pipeline/refinery_snapshot.rs` (+47) | `to_refinery_binary_state_v2` and `from_refinery_binary_state_v2`; refuses GEN-V3 and entropy states | Conversion between the Refinery state and the v2 state, with explicit refusal | Golden suites; refusal |
| `crates/genesis-core/src/kernel/direct_runtime/refinery_snapshot.rs` (+50/−1) | `encode_binary_v2`, `decode_binary_v2`, `state_from_index` (`DenseState`) | The direct-runtime bridge; `state_from_index` is the source of the transient second copy measured in `CASTING-STAGING-ANATOMY-V01.md` | Economics; staging measurements |
| `crates/genesis-core/src/refinery_tests.rs` (+229/−2) | Two v2 tests: `gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits` and `gnrf_v2_rejects_rehashed_structural_and_identity_defects` | Native exactness and rejection tests | Native regression; one parallel failure (residual R-02) |
| `crates/genesis-core/src/bin/genesis-refinery-golden.rs` (+85/−20) | `verify <dir> --compiled-format v2`; retained artifacts written create-new; JSON output with `checked`, `mismatches`, `retained_artifact_dir` | Golden verification through the v2 path | Golden suites; release reproduction |
| `crates/genesis-core/examples/polish_measure.rs` (+182/−29) | Measurement entry points `measure-json-v2`, `measure-scale-v2` and `snapshot_write_allocator` | Measurement only; no runtime logic | Economics and staging measurements |

## 2. Frozen kernel modules

The directive requires the thirteen inherited frozen kernel modules to be preserved where feasible. **No frozen module was modified.** The overlap between the 13 frozen paths and the 9 modified plus 2 added files is empty.

Three frozen modules differ from the original G0 freeze but match the parent candidate: `kernel/direct_runtime.rs`, `kernel/pipeline.rs` and `kernel/pos_store.rs`. That difference is inherited from the predecessor and was not introduced here. Ten of the thirteen match the original freeze; thirteen of thirteen match the parent candidate.

The changed files are non-frozen persistence and test surfaces. Their impact on the query path is verified by the golden suites and the native regression suites, not by argument alone.

## 3. What was not changed

- Acquisition mathematics, scoring, tie ordering and candidate admission.
- The W1-H and IDX-P1 representation and the positional navigation code.
- GNRF v1 read and write behaviour. The v1 path is unchanged, and v1 remains canonical.
- Slipstream and A1-P execution logic.
- Source-resolution and permission code.

## 4. Canonical repeatability (directive §9.3)

Identical logical input gives identical bytes in the tested environment:

- The five golden artifacts were written twice from two separate target directories and two separate source copies (the attempt workspace and the release copy). All five SHA-256 values are identical (`CASTING-NATIVE-EXACTNESS-RECEIPT-V01.md` §2).
- The metadata section contains no timestamps, hostnames or process identifiers. Its contents are the schema tag, generation identifier, configuration identifier, configuration fingerprint, multi-field flag, source count and source records.
- The two S01 v2 artifacts differ in size (263,996 and 264,004 bytes) only because the population label carries a `-staging` suffix. That difference is in the label, not in the writer's output for the same input.

## 5. Write procedure properties

- Creates with `create_new`, so an existing path is never overwritten.
- Removes its own partial file on error.
- Synchronizes the file (`sync_all`) before reporting success.
- Does not synchronize the containing directory. It does not claim power-loss durability.
- Does not publish atomically. It writes to the final path directly. A crash during the write can leave a partial file at that path. The opener rejects such a file (truncation controls), but the directive's rule that incomplete artifacts must not become eligible for publication (§9.1) is not implemented by the writer. This is residual R-05.

## 6. Structural deviations from the provisional plan

- **Two sections, not twelve.** The directive's provisional layout (§8.2) lists twelve sections. The implementation uses two: a metadata section and a state section. The state section is a flat, fixed-order stream of the vectors, each with an explicit count. That is sufficient for the exact state, and it reduces the directory overhead. Each vector is still a distinct, bounded, checked field within the state stream. This deviation is justified by the measured state inventory and is recorded as residual R-25.
- **Two directive deliverables are sections of the specification.** `GNRF-V2-SECTION-DIRECTORY-CONTRACT-V01` and `GNRF-V2-LOGICAL-CORRESPONDENCE-V01` are sections 3 and 8 of `GNRF-V2-FORMAT-SPECIFICATION-V01.md`, not separate files. Their content was not duplicated. This is residual R-26.

## 7. Known defect in the new code

`NativeIndex::capabilities()` reports `compiled_format_version: 1` for indexes opened from v2 artifacts. It was found after the measurements. It was not repaired, so the release is exactly the measured source. It is residual R-01, and the fix belongs in a successor.

## 8. Bounded-staging disposition

C2 is not established. The writer materializes a complete second state copy (`DenseState`) and grows its encoder buffer by doubling. Measured peak transient reduction at SCALE100K is 8.0%. See `CASTING-STAGING-ANATOMY-V01.md`.
