# 15A · Omega Book technical/procedural overlap review

**Disposition: HOLD confirmed.** This is an additive, read-only audit of the frozen `omega-book-v01` population. It does not alter the v01 manifest, raw text, lexical image, or prior receipts. The inspected confirmation population is now audit-exposed and must not be treated as an untouched qualification holdout.

## Exact source-bound trace

The source and byte-bound 15A runner traced all **4,834** technical/procedural shared unique word 8-grams to every source item and zero-based token position. The compressed ledger contains source IDs, split groups, source/text hashes, token positions and RFC section labels; it stores **no copied source phrases**.

The span-trace pass used **3.750 CPU-seconds** and **3.793 seconds wall time**.

| Match family | Shared unique 8-grams | Dev source items | Confirmation source items |
|---|---:|---:|---:|
| Python standard-library text → Python standard-library text | 1,951 | 70 | 36 |
| RFC → RFC | 2,878 | 4 | 4 |
| Python text → RFC | 4 | 4 | 3 |
| Mixed Python/RFC dev sources → RFC | 1 | 3 | 1 |

The distribution rules out a simple explanation that the whole signal is generic license boilerplate. The RFC matches are concentrated in related specifications, and the exact section mapping includes substantive protocol sections as well as front matter and references.

## Directly related specification leakage

The largest document pair is **RFC 9113 (HTTP/2, development) → RFC 9114 (HTTP/3, confirmation)** with **2,326** pairwise shared unique 8-grams. RFC 9114 describes mapping HTTP semantics over QUIC and explicitly discusses HTTP/2 features and extensions carried forward to HTTP/3, so this is a direct lineage relationship, not an independent-source test. [RFC 9113](https://www.rfc-editor.org/rfc/rfc9113.html) · [RFC 9114](https://www.rfc-editor.org/rfc/rfc9114.html)

The traced section pairs include corresponding protocol material: RFC 9113 §5.5 / RFC 9114 §9, cacheability of pushed responses, the CONNECT method, conventions and terminology, compression, padding, malformed messages, denial-of-service considerations and normative references. The section-pair counts are incidences: a phrase may occur in multiple source-section pairs, so those counts are not additive to the document-pair total.

Other large document pairs include RFC 9110 → RFC 9114 (620), RFC 9110 → RFC 8446 (449), RFC 9112 → RFC 8446 (408), and RFC 9113 → RFC 9000 (403). RFC 9110 defines HTTP semantics shared across versions; RFC 9114 identifies this relationship directly. [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html)

The original split enforced document/file/category/author/contributor disjointness, but it did not enforce **derivation-family disjointness**. Whole-RFC assignment therefore did not prevent the HTTP/2→HTTP/3 lineage crossing dev to confirmation. Python file-level separation likewise permits repeated standard-library documentation across files.

## Qualification ruling and repair recommendation

- Do **not** run a qualification or candidate comparison against the v01 confirmation set. It was inspected for this audit, and the technical/procedural overlap contains substantive, directly related protocol text.
- Preserve v01 unchanged as an acquisition and diagnostic population. Do not erase the evidence by removing overlap from its original receipts.
- A future candidate should assign related specification families as one split group before any fitting. In particular, keep the HTTP semantics/HTTP version RFC family together; define and freeze lineage rules before selecting a new confirmation population.
- Boilerplate quarantine alone is insufficient: major overlap remains in protocol-body sections. Any normalization or boilerplate filter should be reported as a separate derived view with source-bound removals and a second exact audit.
- Because the original confirmation texts have now been inspected, a new confirmation set must come from source families not selected or tuned in response to these results. If no clean family-sized holdout fits the corpus budget, leave the technical register training-only and acquire a fresh independent holdout.
- Tatoeba is still sentence-level data, not multi-turn dialogue. Modern turn-taking and ellipsis remain an unfilled register gap; do not count this register as conversational coverage.

## Reproducibility

Run from the repository root:

```powershell
python -B experiments\omega-book-v01\scripts\audit_technical_overlap.py
```

Outputs:

- `results/TECHNICAL-OVERLAP-DIAGNOSIS-V01.json` — source-family, RFC-pair and section-pair census.
- `results/TECHNICAL-OVERLAP-LEDGER-V01.json.gz` — occurrence-level references for every shared technical 8-gram.

Both outputs bind to the decompressed source-manifest SHA-256 `1546e97798a6f9b9b9588458e47ff0f648c495a715834a49f43266e24b211027`. The runner requires the original 4,834 shared-key count and stops on changed source bytes or manifest identity.
