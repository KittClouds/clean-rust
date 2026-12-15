# CASTING-ADMISSION-AND-INTEGRITY-CONTRACT-V01

Stage C-03 (The Seal) · Attempt `genesis-foundry-i-casting-20261205-v01`

This contract states what the GNRF v2 activation path admits, the limits that bound each admitted quantity, the identity inputs that must come from outside the artifact, and the precise scope of each budget. Where a budget is a model rather than an enforced bound, this contract says so.

## 1. Identity inputs that come from outside the artifact

Activation requires the caller to supply, from a source independent of the artifact:

| Input | Checked against |
|---|---|
| `expected_generation_id` | Decoded generation identifier |
| `expected_configuration_id` | Decoded configuration identifier and the configuration resolver |
| `expected_generation_sha256` | Recomputed logical generation digest |
| `expected_artifact_sha256` | SHA-256 of the complete supplied bytes, before parsing |

Embedded section digests are checked too, but they are not the admission identity. The directive requires an independently expected whole-artifact digest (§10.1). The native path requires it. The independent verifier compares the whole-artifact root with a pinned value in the same way (`--expected-v1-sha256` for the v1 side; the v2 side is compared by the pinned digest in its receipt).

Digest equality establishes byte identity. It does not establish publisher authorization or semantic truth.

## 2. Admission limit inventory

### 2.1 Caller-supplied limits (`CompiledAdmissionLimits`)

| Limit | Scope | Enforcement point |
|---|---|---|
| `max_artifact_bytes` | Total supplied bytes | Before the whole-artifact digest and before parsing; also applied on write |
| `max_section_bytes` | Each section's encoded length | During framing validation (`validate`) |
| `max_decoded_state_bytes` | Decode budget and runtime materialization estimate | `DecodeBudget::charge_bytes`; `charge_runtime_materialization_estimate` |
| `max_records` | Record count charged through the decode budget (`charge`, `count`) | `DecodeBudget::count` and `DecodeBudget::charge` |
| `max_string_bytes` | Length of each decoded string | `DecodeBudget::string_len` |

### 2.2 Format constants (fixed by the v2 format)

| Constant | Value | Meaning |
|---|---:|---|
| `HEADER_BYTES` | 40 | Superheader length |
| `DIRECTORY_ENTRY_BYTES` | 72 | Length of each directory entry |
| `SECTION_COUNT` | 2 | Number of sections (metadata, state) |
| `REQUIRED_CAPABILITIES` | 1 | Required capability word; any other value is refused |
| Metadata section offset | 184 | First byte after superheader and directory |
| Section alignment | 8 | State section offset is the next multiple of 8 |

The independent verifier also bounds the record count of any section at 64 × 1024 × 1024 (`MAX_RECORDS`). This is a verifier bound, not a native one.

### 2.3 Runtime materialization estimate

`charge_runtime_materialization_estimate` (in `binary_v2.rs`) computes, with checked arithmetic at every step:

| Quantity | Weight |
|---|---:|
| Document (`docs`) | 64 bytes each |
| Dictionary entry (`dicts`) | 64 bytes each |
| Posting row (`posting_rows`) | 64 bytes each |
| Helper row (`helper_rows`) | 32 bytes each |
| Temporal row | 32 bytes each |
| Positional offset | 4 bytes each |
| Positional directory entry | 12 bytes each |
| Positional encoded byte | 1 byte each |

The estimate is charged against `max_decoded_state_bytes` before the vectors are materialized. It is a model. It is not an allocator measurement, and it is not an upper bound on process memory.

### 2.4 The estimate against the measured SCALE100K runtime

The estimate for the historical SCALE100K population follows from its measured counts (100,000 documents, 55,956 dictionary terms, 5,494,950 posting rows, 0 helper rows, 100,000 temporal rows, 200,005 offsets, 5,494,950 directory entries, 21,020,851 encoded bytes):

| Quantity | Bytes |
|---|---:|
| Estimate (stated formula, computed from the counts) | 452,618,255 (452.6 MB) |
| Measured runtime logical bytes after open (`index_allocation_anatomy_after`) | 145,111,981 (145.1 MB) |
| Measured runtime capacity after open | 165,394,677 (165.4 MB) |
| Measured process private bytes after open (v2) | 325,103,616 (325.1 MB) |

The estimate is 3.12 times the measured runtime logical bytes and 1.39 times the measured process private bytes after open. It is therefore conservative. A caller must set `max_decoded_state_bytes` to at least 452.6 MB to admit SCALE100K. The admission budget is not a tight bound on the memory the process will use.

## 3. Structural validation (`validate`, `decode_state`, `decode_metadata`)

The following are checked and refused on failure:

- magic, version, header length, total length, section count, directory entry length and required capability word;
- each directory entry's section identifier (which must be 1 for metadata and 2 for state), flags, width, reserved word and record count;
- section offset alignment, lower bound (≥ 184), and upper bound (the end of the file);
- section SHA-256 against the directory digest;
- non-overlap, the state offset at the next multiple of 8, zero padding, and the end of the file equal to the state section's end;
- the record count of each section is read from its directory entry, and each count the decoder reads is charged against the record budget (`DecodeBudget::count`) before any dependent allocation;
- UTF-8 validity of every string, and string lengths within `max_string_bytes`;
- in deep validation, the cross-record checks: document ordinals in postings, term identifiers contiguous, and positional references within range.

The verifier's `decode_v2` also rejects any header tuple that does not equal the exact expected values (version 2, header 40, total length, two sections, entry length 72, capability word 1). The native validator applies the equivalent checks.

## 4. Quarantine

Decoded state is not exposed before admission completes. `open_compiled_v2_bytes` returns either a complete `NativeIndex` or an error, and the partially decoded `DenseState` is dropped on error. There is no path that returns a partially restored index to the caller.

The conditional bounded-staging path (directive §10.4) is not implemented. There is no decoded state that exists before whole-artifact verification, because the owned path verifies the whole artifact before parsing.

## 5. The path-based prehash

`open_compiled_v2` reads the file once into owned memory and checks the digest of those bytes. It does not hash a path and then reopen the path. The directive rejects path-based prehashing followed by an independent reopen as insufficient (§10.4). The bytes that are hashed are the bytes that are parsed.

## 6. Scope of the enforced limits

| Limit | Enforced strictly | Notes |
|---|---|---|
| Artifact bytes | Yes | Checked before any parsing |
| Section bytes | Yes | Checked in framing validation |
| Record count | Yes, through the budget | Checked before dependent allocation |
| String length | Yes | Checked at decode |
| Decoded state bytes | Model | Charged against the runtime materialization estimate, not measured allocator bytes |
| Writer transient memory | Not bounded | The writer materializes the full state (`CASTING-STAGING-ANATOMY-V01.md`) |
| Process memory | Not bounded | Measured as private bytes and working set, not limited |

## 7. Negative controls for this contract

The admission and integrity controls are documented in `CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md`. The native controls are the rehashed structural and identity defect test, and the limit test in `refinery_tests.rs`. The independent controls are in `receipts/independent/*-malformed-controls-v02.json` and in the v01 control set of the verifier.

## 8. Gate status for this contract

C-G5 is partial. Admission limits are implemented and enforced for the classes above, and the classes are exercised. The complete directive matrix is not executed: writer-side fault injection and a dedicated decoded-allocation refusal test at scale are not present. The residual list is in `CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`.
