# LEXICON-HANDOFF-V01

Inheritance package for FOUNDRY II · The Lexicon · Attempt `genesis-foundry-i-casting-20261205-v01`

Prepared, not executed. The Lexicon will investigate FST dictionaries, DAWGs and other compact immutable lookup structures. This package supplies the measured vocabulary, dictionary and descriptor facts it needs. No FST, DAWG or lookup change was made in the Casting (directive §6).

Alex is protected and unmodified. Its FST-to-bucket architecture is an engineering reference only.

## 1. Vocabulary cardinality by channel

| Channel | Historical SCALE100K | LONGPROSE | S01 |
|---|---:|---:|---:|
| Lexical terms | 51,082 | (per verifier `dictionary_terms`, below) | (per verifier `dictionary_terms`, below) |
| Alias terms | 4,874 | — | — |
| Morph, stem, compound terms | 0, 0, 0 | 0 in all channels | 0 in all channels |
| Total dictionary terms reported by the independent verifier | 55,956 | 4,478 | 2,751 |

The verifier's total counts all dictionary terms it decodes. The per-channel split is measured only for SCALE100K. Morph, stem and compound channels are empty, so their dictionary behaviour is unmeasured (R-19).

Source: `reports/CASTING-BYTE-ANATOMY-V01.md` §3; `receipts/independent/*-paired-representation-v01.json`.

## 2. Serialized dictionary bytes

| Structure (SCALE100K) | GNRF v1 (JSON) | GNRF v2 (binary) |
|---|---:|---:|
| Lexical dictionary | 756,845 | 614,716 |
| Lexical document frequencies | 156,892 | 204,336 |
| Alias dictionary and postings | 200,172 (95,825 dictionary + 104,347 postings) | 166,266 |

Source: `reports/CASTING-BYTE-ANATOMY-V01.md` §3 and §5. The v2 lexical document-frequency size is a serialized size and is not the runtime `lexical_df` component, which is listed in §4.

## 3. Dictionary record and identifier contract (v2)

- The format persists dictionary records as key and identifier pairs, in identifier order.
- Term identifiers are checked to be contiguous by the deep validator.
- Lexical postings reference terms by identifier. Each term has one posting list, with a row count and a document frequency.
- The format does not persist a lookup structure. Any key-to-identifier lookup used at runtime is constructed by the decoder and is not persisted. How long that construction takes is not separately measured (`CASTING-ACTIVATION-ANATOMY-V01.md`).
- Key sort order is not asserted by the format beyond the identifier contiguity above. This is an open item for The Lexicon (§6).

## 4. Runtime dictionary allocation (SCALE100K, v2 after open)

| Component | Logical bytes | Capacity bytes | Reported slack |
|---|---:|---:|---:|
| `lexical_dictionary` | 1,840,676 | 2,368,756 | 528,080 |
| `lexical_df` | 204,328 | 262,144 | 57,816 |
| `alias_dictionary` | 204,162 | 318,546 | 114,384 |
| `alias_postings` | 157,048 | 272,944 | 115,896 |

The lexical dictionary and the alias dictionary are small relative to the postings (`lexical_postings`: 45,145,496 logical, 64,612,016 capacity, 19,466,520 slack). Dictionary replacement would therefore not, by itself, change the dominant runtime cost.

Source: `receipts/CASTING-ECONOMICS-EXTRACT-V01.json`, record `scale100k-mixed-seed102` v2, `index_allocation_components_after_open`.

## 5. Term-to-posting descriptors

- Lexical: one posting list per term (51,082 lists at SCALE100K). Rows are 8 bytes (document ordinal and impact bits, two `u32`).
- Alias: 4,874 lists, 5,009 posting rows.
- Lexical posting incidences: 5,489,941. Total incidences: 5,494,950.

## 6. Expected replacement boundaries and open items

- The dictionary section and the posting descriptors are the replacement boundary for The Lexicon. The current format has the state as one section, so a dictionary replacement would require a new section identifier and a format revision.
- Open for The Lexicon: whether key sort order should be a format requirement; whether a reverse lookup (identifier to key) is needed by any consumer (not established here); the cost of building a lookup structure at activation (not measured).
- Validation requirements that a replacement must keep: identifier contiguity, posting-list boundaries, document ordinal range, and the source binding checks in `index.rs`.
- Compatibility: GNRF v1 remains the canonical format. A replacement must not change the logical term identifiers used by the posting lists. Changing them would change the logical generation.
