# ADMISSION-BOUNDARY-ATLAS-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`
Items: CR-02A (directory counts), CR-02B (decode budget before allocation), CR-02C (writer crash safety), CR-03A (capability truthfulness).

This atlas lists every admission check on the GNRF v2 open path, where it is enforced, and which evidence covers it. It separates checks that have a passing test from checks that are only inspected.

## The open path, in order

Source: `workspace/crates/genesis-core/src/native.rs`, function that admits v2 bytes (`open_compiled_v2_bytes` path).

| Step | Check | Location | Error on failure | Covered by |
|---|---|---|---|---|
| A1 | Supplied byte length ≤ caller `max_artifact_bytes` | `native.rs:521` | `GNRF v2 exceeds caller artifact admission limit` | inspected; see gap G1 |
| A2 | Whole-file SHA-256 equals pinned artifact root | `native.rs:526-528` | `IntegrityMismatch("GNRF v2 artifact root")` | `gnrf_v2_rejects_rehashed_structural_and_identity_defects` (passed) |
| A3 | Structural validation: header, directory, section bounds vs `max_artifact_bytes` and `max_section_bytes` | `native.rs:529-533`, `compiled_format/v2.rs:254-260, 365-370, 409` | from `v2::validate` | `framing_rejects_truncation_identity_changes_and_rehashed_invalid_offsets` (passed) |
| A4 | Section record counts ≤ caller `max_records` | `native.rs:534-540` | `section record count exceeds caller limit` | inspected; see gap G2 |
| A5 | Metadata decoded under `DecodeBudget` (`max_decoded_state_bytes`, `max_records`, `max_string_bytes`) | `native.rs:541-547`; `compiled_format/v2.rs:32-77, 137-215` | budget error | `gnrf_v2_decoded_state_is_charged_before_allocation_at_an_exact_threshold` (passed) |
| A6 | **Directory record count equals source-identity count, before state decode** (CR-02A) | `native.rs:548-554` | `section record counts disagree with source identities` | `gnrf_v2_directory_record_counts_must_equal_source_count_before_state_decode` (passed) |
| A7 | Generation id equals expected | `native.rs:555-557` | `CompiledIdentityMismatch("generation id")` | `gnrf_v2_rejects_rehashed_structural_and_identity_defects` (passed) |
| A8 | Configuration id known and fingerprint matches | `native.rs:558-570` | `CompiledIdentityMismatch("configuration id" / "configuration fingerprint")` | same as A7 |
| A9 | Metadata semantic validation | `native.rs:563` (`validate_metadata`) | from `validate_metadata` | same as A7 |
| A10 | State decode charged to budget before allocation (materialization estimate) | `kernel/direct_runtime/binary_v2.rs:105-130`, `refinery_snapshot.rs:151` | budget error before `decode_state` | the exact-threshold test (A5) and the 2^30 refusal case (see below) |

Test results: the CR-02/CR-03A run (`receipts/resource/logs/20261205T230240964Z-cr02-cr03a-lib-1.stdout.log`) recorded **62 passed, 0 failed** on default features, before the final CR-03B change. On final code the default run records **64 passed, 0 failed** (`receipts/resource/logs/20261205T235557282Z-cr05-default-lib-final-1.stdout.log`); all admission tests named in this atlas appear as `ok` in that log. The two added tests are listed in `ASSAYER-NATIVE-REQUALIFICATION-V01.md`.

## CR-02A: directory counts before state decode

The check at A6 runs before any state section is decoded. The tests added or confirmed under CR-02A cover: directory count under the source count, over it, zero, excessive, and a rehashed artifact whose hash is valid but whose counts are wrong. All were part of the 62 passing tests above.

## CR-02B: decode budget before allocation

