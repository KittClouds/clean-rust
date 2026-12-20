# Omega Book

Omega Book is the C14 successor acquisition pack for the Precedent Loom's fair-register evaluation. The corpus is prepared and measured; scientific qualification remains **HOLD**.

## Result

- Clean source text: **11,130,821 bytes (10.62 MiB)** across development and confirmation populations.
- Inherited C14 compact lexical store: **4,583,244 bytes (4.37 MiB)**, below the 8 MiB ceiling.
- Lexical fit population: development only. Confirmation texts were not passed to the fitter.
- Provenance: per-item source identity, revision or edition, source hash, text hash, license, author/contributor, split lineage and text byte range are recorded in the source manifest.
- The exact source and byte audit passed with **zero integrity errors** and **2,649 source groups** kept within a single split. The exact overlap pass found **5,047 shared unique word 8-grams**, or **0.91868%** of confirmation unique 8-grams. The largest pairwise register count is technical/procedural (4,834); this remains visible for scientist review and is not silently removed. This lexical overlap metric does not establish semantic leakage.

## Six-register coverage

1. **Physical science:** 13 prose-only modules from the exact OpenStax University Physics source revision `db44eb99e9aa1d918fd8cf182f82ccdece9c7b11`. Its pinned repository license file states CC BY 4.0. Figures, media, tables, notes, exercises, solutions, answers and footnotes are excluded. Whole chapters are assigned to one split.
2. **Encyclopedia and reference:** 162 pinned Simple English and English Wikipedia article revisions. Pages are assigned by disjoint category groups; revision ID, timestamp, latest contributor and history URL are recorded. Templates, tables, references and media markup are removed.
3. **Technical and procedural constraints:** 8,033 Python 3.13.15 standard-library docstrings from 534 hash-verified files, inheriting the C14 file split, plus eight unchanged RFC plaintext files split by RFC number.
4. **Contemporary sentence fragments:** 94,873 English Tatoeba sentences with sentence IDs, contributor names and dates. Contributor groups are disjoint across development and confirmation. These are sentence-level examples, not multi-turn dialogue.
5. **Historical literature:** four Project Gutenberg works, attributed to Aesop/Townsend, Jane Austen, Arthur Conan Doyle and Mary Shelley. Whole author groups stay in one split and carry the `HISTORICAL_LITERARY` label.
6. **Holdout and contamination firewall:** the confirmation population stays separate from fitting. Exact normalized 8-token overlap is measured across it and development; document, author, category, contributor and RFC split groups are checked for cross-split reuse.

## Reproduction

Run from the repository root with Python 3.13.15 and `curl.exe` available:

```powershell
python -B experiments\omega-book-v01\scripts\build_omega_book.py
python -B experiments\omega-book-v01\scripts\audit_omega_book.py
```

The builder refuses to overwrite an existing `raw/` attempt. It uses the exact C14 Python source manifest and lexical implementation without changing C14 files. It keeps the Tatoeba archive in a temporary directory, writes only the sampled corpus into this campaign, and never accesses `D:\1Download`. The source manifest is gzip-compressed deterministically; its SHA-256 in receipts identifies the decompressed canonical JSON bytes, and the compressed artifact has its own SHA-256.

## Limits

- Copyright and license admission is based on the pinned source artifact and its recorded license evidence. No general legal opinion is claimed.
- OpenStax Chemistry 2e, College Physics 2e, Supreme Court oral-argument transcripts and unreviewed Congressional hearing transcripts are excluded pending the specific rights checks recorded in `ACQUISITION-DECISIONS.md`.
- Tatoeba does not supply conversational turns. A modern multi-turn dialogue source with clear per-item rights remains unadmitted.
- This is a source and lexical-store construction, not a Precedent Loom scientific qualification, production deployment or model training run.
- The initial exact-overlap implementation was aborted after about 1,821 CPU-seconds, exceeding the stated 1,760 CPU-second headroom by about 61 seconds. The optimized exact implementation completed in 12.33 CPU-seconds. Both attempts are retained; the aborted attempt makes no overlap claim.
- The prior C14 corpus, source manifests and receipts remain unchanged.
