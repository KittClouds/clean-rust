# MONOLITH IV-G3 · A1-P Exact Impact Representation Contract V01

**Status:** Developmental in-memory representation; not a persistent interchange format.  
**Scope:** Exact numerical impact bit-pattern storage for the isolated P2-derived engine candidate.

## Logical contract

For each channel, term, and posting ordinal, decoding returns the original `u32` IEEE-754 bit pattern in the same posting order. The codec operates only on unsigned bit patterns. It performs no floating-point comparison, rounding, arithmetic, canonicalization, or admission-policy change. The caller reconstructs `f32` with `f32::from_bits` immediately before the existing scoring operation.

The logical association between a term's posting ordinal and its impact remains unchanged. Posting identity, order, and multiplicity are owned by the existing posting list; this codec stores one exact impact code for each logical posting, except a constant-valued list needs no per-posting code.

## Physical layout

Each channel stores four dense arrays plus exact bit lengths:

1. A sorted, deduplicated channel-global `Box<[u32]>` of exact patterns.
2. A `Box<[TermMeta]>`; `TermMeta` is `#[repr(C)]` and exactly 16 bytes: posting-code bit offset, palette bit offset, posting count, palette length, local code width, and flags.
3. A concatenated bit-packed array of per-term palettes. Each palette contains sorted identifiers into the channel-global dictionary, encoded at the channel's global-ID width.
4. A concatenated bit-packed posting-code array. Each posting code indexes its term-local palette. A one-pattern list has code width zero and therefore no per-posting impact-code bytes.

Offsets and declared lengths are measured in bits. Exact aggregate bit lengths disambiguate unused padding bits in the final byte. Empty channels contain no entries. The current implementation does not provide a raw-per-term fallback or a serialized generation header.

## Access and validation

The engine constructs a validated term decoder once for a posting list, checking the supplied posting count, term flags, checked offset/length arithmetic, exact channel bit limits, and zero-width singleton rules. A decode then performs a bounded local-code read, validates the local ID, performs a bounded palette-ID read, validates the global ID, and returns the original `u32`. The per-posting path is constant-step but pays two packed reads and two dependent dictionary lookups; the measured whole-query latency cost is material.

Malformed state returns an error. It is not reinterpreted as raw values, an empty list, or a valid fallback. Encoder arithmetic is checked; unsupported lengths or offsets fail closed. The codec's ability to store arbitrary `u32` patterns is separate from the engine's numerical admissibility policy.

## Qualification boundary

Codec tests include signed and negative zero, subnormal values, infinities, NaN payloads, arbitrary bit patterns, empty and constant populations, partial blocks, packed-word boundaries, malformed/truncated streams, invalid identifiers, invalid flags, and declared-count mismatch. The SCALE100K ordered posting and occurrence streams and tested query outputs matched the P2 reference. The original 7,120-case harness was not available and was not rerun; cross-layout P1/R0 equivalence is unresolved.

The measured A1-P layout is an in-memory exact candidate, not a file format or production contract. Any persistence format, raw fallback, alternative aligned palette, generation binding, or different numerical domain requires a separately versioned specification and qualification.
