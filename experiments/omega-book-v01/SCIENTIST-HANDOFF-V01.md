# Scientist handoff · Omega Book v01

**Disposition: engineering build complete; scientific qualification HOLD.**

Omega Book is the bounded fair-acquisition corpus prepared for the Precedent Loom / C14 evaluation. It is a provenance-rich source pack plus an inherited compact lexical store, not a trained candidate model and not a production release.

## What landed

- **95,594 admitted items** across the five content registers, with a separate confirmation and contamination-control population.
- **11,130,821 bytes of staged plaintext** (10.62 MiB), below the 10–25 MiB planning band.
- **4,583,244-byte lexical image** (4.37 MiB), below the 8 MiB cap. The existing C14 lexical implementation was fit on the development population only; confirmation text was not passed to the fitter.
- **Zero item byte/hash or attribution integrity errors** and **2,649 source groups** kept wholly within one split.
- Exact normalized, document-bounded word 8-gram check: **5,047 shared unique 8-grams**, 0.91868% of confirmation unique 8-grams. The largest reported register pair is technical/procedural (4,834). No overlap was removed. This needs review; it does not alone prove contamination or semantic independence.

## Review before qualification

1. Review the technical/procedural overlap at exact span level and determine whether the shared phrases are expected normative language, source reuse, or a split defect. Preserve the current immutable result; any revised split is a new version.
2. Decide whether the current Tatoeba sentence-fragment register is adequate for the dialogue requirement. It is not multi-turn conversation.
3. Decide whether to seek written permissions for excluded OpenStax titles and rights review for oral-argument / Congressional transcripts. They are not in the corpus.
4. Define the scientific evaluation protocol and independent confirmation gate before using the confirmation set for any candidate comparison.

## Resource and failure record

The lexical fit used 9.078 CPU-seconds / 9.311 seconds wall time. The first exact-overlap implementation was aborted after approximately 1,820.73 CPU-seconds, exceeding the stated 1,760 CPU-second headroom by approximately 60.73 seconds; no count is claimed from that attempt. The optimized exact audit passed in 12.328 CPU-seconds / 12.524 seconds wall time. Both attempts are retained in the attempt ledger and receipts.

## Evidence pointers

- [Corpus census and disposition](reports/OMEGA-BOOK-CORPUS-CENSUS-V01.md)
- [Item-level source manifest](SOURCE-MANIFEST-V01.json.gz)
- [Source and license decisions](ACQUISITION-DECISIONS.md)
- [Exact overlap audit](SPLIT-OVERLAP-AUDIT-V01.json)
- [Lexical-store receipt](LEXICAL-STORE-RECEIPT-V01.json)
- [Attempt ledger](BUILD-ATTEMPT-LEDGER-V01.json)
- [Builder](scripts/build_omega_book.py) · [audit runner](scripts/audit_omega_book.py)

No production integration, candidate training, or scientific promotion is authorized by these results. The appropriate next action is Scientist 1 review of the overlap and register coverage; preserve **HOLD** until that review defines a qualification protocol.
