# foundry-catalog a002

Copy of `foundry-catalog` that reads only what changed. The original is unchanged. Package name: `foundry_catalog_a002`.

| Fault | Before | Now |
|---|---|---|
| Every scan opened, read and hashed every file | 391 ms per scan at 2,000 files | 7.5 ms; only files whose size or time changed are opened |
| All text of a scan was held until the end | peak 124 MB at 7,000 files (100 MB of source) | peak 28 MB |
| A file that could not be opened was reported as deleted | deleted | left as it was, tried again at the next scan |

- A file written less than two seconds before it was last read is read again, so a second edit in the same clock tick is not missed. An edit that keeps both size and time after that is not seen.
- Every version of a file is still kept in the vault. Nothing removes old ones; see `foundry-search-a002/README.md`.

Measurements, limits and tests: `foundry-search-a002/README.md`.
Status: proposed, HOLD. AI-only review.
