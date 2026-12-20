# MNEMOSYNE BC-01 a001 — Cold-H wire and a007 import gate

**Disposition:** implementation gate passed; scientific qualification remains `HOLD`.  
**Date:** 2026-12-18.  
**Scope:** canonical cold-H header/index validation and direct read-only cbwa-v2 a007 integration. This is not the complete continuation-memory organ.

## Result

Odin `dev-2026-12` compiled and ran the package tests with `-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01`, bounds checks enabled, and the fixed test seed `20261218`. **7/7 tests passed.** The memory-tracking test runner reported no leak or bad-free failures. The kept test executable is at `G:\mnemosyne-bc01-target\mnemosyne_bc01_a001_test.exe` (515,584 bytes; SHA-256 `ecc40858deaa93a8506d8a2f36d55f3b34e0e2646742de05cca7202ba9a3b31b`). `C:\mnemosyne-bc01-target` is a junction to that G: directory.

G0 pinned `Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-SOURCE-MANIFEST.json` at SHA-256 `25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d`. All 28 manifested source files and the declared execution log matched their byte lengths and SHA-256 values before compilation and again afterward. The MNEMOSYNE package imports `../../cbwa-v2/src` directly and uses the native `cbwa.Sealed_Gen_Envelope`, `compute_envelope_digest`, `verify_gen_chain_handoff`, and `Irreversibility_Radius`/radius functions; it contains no duplicate declarations of those ABI types. The deterministic G0 lock receipt is `custody/G0-CBWA-A007-LOCK.json` (SHA-256 `837f650c445a02a9031aa060cee6635e9ca8bdabdac24f7f2f1d378be647732a`) with a matching `.sha256` sidecar.

The validator preserves the a009 144-byte header and 64-byte chunk/index formats. It zeroes only the header-digest field for canonical SHA-256 calculation; validates exact declared versus actual file length; uses checked arithmetic; rejects impossible extents before iterating attacker-sized chunk counts; requires the index digest table to end exactly at EOF; verifies the table root and every chunk digest; then decodes the envelope into the imported a007 type and calls cbwa's digest and handoff verifiers. `resolve_action_radius` likewise operates directly on cbwa's radius type and native order/tick functions.

The seven tests cover a valid native envelope and parent handoff, native radius advancement and cap enforcement, one-byte truncation, trailing data, header-field mutation, exact index EOF placement, huge offsets/counts, table/payload corruption, envelope tampering, and wrong-parent refusal.

## Source audit note

The checked-in a009 Python prototype already includes file size, index offset, payload cap, record count, chunk count, envelope digest, and chunk root in its zeroed-field header SHA-256. Its reader also compares declared file size with the actual file length. The remaining end-integrity gap found in that implementation is that it does not require `index_offset + Index_Header + digest_table_bytes == file_size`; an otherwise consistent file can therefore carry trailing bytes after the index table. This Odin gate preserves a009 wire compatibility and closes that exact EOF condition, while adding strict chunk and imported-envelope verification. No a009 artifact was edited.

## Limits and next work

This gate validates a complete in-memory file image and scans every chunk. It does not yet provide a positional cold-file reader, selective chunk reconstitution, append/retraction replay, crash recovery, or physical cold-I/O measurements. SHA-256 here detects corruption; it is not keyed authenticity. The envelope fixture uses a synthetic parent chain and does not establish a live project generation. Proceed with the disk-backed selective reader only as a new append-only implementation step; retain `HOLD` pending its own parity and recovery gates.

## Artifact pointers

- `src/cold_h_wire.odin`
- `src/cold_h_wire_test.odin`
- `build.ps1`
- `custody/G0-CBWA-A007-LOCK.json` and `.sha256`
- `attempts/a001/BUILD-TEST-LOG-001.txt` through the latest numbered run log; failed compiler attempts are retained.
- `A001-ARTIFACT-MANIFEST.json` and `.sha256` (created at closeout).
