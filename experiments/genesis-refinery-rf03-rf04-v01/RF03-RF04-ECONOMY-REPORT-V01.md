# GENESIS Refinery RF03/RF04 — S01 lifecycle economics

## Measurement setup

The protected RF0102 executable/source package and successor used the same synthetic S01 population, query Q01, generation/configuration identities and output projection. The fixture has 150 documents and 55,557 UTF-8 source bytes. The persisted representation was 372,257 bytes. Three parent runs and three post-admission-bound candidate runs were retained. The candidate is the final API revision that checks `max_artifact_bytes` before hashing.

Both groups produced the same artifact SHA-256, `6519dc9378a6324a8fc56e57777e3bff10489342bf24a4dbe8ad41016ecb35de`, and query-result SHA-256, `d6458beef8b1526b097833aa4314a5b0f4c36cf56cfbb9d8a8e2f9aef18b4557`. Every candidate fresh-process open reported zero source-builder calls.

## Matched single-run results

| Measure | RF0102 parent runs | RF03/RF04 candidate runs | Median parent | Median candidate |
|---|---:|---:|---:|---:|
| Source build (µs) | 10,727 / 8,038 / 8,786 | 9,340 / 8,234 / 9,472 | 8,786 | 9,340 |
| Write + sync (µs) | 6,758 / 5,040 / 5,782 | 4,595 / 5,203 / 5,683 | 5,782 | 5,203 |
| Fresh-process compiled open (µs) | 3,617 / 3,451 / 5,430 | 3,944 / 3,860 / 4,351 | 3,617 | 3,944 |
| First query after open (µs) | 105 / 97 / 161 | 57 / 43 / 54 | 105 | 54 |
| Warm-query median (µs) | 15 / 16 / 29 | 15 / 15 / 15 | 16 | 15 |

These are three-run, small-fixture observations with filesystem cache effects. The candidate open median is 327 µs slower on this fixture. The first-query result is lower, but no causal claim is warranted from this sample. Build and write measurements overlap within observed variability. **No economic superiority is established.** The measured benefit here is a stronger, explicit whole-artifact identity and caller admission contract, not a demonstrated speed or memory reduction over RF0102.

The persistent open does skip source-to-index construction: parent and candidate reopen paths both report zero builder calls. This confirms the persisted representation is reopened rather than rebuilt; it is inherited capability, not a new RF03/RF04 speedup.

## Resource observations and limits

The candidate lifecycle example captured process snapshots at acquisition, build and write stages. These small per-process values are included in the machine receipt and are not a matched parent comparison. The bounded runner measured process-group commit/private/working-set across supervised commands; it did not provide allocator-live bytes, allocation traffic or storage-device physical I/O. Cache-cold activation was not isolated. One query (Q01) is not a representative serving distribution. The 1/2/4-reader exercise establishes that independent workspaces returned results under the tested schedule; its microsecond timings are not a concurrency performance claim.

The release retains the RF0102 incumbent and all measured representations. Larger mixed and long-document populations, repeated cold-start trials and allocator-level measurements remain open.
