# foundry-search a002

Copy of `foundry-search` on `foundry-catalog-a002` and `foundry-syntax-a002`. The originals and `orraenix-host` are unchanged. Package name: `foundry_search_a002`.

| Fault | Before | Now |
|---|---|---|
| Deleted files stayed searchable | found by name and text | gone from every lane |
| After a comment-only edit, the text, positions and revision were stale | stale | current |
| One edit rebuilt the word index over all files | all files | files changed since the last full build; a full build when they pass 32 to 256 |
| The text of every file was kept in memory | kept | read from the vault for a build, then dropped |
| Path, branch and names were copied for every symbol | copied | looked up when a result is shown |
| About 7 KB per symbol for the signature lane | 768 numbers, held twice | 2 bytes per letter of the signature, same scores |
| The caller bonus could push the exact name off the list | 28 of 37 names in the top 10 at 1,000 files | 37 of 37 |

## Measured

A copy of this repository's source, `bench/bench.ps1`, one run each, other programs using 5 to 35% of the machine. "Private" is committed memory. Logs are in `results/`.

| | 100 files | 1,000 | 2,000 | 7,000 |
|---|---|---|---|---|
| First index, before | 0.20 s | 8.3 s | 33.5 s | stopped at 6 GB |
| First index, now | 0.09 s | 0.71 s | 1.6 s | 4.4 s |
| Peak private, before | 77 MB | 796 MB | 2,171 MB | over 6,000 MB |
| Peak private, now | 37 MB | 171 MB | 288 MB | 766 MB |
| Settled private, before | 52 MB | 442 MB | 1,086 MB | - |
| Settled private, now | 25 MB | 82 MB | 131 MB | 371 MB |
| No change, before | 25 ms | 187 ms | 391 ms | - |
| No change, now | 14 ms | 3 ms | 7.5 ms | 18 ms |
| One-file edit, before | 99 ms | 307 ms | 537 ms | - |
| One-file edit, now | 30 ms | 14 ms | 17 ms | 27 ms |
| Comment-only edit, before | 179 ms | 201 ms | 370 ms | - |
| Comment-only edit, now | 30 ms | 16 ms | 18 ms | 27 ms |
| Delete, before (stayed searchable) | 20 ms | 192 ms | 394 ms | - |
| Delete, now | 30 ms | 11 ms | 79 ms | 29 ms |
| Middle query, before | 0.18 ms | 4.4 ms | 8.0 ms | - |
| Middle query, now | 0.06 ms | 0.53 ms | 1.0 ms | 3.3 ms |
| Links, before | 9,067 | 629,059 | 2,405,060 | - |
| Links, now | 2,047 | 24,423 | 42,227 | 168,731 |

- **First scan:** 44 to 54 s at 7,000 files in both versions when the files are new to Windows, because each file is checked the first time it is opened; a plain read takes 43 s. Once checked, 10.6 s before and 1.9 s now.
- **Growth while editing:** 200 edits at 7,000 files added 26 MB. The parts that grow are rebuilt when they reach about twice their fresh size.

## Limits

- **The vault keeps every version of every file.** 200 edits added 3 to 5 MB. Nothing prunes it, in either version. Whether that history should be kept is a decision, not a fault, so it is unchanged.
- Until the next full build, a changed file can rank a little differently by words. `foundry_search_settle` does the full build; call it when idle.
- The signature lane reads every signature, so its time grows with the tree (3.3 ms per query at 7,000 files).
- It relies on the vector being a hash of letters. Vectors from a real model would need the old directory back.
- If a changed file cannot be read back from the vault, its old entry stays and `read_failures` counts it.
- Nothing calls these packages yet.

## Tests

- `build.ps1` runs the tests of all three packages. One applies 40 rounds of random adds, edits and deletes and checks that links, names and ranking equal a fresh index.
- `regress/regress.ps1 -Which orig` runs nine tests against the original, and all nine fail. `-Which a002` runs them against the copies, and all nine pass.

Status: proposed, HOLD. AI-only review.
