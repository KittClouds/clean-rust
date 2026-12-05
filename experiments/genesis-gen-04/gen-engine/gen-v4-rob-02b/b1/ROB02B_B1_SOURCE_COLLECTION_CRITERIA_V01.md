# ROB-02B B1 Source Collection Criteria v01

Status: written before any primary source was fetched for B1. Frozen on writing. Any later change is an explicit amendment with its date and reason.

## 1. Purpose

Collect authentic, independently sourced technical material for an instrument that can show whether typed relationship observations help retrieval. The material is natural text. Its relationships are not chosen for the mechanism.

## 2. Admissible source territories

1. Software dependency and implementation documentation (package metadata specifications, build and dependency references, project documentation).
2. Technical specifications and revision histories (IETF RFCs, PEPs, standards documents, versioned specifications with a changelog).
3. Issue trackers, proposals and development discussions (public proposal records with a stable URL and an identifiable revision history).
4. Scientific methods and technical implementations (method descriptions in technical reports or preprint text with stable identifiers).

## 3. Inclusion rules

A source root is admitted only if all of the following hold:

- It is a public, stable document with a fetchable URL and a retrieval date.
- Its text is in English and is not machine-generated from another source in the pool.
- It contains at least one information need that a reader could plausibly ask about it. The need is set in section 6 of the directive, not by any recognised relationship phrase.
- Its structure (headings, paragraphs, revision context) survives in the stored text.

A source root is not admitted for selecting it because it contains a relationship phrase that a proposed acquisition mechanism recognises. Roots are not chosen because native GENESIS does or does not retrieve them.

## 4. Lineage rules

Each root gets a lineage identifier. Two roots share a lineage if any of these hold:

- one is a mirror, translation, reformatting or derivative of the other;
- both quote the same underlying specification at length;
- they are successive revisions of the same document;
- they are issue or proposal records that share a thread.

All roots in a lineage go to the same partition. Lineage is decided before any judgment is made.

## 5. Freshness rule

Material already exposed in this project does not earn fresh-source credit. This covers the KEP corpus (ROB-01B-N), S01, the ROB-02A instrument and the ROB-00 pinned sources. These may support development and calibration only, and they are marked as exposed in the manifest.

Material fetched for B1 is fresh. It is recorded with its URL, retrieval time (UTC), the SHA-256 of the raw response bytes and a copy stored under `b1/sources/`.

## 6. Information-need rules

Information needs are written from the source's own content and the territory it covers. They are written before any native retrieval result exists for the root, and they are recorded with their origin class (natural, adapted natural, curator-derived or controlled). A need is not written to match a particular relationship predicate.

## 7. Passage segmentation rules

- Passages are the natural units of the source: section under a heading, or paragraph within a section where a section is long.
- Passage boundaries are fixed by a deterministic rule before any relevance judgment. The rule does not look at which passages answer a need.
- Each passage keeps its document identifier, revision identifier, heading path, field or section label where one exists, and its exact character span in the stored source.
- No passage is removed or merged to isolate an answer. No artificial distractor is injected.

## 8. Targets and disclosure

Targets (directive section 3): 16 development, 16 utility audit, 8 acquisition reserve roots. Targets are not quotas. Any shortfall is reported with the reason. No natural evidence is manufactured to reach a target.

## 9. Acquisition-reserve protection

Acquisition-reserve roots are collected and frozen separately. They are not opened for mechanism development, calibration or utility-audit tuning. Their hashes are recorded at freeze.

## 10. Recording

Every fetch writes a receipt line: root candidate id, URL, UTC time, HTTP status, byte length, SHA-256, and the territory class. Failed or rejected fetches are kept in the record with the reason.

---

## Amendment A1 (2026-12-03): freshness classes and lineage decisions

Status: appended after the continuation directive. The original text above (sections 1 to 10, frozen on writing) is unchanged. This amendment corrects the exposure classes recorded in `receipts/ROB02B_SOURCE_QUERY_MANIFEST_V01_partial.json`, which marked every source as "fresh" without checking project records. It records lineage decisions taken after a manual review of the shingle overlap screen. It does not reopen any acquisition decision.

### A1.1 Exposure classes

Four classes replace the binary fresh/exposed wording in section 5. They are assigned from project records searched on 2026-12-03 (text search over the project tree, excluding this directory).

