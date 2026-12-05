# ROB-02B B1 findings v01 (instrument stage, no native retrieval)

Status: instrument partly complete. Audit set and two development pilots are complete. Development roots beyond the pilots have no information needs, queries or grades. Native retrieval was not run. Every judgment is a single-reviewer AI label from a subagent in this session.

## 1. What was built
- 46 documents collected and segmented into 14,788 paragraph passages (text of every document in `text/`, offsets in `receipts/B1_SEGMENTATION_ALL_V01.json`).
- 42 independent roots under the conservative rule (44 under the strict rule, which counts only pairwise lineage). The shared three-paper prompt-example cluster is one root.
- Freshness of roots: 38 Fresh, 2 Related, 2 Exposed. Documents: 40 Fresh, 3 Related, 3 Exposed (`receipts/B1_LEDGER_A_SOURCES_ROOTS_V01.json`).
- Partition: development 18 (including the two pilots), utility audit 16, acquisition reserve 8 (`receipts/B1_PARTITION_V01.json`). Audit and reserve come only from Fresh roots.
- Information needs and queries: 2 pilots (D1, D2), each with 2 needs and 2 queries; 16 audit roots with 2 needs and 4 queries each, 64 audit queries in total (`receipts/B1_LEDGER_B_NEEDS_QUERIES_V01.json`).
- Blind judgments: 2 pilots (57 and 143 passages) and 16 audit roots (5,504 passages), with 2 needs each.
- Calibration: C1 reassessed 15 D1-N1 grade-1 judgments and agreed on 14. C2 scored 16 contrast pairs and passed 14 (ranking was correct in all 16).
- Typed annotation: D1 has 95 observations and D2 has 159. All groundings are exact substrings of their passages.

## 2. Shortfalls (stated, not hidden)
- Targets were 40 roots (16 development, 16 audit, 8 reserve). The instrument has 42 roots: 18 development, 16 audit, 8 reserve. The population is therefore 2 roots above target, with 2 of the 42 roots counted as Related development material.
- Development roots other than the two pilots (16 roots) have no information needs, queries or grades. They are not needed for the audit measurement, but the instrument is not complete for development use without them.
- Audit information needs and queries were written by curator subagents from the first 150 paragraphs of each root. A need can therefore be unanswerable in the part of the document the author did not read. Origin class is curator-derived.
- Segmentation uses paragraph units and does not record heading paths (deviation from criteria section 7). Passage counts are large for some documents (the GPT-3 HTML has 722 passages), so audit grading per passage is costly and was done by one grader per root.
- Typed annotation and evidence-obligation coverage were checked at predicate level only. Topic matching is not automated, so the coverage result is weak evidence and is not a sufficiency test.

## 3. Calibration findings
- Topical versus contextual boundary: the two failures in C2 (K10 and K15) are both "why"-type needs. The topical passage in each states part of the answer (a partial reason, or the benefit that implies the limit), so the assessor's grade of 2 is defensible. This indicates the topical/contextual boundary is blurred for these needs. It does not show the assessor failed.
- The one C1 disagreement (R13, D1-P050) is about the cost of the feature. It does not say what the restriction prevents. The author's reading is grade 1, and the reassessment said 2. Both are recorded. The official pilot grade is not changed.

## 4. Lineage and freshness decisions
- Merged lineages: PEP 508 with the dependency-specifier page (quoted at length, 503-word verbatim run); RFC 4122 with RFC 9562 (successive revision).
- Kept separate despite a rule flag: IETF copyright boilerplate (RFC 3986 and 4122), the Python Packaging User Guide navigation menu (PyPA versioning discussion and dependency specifiers), and bibliography entries (LLaMA and Llama 2).
- Shared-material cluster: InstructGPT, HH-RLHF and Constitutional AI quote the same red-team prompt examples at length. They are kept as separate lineages in the strict count and as one root in the conservative count. They are placed in one partition.
- Related: PEP 508, the dependency-specifier page and the PyPA versioning discussion are cited or linked by the pinned PyPA name-normalization copy from ROB-01BR. PEP 440, 517, 518, 621, 594 and 632 have no project record and are Fresh.
- Exposed: RFC 9562 (byte-identical to the ROB-01BR pinned copy), RFC 4122 (same lineage), and semver-2.0.0 (censused in ROB-01BN).

## 5. Hash reconciliation
- Raw source bytes are unchanged for all 16 documents in the superseded partial manifest.
- Extracted text changed for 4 documents (RFC 3986, RFC 4122, RFC 9562, SemVer), because the markdown and text extractor was changed to use paragraph units. The other 12 text hashes are unchanged. Old and new values are in `receipts/B1_HASH_RECONCILIATION_V01.json`.

## 6. Superseded receipts (kept)
- `receipts/B1_PARTITION_V01_RUN1_SUPERSEDED.json`: first partition run. It placed the RFC 2000 pilot root in the audit set, which was wrong. Superseded by the rerun.
- `receipts/B1_LINEAGE_REVIEW_41_V01.json`: lineage review over 41 documents, before the five targeted additions. Superseded by the root table in `receipts/B1_PARTITION_V01.json`.
- `receipts/ROB02B_SOURCE_QUERY_MANIFEST_V01_partial.json`: partial manifest. Its raw hashes still hold. Its text hashes for four documents are superseded by the reconciliation.
- `receipts/B1_PILOT_QUERIES_FROZEN_V01.json`: written once before grading. Its needs and queries are unchanged, but the file was regenerated twice before grading because of a timestamp bug. The current file is the one that was frozen before grading.

## 7. Not registered
Files holding source text (the grader and annotator input files, the calibration inputs, the `text/` directory, the typed-annotation files whose groundings are exact source quotes, and the source copies in `sources/`) are not registered. They are hashed in the ledgers.

## 8. Limitations
- All judgments are single-reviewer AI labels. The graders are the same model family as the author. Nothing is human-adjudicated.
- Audit grades were made with the needs only. Queries were not used, so relevance is not query-specific.
- No native retrieval has been run. Nothing in this stage measures GENESIS.
