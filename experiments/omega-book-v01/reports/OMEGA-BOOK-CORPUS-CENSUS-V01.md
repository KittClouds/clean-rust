# Omega Book · Corpus census and disposition

**Campaign:** OMEGA-BOOK-V01  
**Build:** complete within acquisition limits  
**Scientific qualification:** HOLD  
**Scope:** source acquisition, provenance, split construction, compact lexical-store construction, and exact source/overlap audit. No candidate Precedent Loom model was trained and no production system was changed.

## Corpus and resource result

| Measure | Result |
|---|---:|
| Staged plaintext files | 11,130,821 bytes (10.62 MiB) |
| Canonical source manifest | 117,755,544 bytes uncompressed; 8,906,441 bytes gzip |
| Decompressed manifest SHA-256 | `1546e97798a6f9b9b9588458e47ff0f648c495a715834a49f43266e24b211027` |
| Compressed manifest SHA-256 | `9e848943a391a85cb4833110a6793b716188d3e43c21823e1b57f131325bfd83` |
| C14 lexical store | 4,583,244 bytes (4.37 MiB), below 8 MiB |
| Lexical fit | Development population only; 71,149 source documents, 71,147 train sentences |
| Lexical fit CPU / wall time | 9.078 / 9.311 seconds |
| Acquired items | 95,594 |

The six-register matrix is represented by five content registers and a separate holdout/contamination-control register. Coverage is detailed in the README and per-item source manifest.

## Integrity and split audit

The exact document-bounded 8-token audit passed with zero source or byte-integrity errors. It found 2,649 source groups and zero groups assigned to both development and confirmation. The 1,202,653 development tokens yielded 721,791 unique 8-grams; the 714,285 confirmation tokens yielded 549,375 unique 8-grams. Exact shared unique 8-grams: **5,047**, equal to **0.91868%** of confirmation unique 8-grams.

The largest reported register pair is technical/procedural development versus technical/procedural confirmation: 4,834 shared unique 8-grams. The audit reports overlap; it does not remove it. This is a lexical contamination signal requiring scientific review, not by itself proof of source leakage. It also does not establish semantic independence. Source-group separation and phrase overlap are separate checks.

Optimized exact audit: 12.328 CPU-seconds, 12.524 seconds wall time. The prior implementation is retained as an aborted attempt: it was stopped at approximately 1,820.73 CPU-seconds after the 1,760 CPU-second unprotected headroom was exceeded by approximately 60.73 seconds. It produced no overlap count. The optimized implementation uses exact token-ID tuples stored as 8 x uint32 keys, not a probabilistic digest.

## Admission decisions and limitations

- Admitted OpenStax material is pinned to repository revision `db44eb99e9aa1d918fd8cf182f82ccdece9c7b11`; that exact revision's license artifact was captured and hashed. This does not generalize to later editions.
- Chemistry 2e and College Physics 2e remain excluded pending explicit rights/AI-ingestion clearance. Supreme Court oral-argument transcripts remain excluded pending transcript-rights review. Congressional items require per-item author and third-party-material review.
- Tatoeba contributes attributed sentence fragments, not multi-turn conversational dialogue.
- The historical register is explicitly labeled `HISTORICAL_LITERARY`; whole author groups remain within one split.
- `D:\1Download` was not accessed. C14 source material and receipts were not modified.
- The source and lexical artifacts are not yet a scientific qualification, a production index, or model training. **HOLD** remains the correct disposition pending Scientist 1 review of source suitability, especially the measured 8-gram overlap.

## Evidence files

- `SOURCE-MANIFEST-V01.json.gz` — item-level source, license, revision, split, byte-range, and content-hash records.
- `SPLIT-OVERLAP-AUDIT-V01.json` — exact split, integrity, and 8-gram results.
- `LEXICAL-STORE-RECEIPT-V01.json` — C14 lexical-store construction and resource receipt.
- `results/EXACT-8GRAM-ATTEMPT-001-ABORTED.json` — retained failed audit attempt.
- `ACQUISITION-DECISIONS.md` — source admission and exclusion rationale.
- `scripts/build_omega_book.py` and `scripts/audit_omega_book.py` — reproducible builder and audit runners.