- **Fresh**: no project record mentions the document, and no project file contains a pinned copy of it.
- **Related**: a distinct document from the same packaging or specification family as prior project material, sharing no quoted text at length with it, and not itself a copy of anything pinned.
- **Exposed**: the same document, or a successive revision of it, is pinned or was fetched and censused in a prior project record. Exposed material supports development and calibration only and earns no fresh-audit credit.
- **Uncertain**: the search cannot settle whether a document was exposed. Uncertain material earns no fresh-audit credit under this amendment.

Assignments:

| Source | Class | Evidence |
|---|---|---|
| rfc9562 | Exposed | Byte-identical (SHA-256 041870106b8701d9fa9261dcbc1679a6b7ab18cb179b37b69d7232431eac8042) to `gen-v4-rob-01br/sources/rfc9562.txt`. |
| rfc4122 | Exposed | Same lineage as RFC 9562 (successive revision; see A1.2). Exposure follows the lineage. |
| semver-2.0.0 | Exposed | semver.org specification was fetched and censused in ROB-01BN (`gen-v4-rob-01bn/ROB01BN_SOURCE_MANIFEST_V01.md`, row "semver.org specification"). Same document, so Exposed. |
| pep0508 | Related | Distinct document in the packaging-spec family. The project's pinned PEP 503 copy (`gen-v4-rob-01br/sources/pypa_name_normalization.html`) is a different document. No shared text at length. |
| python-dependency-specifiers | Related | Packaging-spec family, as for PEP 508. Its lineage is shared with PEP 508 (A1.2), which is a Related lineage. |
| pep0440, pep0517, pep0518, pep0594, pep0621, pep0632 | Fresh | No project record names these numbers or their URLs. |
| rfc3986 | Fresh | No project record mentions it. |
| whatsnew312-deprecated, npm-package-json, cargo-semver-compat, cargo-specifying-dependencies | Fresh | No project record found. The Cargo URL match in `gen-v4-scale-o-dfg-1/diagnostics` is a compiler note pointing at a nightly rustc page, not the Cargo reference. |

No source is Uncertain after the search. A later check that finds a prior copy of any Fresh or Related document will reclassify it, and the classification will be recorded as an amendment.

Consequence for fresh-audit credit: of the 16 collected documents, 3 are Exposed (RFC 4122, RFC 9562 and semver-2.0.0), 2 are Related (PEP 508 and the dependency-specifier document) and 11 are Fresh. The earlier "16 fresh" claim is withdrawn.

### A1.2 Lineage decisions after manual review

The 12-word shingle screen (`analysis/b1_extract_and_lineage.py`, `receipts/b1_extract_lineage.json`) is a screen only. Decisions use the criteria of section 4.

| Pair | Overlap (smaller doc) | Decision | Reason |
|---|---|---|---|
| pep0508 / python-dependency-specifiers | 0.491 | Same lineage (L01) | The current specification quotes PEP 508 at length and is its successor document. |
| rfc4122 / rfc9562 | 0.098 | Same lineage (L02) | RFC 9562 is the successive revision that obsoletes RFC 4122 (section 4, second bullet). |
| rfc3986 / rfc4122 | 0.042 | Separate lineages | Shared boilerplate and the URI-reference convention; no quoting at length. Not the same underlying specification. |
| rfc3986 / pep0508, rfc3986 / python-dependency-specifiers | 0.034, 0.023 | Separate lineages | About 100 shared 12-grams, consistent with shared URL-syntax wording, not a quotation at length. Recorded here as a dependency so the partition step keeps these three documents in view. |
| pep0594 / pep0632 | 0.009 | Separate | Different PEPs; short shared phrasing about deprecated modules. |
| cargo-semver-compat / cargo-specifying-dependencies | 0.006 | Separate | Different pages of the same reference. |
| All other pairs | below 0.007 | Separate | Shared terms only. |

Dependency record for partitioning: rfc3986 is kept in a separate lineage from the L01 and L02 groups, and no partition may place it alongside L01 or L02 on the basis of the shingle screen alone.

### A1.3 Scope of this amendment

- No source was added or removed by this amendment.
- Targets in section 8 are unchanged. Shortfall is reported in the findings file when written.
- Issue-tracker and scientific-method territories are not yet collected at the time of this amendment. Collection proceeds under section 2 and section 3 of the original text, unchanged.
