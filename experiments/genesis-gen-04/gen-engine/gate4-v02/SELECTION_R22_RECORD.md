# Gate 4 V02 — selection under R2.2 (record)

Recorded 2026-11-30. Append-only.

- Stage-0 R2.2 freeze: `STAGE0_R22_FREEZE.json` (protocol `d246fa8d…`, script `4ab8604b…`, seed commitment `ae19bad7…`, unchanged seed).
- Selector: isolated AI selector (agent `adbc031395660e731`, internal), commit check passed, one selection run, exit 0.
- Corpus `selection_v02/G4V2_CORPUS_V01.json`, SHA-256 `f8f5d5da…`. 200 excerpts from 50 files. Verified by the owner-side check: doc ids unique and sequential, corpus hash matches manifest, manifest contains no text.
- Universe 281 files, eligible 215; exclusions: dir prefix 5, S01 origin 10, protected path 3, too few paragraphs 66, exposed near-duplicate paragraphs 0, within-corpus near-duplicate files 2.
- Revision families (name-level, same directory, version suffix): `ssa-02/fit-preflight` (v04, v05), `fas-s12-observer-plane-causal-dependence-v01/fas-s12-protocol` (v01, v02), `ssa-02/ssa-cb-01-proposal` (v01, v02). 8 excerpts each.

## Metadata review finding (protocol R2.2 §5)
- Chosen files stating an authentic version: **0 of 50**.
- Chosen files with a labelled date field: 4 of 50 (BANK-V3-FREEZE.md, OSG-00-CLOSEOUT-REPORT.md, PLAN.md, PHOENIX-SANDBOX-FORGE-CONNECTION-HANDOFF-v01.md).
- Family members with an explicit version-relation line: 1 of 6 (SSA-CB-01-PROPOSAL-v02.md). The other five do not state the relation.
- The review was mechanical (label and token scan) and not a semantic reading. The selector read origin files in-process for this review, as protocol §5 requires; no text is in any output.

## Status
Revision-family authenticity is not established by document content. Question authoring (including the six revision-sensitive questions) is held until the owner decides how revision-sensitive questions are handled. Other categories are not yet authored.
