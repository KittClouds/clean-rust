# REFINERY RF0102 · Lifecycle economics

## Matched fixture and method

Four fresh-process W1-H / IDX-P1 runs used the same synthetic S01 population (150 documents) and the same frozen first query (Q01). The filesystem cache was warm. The source-built and reopened query result digests were identical in every run. Timings are diagnostic observations, not a controlled cold-storage benchmark.

| Stage | Median | Range |
|---|---:|---:|
| Source acquisition | 661.5 µs | 544–802 µs |
| Source-to-index build | 7,176 µs | 7,105–12,269 µs |
| Snapshot write and sync | 9,430 µs | 4,869–15,406 µs |
| Fresh-process compiled open | 3,454.5 µs | 3,378–3,740 µs |
| First query after open | 81.5 µs | 73–84 µs |

All reopened query digests matched: `d6458beef8b1526b097833aa4314a5b0f4c36cf56cfbb9d8a8e2f9aef18b4557`. Source-builder calls were one per source build and zero during compiled open. The measured serialized artifact was 372,257 bytes in the four lifecycle repeats.

## Interpretation

For this small fixture, reopening took about half the median source-build time. Producing the snapshot cost more than building the index in this sample. The result therefore demonstrates reduced activation work after a snapshot already exists; it does **not** demonstrate that build-plus-write is cheaper for a one-time use, nor establish a general economic win. Reuse count, corpus scale, cold-cache I/O and source acquisition conditions may change the balance.

## Memory and disk observations

The lifecycle child-process samples were about 2.86–2.95 MB private bytes and 11.09–11.18 MB working set for the short held interval. The compiled-reopen golden supervisor sampled a peak of 25,702,400 private bytes and 27,705,344 working-set bytes. These are process samples, not allocator-live measurements or hard memory ceilings. Allocator-live bytes, page-fault attribution and cold mapped residency were unavailable.

The five compiled artifacts retained for independent decoding total 2,760,178 bytes. The final D: free-space snapshot is reported in `receipts/RF0102-STORAGE-AND-RESOURCE-V01.json`; it is a host snapshot, not a complete attempt-wide disk-growth census.

Full run data: `receipts/RF0102-LIFECYCLE-REPEATS-V01.json`. Golden process sample: `receipts/RF0102-GOLDEN-REOPEN-SOURCE-BOUND-20261204T222602Z.json`.
