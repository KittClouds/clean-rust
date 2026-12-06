# FFQ-02 · Persistence, admission and malformed input

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-02 · Date: 2026-12-06
Status: decision record and engineering evidence. Not a release decision. Owner adoption is not implied.
Receipts: `receipts/ff02-persistence-and-malformed-input-v01.json`.
Tests: `rust/incremental-fst/tests/ff02_malformed_and_persistence.rs` (9 tests, all pass).

## 1. Decisions

| ID | Decision | Evidence |
|---|---|---|
| D-03 | **Qualified persistence.** The consumer stores the base bytes from `checkpoint().base_bytes()` and the buffer through serde. Restore is `from_data` with `with_initial_buffer` (set) or `with_initial_map_buffer` (map). The consumer must verify the base bytes against a digest it holds, before `from_data`. The crate checks only the FST header (F14), so it cannot detect a damaged body. External FST import is **not** qualified. `from_persisted_file` is qualified only for bytes this crate wrote, under the same digest rule. | Damaged-base characterisation: 87 of 126 damaged images were admitted by `from_data`. Of those, 71 panicked when read, 8 gave a silently wrong key set, and 8 were unchanged. |
| D-04 | **mmap is opt-in.** Removed from the default features. `from_persisted_mmap` remains behind `mmap`, outside the qualified configuration. `from_persisted_file` is the qualified file path. | Default suites run 18 e2e tests with the mmap test gated off. `--features mmap` runs 19, including `mmap_round_trip`. |
| D-06 | **Confirmed.** Container methods reach the arena only through `MutationBuffer::apply`, which returns `Result`. The panicking `CompactArena*::insert` and `remove` are not called from any container path. Their `# Panics` documentation stays. | Code trace of `core.rs` `mutate` and `set/arena.rs` `apply`. Refused-at-limit behaviour is covered by 18 cfg(test) tests in `src/arena_failure_tests.rs`. |
| D-07 | **Configuration is validated (new).** A non-finite or negative deletion ratio, and an additions threshold of 0, are rejected with `IncrementalFstError::InvalidConfig` at every constructor that takes options. A deletion ratio above 1 is allowed: it makes the deletion trigger unreachable, and the existing tests use `10.0` for that. | `invalid_thresholds_are_rejected_by_every_constructor_that_takes_options`; `boundary_thresholds_are_accepted`. No caller in this repository used a rejected value. |
| D-08 | **Key length is the consumer's admission rule (new).** The crate sets no key length. The 256-byte bound from the operating envelope is enforced by the consumer. The crate was checked to stay correct at 1,024 and 65,536 bytes. | `keys_longer_than_the_admitted_length_round_trip_because_the_crate_sets_no_key_limit`. |

## 2. Buffer validation (verified)

The serde validator for `CompactArenaSet` and `CompactArenaMap` rejects structural faults. Five are tested in `tests/v02_contracts.rs`: a span outside the arena, unsorted keys, overlapping spans, a live count that disagrees with the spans, and a map tombstone carrying a value.

FFQ-02 adds a property check. Every truncation of a valid buffer, and six single-byte changes at each position, were tried:

| Buffer | Candidates | Rejected by validator | Accepted and consistent | Panicked or inconsistent |
|---|---|---|---|---|
| Set | 931 | 915 | 16 | 0 |
| Map | 1,547 | 1,517 | 30 | 0 |

"Consistent" means the stream is strictly increasing, `len` equals the stream length, every streamed key is contained, every value matches `get`, and an empty-prefix search equals the stream.

## 3. Damaged base images (F14, characterised)

One 300-key base image (94 bytes) was truncated at every length and had every third byte inverted. That gave 126 candidates. Each was classified once:

| Class | Count | Meaning |
|---|---|---|
| HeaderRejected | 39 | `from_data` returned an error |
| Panicked | 71 | admitted, then a read panicked |
| SilentlyWrong | 8 | admitted, read completed, key set differs from the original |
| Identical | 8 | admitted, key set unchanged |
| QueryError | 0 | |
| Runaway | 0 | |

This is one image and one mutation scheme. The counts show that the boundary exists. They do not estimate a rate. They are the reason D-03 is restricted, and the crate cannot close the gap alone: `fst` 0.4.7 contains no validator for node bodies, and the header check is all it offers.

## 4. Recovery contract

**In process.** A checkpoint captures base, buffer and revision under one read lock. It is a point-in-time snapshot. Restoring it returns the state at the moment of capture, even after later mutations and rebuilds (test `a_checkpoint_restores_the_state_at_the_moment_it_was_taken`).

**Durable storage belongs to the consumer.** The crate writes nothing. The consumer must:
1. write base and buffer to durable storage so that a partial write cannot replace a complete one (for example, write to a temporary name, flush, then rename);
2. store a digest of the base bytes beside them, and check it before `from_data`;
3. on a digest or decode failure, fall back to an earlier verified checkpoint, or rebuild from source.

Truncated bodies can pass the header check (section 3), so step 2 is not optional for qualified use.

**Not exercised here.** No test kills a process during a durable write. That is a consumer-side property and is not claimed by FFQ-02. It is stated as a scope limit for FFQ-07.

## 5. Changes made in this work package

- `IncrementalFstError::InvalidConfig(&'static str)` added. The enum is `#[non_exhaustive]`, so the change does not break existing matches.
- `core::resolve_options` returns `Result`, and calls `validate_options`. The four constructor call sites propagate the error.
- `predicate_differential_tests.rs` call sites take `.unwrap()`. Behaviour unchanged.
- `Cargo.toml` default features: `["serde"]`. `mmap` is opt-in.
- `lib.rs` doc for `mmap` updated to match.
- `tests/ff02_malformed_and_persistence.rs` added.

No container behaviour changed for any value the repository used. The rejected values are `NaN`, infinity, negative ratios, and an additions threshold of 0.

## 6. Residuals carried forward

| ID | Residual | Owner |
|---|---|---|
| R-F14 | The crate cannot validate an FST body. Qualified use depends on the consumer's digest rule (D-03). A crate-level check would need a bounds-checked FST reader, which is not in scope. | Owner decision if external import is wanted |
| R-F14b | Damaged bodies can panic in read paths. Mitigated only by D-03. | FFQ-07 scope statement |
| R-DUR | Durable write interruption is not tested. | FFQ-07 scope statement |
| R-SEARCH | Search was checked with a byte-prefix automaton only. Other automata are not covered by the oracle. | FFQ-03 or FF-G4 |
| R-SMALL | Whether `CompactArena*` methods that panic should stay public is an API question, not a correctness one. Kept per D-06. | Owner |
