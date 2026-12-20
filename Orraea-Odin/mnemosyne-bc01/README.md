# MNEMOSYNE BC-01 · Camp I wire gate

**State:** engineering foundation, proposed / `HOLD`. This package currently implements and tests the cold-H wire integrity boundary; it is not yet the full continuation-memory organ.

## Scope in this increment

- Imports `Orraea-Odin/cbwa-v2/src` directly as `cbwa`; the a007 `Sealed_Gen_Envelope`, digest verifier, generation-chain verifier, and `Irreversibility_Radius` remain owned by cbwa.
- `build.ps1` verifies the a007 source-manifest SHA-256 and every manifested source file before compilation, records a deterministic G0 lock receipt, and repeats verification after compilation.
- Preserves the a009 144-byte header wire layout. Its canonical SHA-256 is calculated over all 144 bytes with the digest field zeroed, binding header identity, record size/flags, payload cap, record and chunk counts, index offset, declared total length, chunk root, and envelope digest.
- Requires actual byte length to equal `file_total_bytes`; checks overflow-safe chunk/index arithmetic and requires the digest table to end exactly at EOF.
- Validates the EOF index, digest-table root, each chunk header and payload digest, the decoded native a007 envelope, its chunk-root binding, and the native generation handoff.

The validator accepts an in-memory file image and performs a full integrity scan. A positional disk reader and selective reconstitution path are still future work. The checksums provide integrity detection, not keyed authenticity.

## Build and tests

Run from this directory:

```powershell
./build.ps1
```

The build uses Odin `dev-2026-12`, `-o:speed -microarch:native -vet`, with bounds checks left enabled. Test output is written to `G:\mnemosyne-bc01-target` through the matching `C:\mnemosyne-bc01-target` junction.

The tests cover valid native-envelope decoding, native handoff and radius calls, one-byte truncation and trailing data, header-field tampering, index EOF placement, oversized count arithmetic, index-root/payload corruption, and wrong-parent refusal.
