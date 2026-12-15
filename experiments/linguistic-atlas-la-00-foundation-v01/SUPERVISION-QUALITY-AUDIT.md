# Supervision Quality Audit (`SUPERVISION-QUALITY-AUDIT`)

## 1. D0 Bounded Sample Findings (30–45 Examples/Source)

- **Few-NERD (`45` train rows):** `135` entities, `7` no-entity sentences, `1` lowercase entity; confirmed IO-tagging over Wikipedia tokenized sentences (no nested entities, no common nominals).
- **WNUT 2017 (`45` train posts; `\t\n` blank-line quirk detected & fixed):** Verified emerging/unusual entities, `@user` handles, URLs, and high rate of entity-free UGC posts (`57.85%` corpus-wide).
- **GUM (`V12.2.0`):** Verified `100%` `# text` alignment (`0` mismatches across `227` files), `0` unclosed `Entity=` brackets across `64,461` spans, `1,998` MWT sub-token entity boundaries resolved cleanly, and `reddit` (`16` files) verified redacted (`___`) and quarantined.

## 2. Corpus-Wide Coordinate & Supervision Verification

- **UTF-8 Interval Integrity (`SOURCE-COORDINATE-RECEIPT.json`):** `513,564 / 513,564` spans verified with `0` invalid UTF-8 boundaries, `0` slice mismatches, and `0` empty/reversed intervals. Independent re-read verification (`INDEPENDENT-RECONSTRUCTION-RECEIPT.json`) confirmed `0` text SHA-256 mismatches across `175,791` documents and `0` slice mismatches across `2,000` sampled spans.
- **Coordinate Origin Honesty:** `227` GUM docs carry `ORIGINAL_SOURCE_BYTES`; `100` LitBank docs carry `SOURCE_CHARACTER_COORDINATES` converted to UTF-8 bytes; `175,464` token-only docs carry `RECONSTRUCTED_TOKEN_BYTES` (`space_join_v1`).
- **Negative & Unannotated Separation:** `41,200` common nominals and `16,246` pronouns remain `UNANNOTATED`; `68,406` out-of-ontology entities remain `ENTITY_OUT_OF_ONTOLOGY`; `0` were silently converted into `NON_ENTITY`.
- **Teacher Prohibition:** `0` model-generated or LLM pseudo-labels in `Atlas-A`/`Atlas-B`.