- The budget is charged for each decoded record and byte (`DecodeBudget::charge`, `charge_bytes`, `compiled_format/v2.rs:47-54`).
- `DecodeBudget` enforces `max_records` (`v2.rs:70-71`) and `max_string_bytes` (`v2.rs:77`).
- The runtime materialization estimate `docs*64 + dicts*64 + …` is charged before `decode_state`. The estimate is computed from `DenseState` lengths (`binary_v2.rs:105-130`).
- The exact-threshold test bisects the decoded-state limit to show the boundary is enforced at the precise byte count, not approximately.
- The same test (`refinery_tests.rs:532-548`) declares 2^30 `external_ids` (8 GiB of u64 payload) with the record limit lifted, and asserts the refusal is the decoded-byte budget error. The test checks the error kind. It does not measure that no allocation occurred; the charge-before-decode order is by design, not separately measured.

## CR-02C: writer crash safety

`write_new` writes to a staging path created with `create_new`, runs the stage checkpoints (Header, Directory, Padding, Metadata, Padding, State, Sync), closes the file, and finalizes with `fs::hard_link(staging, path)`. `hard_link` fails if the destination exists, so an existing artifact is never replaced. The staging file is removed afterward.

| Test | Result |
|---|---|
| `write_new_faults_at_every_stage_leave_no_artifact_or_staging_debris` | passed (default run) |
| `write_new_never_replaces_a_preexisting_destination` | passed (default run) |

Fault injection is `#[cfg(test)]` only. Production builds have no injection path.

## CR-03A: capability truthfulness

`Capabilities` reports the activated compiled format, not a constant:

| Construction | `activated_compiled_format_version` |
|---|---|
| source build (`NativeIndex::build`) | `None` |
| v1 open (`restore_sections`) | `Some(1)` |
| v2 open (`open_compiled_v2_bytes`) | `Some(2)` |

`supported_compiled_format_versions` is `[1, 2]`. Test: `capabilities_report_the_activated_compiled_format_not_a_constant` (passed).

## Gaps and open boundaries

- **G1 (A1 not directly tested).** The length check at `native.rs:521` is inspected, not separately tested for the boundary value.
- **G2 (A4 not directly tested).** The section record-count check at `native.rs:534-540` is inspected. The directory-count test (A6) covers equality, but the `max_records` ceiling has no dedicated boundary test in this atlas.
- **G3 (golden limit).** The golden binary sets `max_decoded_state_bytes: 512 MiB` (`bin/genesis-refinery-golden.rs:177`). SCALE100K was **not** loaded through the native admission path in this closure. The verifier measured about 2.19 GB of private memory during its v2 decode, but that measures verifier memory, not the runtime materialization estimate. Whether SCALE100K is admitted under 512 MiB has not been computed. This is an open question, not a finding that it fails.
- **G4 (5 GiB envelope).** The 5 GiB resource envelope referenced in the closure brief is not present in code. No admission check enforces it.
- **G5 (SCALE100K controls).** Negative controls were not run at SCALE100K scale (`receipts/verifier-v02/scale100k-full.json`: `negative_controls.status: not_run`).

## Not claimed

- No claim that admission is complete against all malformed inputs. The atlas lists the checks that exist, not an exhaustive fuzz result.
- No claim that the 512 MiB golden limit is correct for production.
- No claim about runtime memory at SCALE100K.

## Sources

- `workspace/crates/genesis-core/src/native.rs:515-575`
- `workspace/crates/genesis-core/src/compiled_format/v2.rs`
- `workspace/crates/genesis-core/src/kernel/direct_runtime/binary_v2.rs:105-130`
- `workspace/crates/genesis-core/src/kernel/direct_runtime/refinery_snapshot.rs:136-151`
- `workspace/crates/genesis-core/src/bin/genesis-refinery-golden.rs:177`
- `workspace/crates/genesis-core/src/refinery_tests.rs` (admission tests)
- `receipts/resource/logs/20261205T230240964Z-cr02-cr03a-lib-1.stdout.log`
- `receipts/verifier-v02/scale100k-full.json`
