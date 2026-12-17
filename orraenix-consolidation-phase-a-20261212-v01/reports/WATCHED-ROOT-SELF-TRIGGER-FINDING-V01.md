# Watched-root self-trigger finding

## Finding

The live gateway watches `C:\code land\clean-rust\experiments` (root label `experiments`; other roots: `preservation`, `docs`). This Phase A folder is inside that root. Every file written here is indexed by the live library and triggers a live generation publication.

Phase A was therefore **not fully read-only toward the live system**. Its own writes caused live publications and, through retention, a pruning.

## Evidence

Read-only query of `ll_freshness` in `%LOCALAPPDATA%\KammiLinkV01\live_library.sqlite` (opened with `mode=ro`), filtered on this folder, as of 2026-12-12 ~20:00Z:

| File | Change | Hybrid status | Generation |
|---|---|---|---|
| COMMISSION-PHASE-A-DRAFT-V01.md | created | included | live-20261212T195037802Z |
| receipts/RUNNING-IDENTITY-V01.json | created | not_semantic_eligible | live-20261212T195616267Z |
| receipts/LIVE-RESOURCE-OBSERVATION-V01.json | created | not_semantic_eligible | live-20261212T195616267Z |
| reports/RESOURCE-CENSUS-V01.md | created | included | live-20261212T195616267Z |
| reports/UNLOAD-REFUSAL-FINDING-V01.md | created | included | live-20261212T195616267Z |
| PHASE-A-DISPOSITION-V01.md | created | included | live-20261212T195616267Z |
| receipts/PARITY-CHECKER-SELFTEST-V01.json | created | not_semantic_eligible | live-20261212T195832326Z |
| PHASE-A-DISPOSITION-V01.md | modified | included | live-20261212T195832326Z |
| harness/QUERY-WORKLOAD-V01.json | created | not_semantic_eligible | live-20261212T195832326Z |

`harness/parity_checker.py` does not appear (not indexed by this path's rules).

`live_library_telemetry.jsonl` shows a `lexical_batch` 3–12 s after each write and `hybrid_refresh` publications at 19:51:08Z, 19:56:44Z and 19:58:58Z. The 19:58:58Z publication pruned `live-20261212T193532397Z`, one of the five generations analysed in `reports/RESOURCE-CENSUS-V01.md`. Its metadata survives in `receipts/LIVE-RESOURCE-OBSERVATION-V01.json`; the directory itself is gone.

The corrections written after review (this file, the census correction, the disposition update, the V02 checker and its self-test) are also inside the watched root and will have triggered further publications. They are not listed above.

## Consequences

- `"live_system_changed": false` in `receipts/RUNNING-IDENTITY-V01.json` is accurate for direct actions (no restart, configuration change or store write) but not for indirect effects through the watcher. The receipt is retained unchanged; this finding qualifies it.
- Generation `live-20261212T195037802Z` is one of the five generations used as baseline evidence. Its 16 new embeddings include this commission's draft, so it is partly self-caused. The other four predate Phase A's first write (19:49:30Z) and reflect other work on the machine.
- Baseline runs on the copied installation are unaffected as long as the copy does not watch this root.

## Required before further Phase A work

1. Do bulky or frequent writes (installation copy, run outputs, raw logs) **outside** all watched roots, for example on `D:` or in a scratch directory. Bring back only final receipts and reports.
2. Expect each deliverable written here to cause a live publication (~20 s build, ~51 s CPU, ~616 MB generation). Write deliverables in batches.
3. The copied installation must be configured with watch roots that do not include `experiments`, or with watching disabled, so the two installations do not both react to the harness's own output.
4. Whether to move this folder out of the watched root is an owner decision; moving it would itself trigger removals and a publication.

## Relocation follow-up, 2026-12-12 20:05Z

Owner asked whether the Phase A folder should leave `experiments`. It was moved once to `C:\code land\clean-rust\orraenix-consolidation-phase-a-20261212-v01`, outside configured watched roots `docs`, `experiments` and `D:\kammi-preservation`. The destination did not exist before the move. The folder contains 11 files, and no Phase A paths remained in the live library artifact table after the watcher processed the removals.

The move caused one final hybrid publication: generation `live-20261212T200455489Z`, at 20:05:18Z. It contained 36,204 spans, reused 36,204 embeddings, built in 18,770.6 ms, wrote 615,935,425 bytes, and recorded peak working set of 3,075,604,480 bytes. The publication pruned `live-20261212T194939756Z`. The five currently retained live generation directories were read after publication. No further Phase A writes will be made under a watched root.
