# CASTING-CANONICAL-LOGICAL-COMPARISON-V01

Stage C-04 (The Assayer) · Attempt `genesis-foundry-i-casting-20261205-v01`

Question: do independently decoded GNRF v1 and GNRF v2 artifacts of the same logical generation yield the same canonical logical projection?

## 1. Method

- Each artifact is decoded by an independent decoder, not by the GENESIS runtime:
  - v1 by the inherited independent verifier, `reference/scripts/verify_refinery_snapshot.py`;
  - v2 by the Python standard-library decoder `decode_v2` in `scripts/verify_casting_representation.py`.
- The decoded result is two objects: the metadata object and the query-state object.
- Each object is serialized as canonical JSON (sorted keys, compact separators, UTF-8) and hashed with SHA-256. The verifier hashes incrementally.
- The comparison is between canonical objects, not between byte strings or between runtime structures.

## 2. Results

| Population | Documents | Dictionary terms | Posting incidences | Generation identity equal | Metadata equal | Query state equal | Verification mode |
|---|---:|---:|---:|:---:|:---:|:---:|---|
| S01 | 150 | 2,751 | 6,777 | yes | yes | yes | Full (negative controls executed) |
| LONGPROSE | 101 | 4,478 | 27,081 | yes | yes | yes | Full (negative controls executed) |
| SCALE100K (historical) | 100,000 | 55,956 | 5,494,950 | yes | yes | yes | Comparison-only (see §4) |

SCALE100K canonical digests, identical on both sides:

- canonical metadata SHA-256 `e5444d3a…f3e5` (v1 and v2);
- canonical query-state SHA-256 `6b6dabb1…c6f7` (v1 and v2).

Source receipts: `receipts/independent/s01-paired-representation-v01.json`, `receipts/independent/longprose-paired-representation-v01.json`, `receipts/independent/scale100k-paired-representation-v01.json`.

## 3. Physical identities behind one logical generation

The same logical generation has different physical artifact digests in the two formats:

| Population | v1 artifact SHA-256 | v2 artifact SHA-256 |
|---|---|---|
| S01 | `be108374…` (374,057 bytes) | `cb508c87…` (263,996 bytes) |
| LONGPROSE | `7b2fba76…` (1,726,229 bytes) | `c9bdbaca…` (967,744 bytes) |
| SCALE100K | `d18490bd…` (282,103,911 bytes) | `48a69520…` (148,063,221 bytes) |

The logical generation identity, the configuration identity and the logical manifest correspondence are equal in every row. This is the separation the directive requires in C-01: one logical generation, two representations, two independently expected physical digests.

## 4. Scope limitations

- The SCALE100K row is comparison-only. The run used the skip-controls mode, which disables deep structural validation and BLAKE3 recomputation of the sections. The v1 section BLAKE3 values were not recomputed (`section_blake3_recomputed: false`). The negative controls were not executed at this scale (`negative_controls.status = not_run_at_scale`).
- The projection compares decoded values. It does not compare native in-memory layout.
- The projection covers the decoded families of both formats: generation and configuration identity, source records, lexical and alias dictionaries and postings, positional directories, offsets and encoded spans, document arrays, temporal, helper and stale state, document frequencies and scalars.
- The projection does not, by itself, prove that every field the native engine reads is in the projection. The field-level census is in `CASTING-LOGICAL-FIELD-INVENTORY-V01.md`, and native behaviour is tested in `CASTING-NATIVE-EXACTNESS-RECEIPT-V01.md`.
- Morph, stem and compound channels are empty in all three populations. Their canonical equality is therefore established only for empty channels. Non-empty channel behaviour is unmeasured.

## 5. Negative controls inside the comparison

On S01 and LONGPROSE, a changed metadata identity is detected, a rehashed impact change is detected, and the original whole-artifact root rejects a rehashed metadata alteration. These results are in the same paired receipts.

## 6. Conclusion

Demonstrated: independently decoded v1 and v2 artifacts of the same logical generation have equal canonical metadata and canonical query state, at the S01 and LONGPROSE scale with full verification, and at SCALE100K by comparison-only verification.

Not demonstrated: full independent verification at SCALE100K.
