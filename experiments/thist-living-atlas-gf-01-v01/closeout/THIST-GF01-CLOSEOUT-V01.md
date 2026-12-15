# THIST-GF01-CLOSEOUT-V01

Campaign `thist-living-atlas-gf-01-v01`, Greenfield I. OWNER GO "GF01 · Preservation and Closeout", received 2026-12-13.

**Status:** accepted by the owner as completed within its reported experimental scope, **pending independent scientific review**. Qualification **HOLD**. Authority **proposed**. No promotion requested. Production changes: none. No successor campaign is authorised.

Read `THIST-GF01-ERRATA-V01.md` with the reports. It corrects the registered a004 summary (ratio direction), the storage claim, the dominance claim and several figures.

## Terminal disposition (owner's wording, with the scope this evidence supports)

| Item | Disposition | Scope note |
|---|---|---|
| Anatomical Observatory | Retain | |
| Reference Residual Atlas | Retain as a correctness and negative-economics instrument | 0 violations in 97.4 M audited pairs |
| Current certified acquisition architecture | Economically unfavorable | |
| Query-aware representation (B6) | Promising but unresolved | |
| Tested regional and cross-population representations | Rejected within measured scope | Cross-population means single-habitat basis transfer; a pooled basis was not tested (E-12) |
| First Breath | Supported incumbent within measured scope | Measured as kernel plus harness f64 rescore, not through the organ (E-04) |
| Production changes | None | |

## Historical attempts (distinct, unchanged)

| Attempt | Status | Library run key suffix |
|---|---|---|
| a001 census, contract, lock | completed | `a001:cfd64c3c2e0dcb4de2df` |
| a002 first B6 fit | **failed** | `a002:ee27c4e87ad020a52428` |
| a003 first grid | **aborted** | `a003:6bbb817d604bc3b4e8c1` |
| a004 observatory and baselines | completed | `a004:960f74078527d163e331` |
| a005 closeout (this) | registered after the commit; see `closeout/library/` | |

## Custody: what is in the commit

Reports, source (`scripts/`, `crates/`), raw result files, correctness receipt, evaluation lock and addendum, the three original manifests (unchanged), registration plan and receipts for a001–a004, reproduction notes, this folder.

## Custody: what is excluded

- Working vectors, query embeddings, query titles, partitions, per-row identity files and logs (`D:\thist-living-atlas-gf-01-v01-data\`, about 631 MB).
- Scratch copies of the inheritance documents (same place, `scratch\`).
- First Breath stores, model files, credentials and agent identity files.
- Build output (`C:\thist-gf01-target`).

## Outstanding custody obligations

1. **Single local copy.** The branch is not pushed; pushing needs separate authorisation.
2. **Working data is outside Git and outside the Library**, on D: (a slow USB disk). Its digests are in `manifests/THIST-GF01-DATA-MANIFEST-V01.json`. Without it, or without the unchanged source stores, the results cannot be reproduced exactly. It contains record titles and vectors, so keeping, moving or deleting it is the owner's decision.
3. **Source stores are live, not snapshotted** (Hall books and the R03 Library and Notebook stores). Their digests are in the census raw file.
4. **External build dependency.** `phoenix-embed-wire` is in `C:\code land\orraea-grand-foundation-v01` at commit `546bc2cc38bfc3f4963b1ded6c8b7c4127994b8f`. It is tracked there, and no remote branch contains that commit. It is not copied into this commit.
5. **In-repository dependency.** `phoenix-turboquant-owned` is tracked and unmodified at the parent commit `2f843f44`.
6. **One result script is a transcription** (E-15).
7. **Library holds metadata only.** File contents exist in Git and on this disk.
8. **Independent scientific review** has not happened.

## Built binaries (not committed)

| Binary | SHA-256 at closeout |
|---|---|
| `thist-atlas.exe` | `268e744f9a6744646a9f45e9b81e05f81252dda8c00e2e053e324824c89171ed` |
| `embed_queries.exe` | `8f11e89792318a121a8d418e912b5b6a8df52f7eabddc3ba9e01b7425ca19924` |

`cargo test` was run again after the measurements, so these digests describe the files present at closeout and are not proven to be the exact binaries that produced the timings.
