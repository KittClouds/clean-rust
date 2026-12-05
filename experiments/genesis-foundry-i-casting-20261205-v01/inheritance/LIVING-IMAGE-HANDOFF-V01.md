# LIVING-IMAGE-HANDOFF-V01

Inheritance package for FOUNDRY III · The Living Image · Attempt `genesis-foundry-i-casting-20261205-v01`

Prepared, not executed. The Casting makes no claim of direct mapped serving. This package records the section boundaries, record encodings, invariants and ownership facts that The Living Image will need. It separates sections that are potentially borrow-ready from sections that have been qualified for borrowed execution. None has been qualified.

## 1. Section boundaries (SCALE100K, measured)

| Region | Start (bytes) | Length (bytes) | Notes |
|---|---:|---:|---|
| Superheader and directory | 0 | 184 | Magic, version, lengths, capability word; two 72-byte directory entries |
| Metadata section | 184 | 10,489,003 | Generation and configuration identity, source records |
| Canonical padding | 10,489,187 | 5 | Zero bytes |
| State section | 10,489,192 | 137,574,029 | Count-prefixed vectors in fixed order |
| End of artifact | 148,063,221 | — | Total |

The state section starts on an 8-byte boundary. The directory records each section's offset, length, record count, record width and SHA-256.

## 2. Record encodings

| Record | Width | Fields | Source |
|---|---:|---|---|
| Lexical posting row | 8 bytes | Document ordinal (`u32`), impact bits (`u32`) | `pos` and posting vectors |
| Positional directory entry | 12 bytes | Term (`u32`), start (`u32`), count (`u32`) | IDX-P1 navigation, unchanged |
| Per-document offset | 4 bytes | `u32` offset into the directory | IDX-P1 |
| Encoded positional payload | 1 byte per element | Raw IDX-P1 bytes | Stored directly; not re-encoded |
| Document vectors | 8 bytes per element (`u64`) | External identifier, text bytes, token count, attribute bytes | Document arrays |
| Temporal row | fixed | Temporal and revision state | Temporal section |

Every vector is preceded by an explicit `u64` count. The format does not declare a per-vector alignment.

## 3. Alignment

- The format declares 8-byte alignment for section starts and canonical zero padding between them.
- It does not declare alignment for individual vectors within the state section. The element data of a vector can begin at any offset that the preceding vectors' lengths produce.
- Borrowed use of any state vector would therefore need an alignment rule per vector, or an element copy. This is an open item for The Living Image. It is not a defect in the current owned path, which decodes each element.

## 4. Cross-section invariants (checked by the owned decoder)

- Document ordinals in lexical postings are within the document count.
- Term identifiers are within the dictionary.
- Positional offsets and directory entries are within the encoded payload.
- Source document identifiers are strictly ordered, and their document count and text-byte spans match the state (source binding in `index.rs`).
- Generation and configuration identity in the metadata section match the caller's expectation before the state is built.
- The whole-artifact digest is verified before parsing.

Deep validation additionally checks cross-record consistency. The SCALE100K deep validation did not complete in the independent verifier (R-03). The native owned decoder performs the source-binding checks at scale.

## 5. Ownership and lifetime

- The owned path reads the artifact into a buffer, verifies the complete bytes, decodes each vector into owned storage, and then builds the index. The index owns its vectors.
- The input buffer is released after open. Measured retained memory after queries is 186.6 MB for SCALE100K v2 against 262.3 MB for v1 (`CASTING-ACTIVATION-ANATOMY-V01.md` §5).
- The runtime structure after open has 145.1 MB logical and 165.4 MB capacity at SCALE100K (v2 and v1 alike).

## 6. Potentially borrow-ready sections (not qualified)

| Section | Why it is a candidate | What is missing |
|---|---|---|
| Lexical postings | Fixed 8-byte rows | Per-vector alignment rule; borrowed execution never tested |
| Lexical positional directory | Fixed 12-byte entries | Same |
| Per-document offsets | Fixed 4-byte `u32` | Same |
| Encoded positional payload | Raw bytes | Navigation dependence on the existing IDX-P1 code, unchanged |

None of these has been qualified for borrowed execution. The Casting does not claim direct mapped serving (directive §19.2).

## 7. Remaining verification costs

- Full independent validation at SCALE100K did not complete within 901 s (R-03). Verification cost at larger scales is therefore unknown.
- Native deep validation cost at SCALE100K is not separately measured.
- A stable-byte serving design would need the whole-artifact digest to be checked on the same bytes that are served (directive §10.4). The owned path does this. A borrowed path has not been designed.
