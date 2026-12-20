# FF-KESTREL-00N Phase B-R2 R8 Report

**Release:** `FF-KESTREL-00N-PB-R2-TEACHING-20261129-08`  
**Status:** Structural and text-grounded construction checks pass; fresh independent semantic review is in progress. Phase B remains partial and unfrozen; Phase C is blocked.  
**Model contact:** None. No UltraBERT forward, feature extraction, head training, or backbone adaptation occurred.

## Release rationale

R7's fresh 64-root blind review found one confirmed generator-target defect in B7: the outer mention of a current/later bulletin omitted its relational `from PERSON` modifier, contrary to annotation policy v7. Other R7 discrepancies were adjudicated as validator omissions or terminal-punctuation alignment handled by scoring v6. R7 is preserved as a superseded release. See `../release-07/R7_ADJUDICATION_ADDENDUM.md` and its archive manifest.

R8 keeps policy v7, schema v4, scoring v6, and the R7 TRAIN examples unchanged. Its B7 renderer constructs the entire bulletin NP span and retains the separate person mention nested within it. A text-first audit passed all 80 B7 DEV documents and confirmed all 400 B7 TRAIN documents were unchanged. The R7/R8 release-delta audit confirms byte-identical TRAIN text, alignments, and targets.

R8 uses a new DEV seed and a disjoint B1 DEV object vocabulary because exact B1 text combinations had been exhausted in R1–R7. It preserves the same item/container/place roles and tested B1 syntactic patterns. The intent is fresh text for semantic validation, not an expanded claim about grammar transfer.

## Population and integrity

The generated corpus contains 800 TRAIN counterfactual roots and 160 DEV roots across eight families. This is 960 independent roots, 1,920 latent states, and 3,840 rendered documents; latent states are not independent worlds. Structural checks passed exact UTF-8 spans, references, sibling counts, text/identity leakage screens, and split integrity. Schema v4 validated 3,840 annotations. The tokenizer-only audit passed pinned-file hashes, offset probes, right-padding and sampled batch/unbatch checks; maximum lengths are 73 TRAIN and 64 DEV tokens, with no truncation. A text-first B1 audit passed all 480 B1 documents and confirmed `inside` is directed while `beside` is symmetric.

Receipts are in `receipts/`. The R8 precontact review freeze is `receipts/PREBLIND_FREEZE_R2_R8.json`, SHA-256 `67fb97db2a3f24aa8b9d9ef70bb5ac6522a710b615b6eacfb593000054da5738`. The frozen panel contains 64 fresh counterfactual roots (8 per family), 128 latent states, and 256 documents. It excludes all prior document IDs and exact text hashes; the freeze reports zero repeated exact texts. Counterfactual siblings remain together. The reviewer receives only policy v7, schema v4, and the input-only packet.

## Independent semantic review

Pending at time of release preparation. The required post-commit target comparison and English-first discrepancy adjudication have not been run. No structural or tokenizer check is counted as semantic validation. The reviewer’s work is agent annotation, not human gold adjudication.

## Qualification custody and disposition

No QUAL examples were generated. The scientific Owner GO does not constitute the central custody grant. The earlier central-board request was rejected because caller `scientist_1_chatgpt` lacks `board:write`; no registered independent custodian or exact run/stage/policy-hash/expiry/action grant is available. A shared Notebook search surfaced only the proposed critique note, not a custody grant. No QUAL custody receipt exists. Phase B remains partial and unfrozen pending completed semantic adjudication and any required versioned repair. Phase C remains blocked.

## Boundary

No Phoenix assistance, external retrieval, historical observer heads, bank datasets, Enoch corpus, GEN-04/05 data, model execution, feature extraction, training, backbone adaptation, protected access, or production integration was used.
