# Exposure Screen Deviation History V01 · ROB-04

Purpose: keep every screening attempt, including failed ones, so the replacement screen (`b1/receipts/EXPOSURE_SCREEN_V02.json`) is read against its history. Nothing here is deleted or overwritten.

Identifier presence is not proof of operator exposure. Identifier absence is not proof of non-exposure.

## Attempt 1 · background grep, first version (superseded, invalid)

- Command: background `/usr/bin/grep -rIl` over the project, writing to `exposure_screen_raw_hits.txt`.
- Outcome: the file was created with **0 lines**. The grep reported no hits, which conflicts with a known-positive sanity check (rfc3629 appears in `b1/manifests`). The screen was therefore not valid.
- Disposition: invalid. Not used as evidence.
- The file `exposure_screen_raw_hits.txt` (0 bytes) was deleted in the replacement step. It contained no data.

## Attempt 2 · background grep, per-identifier variant (superseded, incomplete)

- Command: a `for id in …` loop calling `grep -rIl -F` per identifier, backgrounded.
- Outcome: the output stopped after the first identifier (rfc3629). A `sed` expression in the same command failed with `unterminated 's' command`. The remaining identifiers were not reported.
- Disposition: incomplete and invalid. Not used as evidence.

## Attempt 3 · Python whole-project screen, first run (receipt not written)

- Command: Python `os.walk` over `C:/code land/clean-rust`, skipping `.git`, `target*`, `node_modules`, `__pycache__`; binary (NUL-containing) files and files over 50 MB not searched and counted; case-insensitive substring match on the 12 audit root identifiers.
- Duration: 2011 seconds.
- Printed summary: 300,367 files examined; 27,695 binary files skipped; 299 oversize files skipped; 0 read errors; known-positive control `rfc3629` in 8 files; per-identifier counts were printed (rfc5321 6, rfc9112 8, rfc3629 8, arxiv-2305.14314 6, arxiv-2312.10997 6, arxiv-2402.03300 6, sqlite-wal 8 with 1 outside the campaign folder, redis-persistence 6, git-gitformat-pack 6, pep0723 8, pep0735 8, pep0660 8).
- Outcome: **the receipt was not written.** The output path was relative to the wrong directory, so `json.dump` raised `FileNotFoundError`. The per-file path lists were held only in memory and were lost.
- Disposition: the printed counts are preserved as a log record only. They are not a validated receipt, and the per-file paths are unavailable from this run.

## Attempt 4 · Python whole-project screen, re-run with absolute output path (replacement)

- Command: as Attempt 3, with an absolute output path `b1/receipts/EXPOSURE_SCREEN_V02.json` and the output of the run written to a scratch log.
- Status: see `b1/receipts/EXPOSURE_SCREEN_V02.json` once written. The validated receipt records search scope, files examined, files skipped and reasons, known-positive control behaviour, identifier matches with paths, and errors.
- Note: Attempt 4 is the screen of record only if its receipt exists and its counts agree with Attempt 3's printed counts. Any disagreement is recorded here, not resolved silently.

## Attempt 4 · result (replacement screen, validated)

Receipt: `b1/receipts/EXPOSURE_SCREEN_V02.json` (written 21:42:59). Scan window: approximately 21:13 to 21:42 (process runtime 1785.6 s). Exit code 0. Errors: 0.

**Search scope:** `C:/code land/clean-rust`, all directories except `.git`, `target*`, `node_modules`, `__pycache__` (these directories were not entered, so their contents are not searched). Case-insensitive substring match on the 12 audit root identifiers.

**Files examined:** 300,375 searched for identifiers. 27,695 NUL-containing (binary) files were not searched, and 299 files over 50 MB were not searched. Coverage is therefore incomplete for binary, oversize, and skipped-directory contents.

**Known-positive control:** `rfc3629` in 8 searched files. Valid.

**Identifier matches (paths in the receipt):**

| Identifier | Attempt 3 printed | Attempt 4 | Difference |
|---|---|---|---|
| rfc5321 | 6 | 6 | 0 |
| rfc9112 | 8 | 8 | 0 |
| rfc3629 (control) | 8 | 8 | 0 |
| arxiv-2305.14314 | 6 | 6 | 0 |
| arxiv-2312.10997 | 6 | 6 | 0 |
| arxiv-2402.03300 | 6 | 6 | 0 |
| sqlite-wal | 8 (1 outside campaign) | 8 (1 outside campaign) | 0 |
| redis-persistence | 6 | 6 | 0 |
| git-gitformat-pack | 6 | 6 | 0 |
| pep0723 | 8 | 9 | +1 |
| pep0735 | 8 | 9 | +1 |
| pep0660 | 8 | 9 | +1 |

Files examined: 300,367 (Attempt 3 printed) against 300,375 (Attempt 4), a difference of +8.

**Interpretation of differences (not assumed identical):**
- The +1 for each of pep0723, pep0735 and pep0660 is attributable to `b1/SECOND_JUDGE_APPOINTMENT_V01.md`, which was modified at 21:37:05, inside the scan window. That file names the three Related identifiers. Whether the scan read the earlier or the later version cannot be determined from the receipt.
- The +8 files examined are consistent with files created or changed during the scan window (for example `proposals/NATIVE_DEVELOPMENTAL_CENSUS_CONTRACT_V02.md`, written 21:36:55). The receipt does not record per-file timing, so this is a consistent explanation, not a verified one.
- Attempt 3's per-file lists were never saved, so per-file differences cannot be checked against it.

**What these counts do and do not show:**
- Identifier presence is not proof of operator exposure. Most hits are the frozen B1 artefacts themselves (draw, manifests, needs, raw source files), which contain the identifiers by construction.
- Several hits are in protocol and proposal documents written during this work (second-judge record, census contracts, merged manifests). Those are documentation mentions, not operator reads.
- Identifier absence is not proof of non-exposure. The binary and oversize files and the excluded directories are not covered.
- One hit for sqlite-wal lies outside the campaign folder (`program-infrastructure/kammi-link-v01/crates/kammi-link-library/src/lib.rs`). Not examined in content, and not assessed here.

**Status:** the replacement screen ran to completion with a valid positive control and zero read errors. Its coverage is incomplete as described above, and the count differences are recorded and not resolved. No further automatic rerun is authorised.

## Owner acceptance (Round-3 closeout directive)

The owner accepted `b1/receipts/EXPOSURE_SCREEN_V02.json` as the completed bounded identifier-presence screen, within the declared limits: 300,375 searched files; 27,695 skipped binary files; 299 skipped oversize files; zero read errors; valid positive control (rfc3629, 8 matches). Excluded directory categories and coverage limitations are preserved as recorded above. The three additional PEP identifier matches are accepted as consistent with the change to `b1/SECOND_JUDGE_APPOINTMENT_V01.md` during the scan window. Exact historical per-file comparison is not claimed, because Attempt 3's path lists were lost. The sqlite-wal identifier match outside the campaign folder remains unassessed. Identifier presence is not proof of exposure, and identifier absence is not proof of non-exposure. The screen is accepted as the precondition for the native developmental census. No additional whole-project screening attempt is authorised.
