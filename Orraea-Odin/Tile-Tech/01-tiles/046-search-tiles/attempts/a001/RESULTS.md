# ORRÆA Search Tiles (`search-tiles-a001`)

- **Attempt:** `search-tiles-a001` (`a001`), built 2026-12-23
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`. No human or independent review has happened.
- **Library registration:** **pending.** Nothing was registered, committed or staged.
- **Donor integrity:** 477 of 477 files SHA-256 identical before and after (`kitsune-fst` 5, `dragonfly-x` 14, `dragonfly-spanner` 11, `syve` 43, `cbwa-v2` 104, `mnemosyne-bc01` 278, `kitsune-origin-slp` 9, `kitsune-trace` 13). Per-file hashes are in the source manifest.

## Outcome

| Tile | Prefix | Donor | Outcome | Cases | Comparisons | Mismatches | Donor defects |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: |
| `st_00_kitsune_fst` | `SKF` | `kitsune-fst` | **partial**: tile builds, donor is contested | 1792 | 262082 | **75** (all eager path, SKF-D2) | 4 |
| `st_01_dragonfly_x` | `SDX` | `dragonfly-x` | **partial**: tile builds, donor is contested | 1296 | 24173 | 0 | 2 |
| `st_02_dragonfly_spanner` | `SDS` | `dragonfly-spanner` | **partial**: tile builds, donor is contested | 2912 | 10193 | 0 | 2 |
| `st_03_syve` | `SSV` | `syve` | **pass** within the stated domain | 1073 | 10205 | 0 | 0 found |

"Partial" means the wrapper meets the tile format and its checks run, but the donor has at least one reproducible defect. Those three receipts carry `all_ok=false` and `belnap=3`. The build still exits 0, because each defect is pinned by a test that fails if it stops reproducing. "0 mismatches" for `SDX` and `SDS` applies to random domains that leave the known defect shapes out (see below).

## Rebuild

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\search-tiles\build-all-search-tiles.ps1"
```

The run reported here started from an empty `C:\orraea-odin-target\search-tiles\`, took about 154 s and ended `ALL_4_SEARCH_TILES_OK`. Its full log is `BUILD-ALL-A001.log`. Compiler: `C:\Tools\Odin\dev-2026-12\odin.exe`.

## Build results

| Tile | Tests | Executable bytes | Executable SHA-256 | Receipt SHA-256 | Cold-H |
| --- | --- | ---: | --- | --- | --- |
| `SKF` | 3/3 | 1013248 | `1d88cdd06929e5ac379f1245ae269654143e7e4c199bf3bdfad69438d1f7bfa6` | `b21df66e513b7b3d863800e96e289aa0c9fd905097e36b4e1ad5238bbfa7927a` | H=0/1/32 ok, 3/3 refusals, byte flip exit 4 |
| `SDX` | 3/3 | 792064 | `a938a511a84610676df3aac774a2b6058b37e77f3d3a490b4778eb91665a8b2d` | `ba92ba38bee8f59aa0e8b7021d95118f9824a51b7e2e94c19b8f78afe86818de` | H=0/1/32 ok, 3/3 refusals, byte flip exit 4 |
| `SDS` | 3/3 | 855040 | `d4208bf21c9264118e1c2d24195f81736d202160a79c2d05b9cde9b7abc1200c` | `baa8cca22d818bd4bdab9f194742ecec9fcb925fbcb419eadcba7739d8ed3a19` | H=0/1/32 ok, 3/3 refusals, byte flip exit 4 |
| `SSV` | 3/3 | 1040384 | `19bd43dcc54967836dfbdcb7ce7f753ae80504c907dd1fb2184a5ec7b9fb1d07` | `ff4dedfd09075272a436a991d50e5858b483bdbc54a823bbf4d3ebfc66953b91` | H=0/1/32 ok, 3/3 refusals, byte flip exit 4 |

Each receipt was byte-identical across two runs of the same executable. Executable hashes are **not** reproducible across rebuilds: earlier builds of the same source gave the same sizes and different hashes. Timings are only in the `*-A001-BENCH.csv` files and are not benchmarks.

## Float and `do` counts

Counted as source lines containing the token, after removing strings and `//` comments.

| File role | `SKF` | `SDX` | `SDS` | `SSV` |
| --- | --- | --- | --- | --- |
| `types`, `cold_h`, `test`, `cli` | 0 float, 0 `do` | 0 float, 0 `do` | 0 float, 0 `do` | 0 float, 0 `do` |
| `tile` | 0 float, 0 `do` | 0 float, 0 `do` | 0 float, 0 `do` | **6 float**, 0 `do` |

The `SSV` float lines exist because Syve weights and scores are `f32`. The donor and dependency sources themselves do contain `do` and floats; they were not edited.

## What each tile checked

### `SKF` (`kitsune-fst`)

Seven sections of 256 seeded cases, plus refusals.

- **EBA:** predicate not/or/and/diff and minterm partitions against own range membership, on probe runes 0..299 and the top 64 runes.
- **Dictionary:** up to 8 words of length up to 5 over `a..d`, against a sorted list.
- **Regex:** Echo-only atoms over `a..c` with concat, union and star, against an own position-set matcher. All strings up to length 4 and four of length 32..47, on the derivative, lazy and eager paths.
- **Equivalence:** `expr_equiv` against all strings up to length 7. No "different" answer lacked a witness within that length.
- **Compose:** one composition of two starred unions with echo, offset, drop and constant outputs.
- **Lens:** GetPut, PutGet and Create on one composed lens shape.
- **Rope:** random DFAs with insert and delete edits against a flat re-run.

**How the 75 mismatches were attributed.** A mismatch is tagged `SKF-D2` only if it is on the eager path, acceptance is right, output is wrong, and the expression has the structural trigger (a multi-range minterm whose first range is one rune). This is a rule, not a proof for each case: a different eager output bug with the same trigger would be tagged `D2` too.

### `SDX` (`dragonfly-x`)

- Overlapping, leftmost and 4-lane MLP scans against a naive scanner, with boundary rules, ASCII case fold, periodic and empty input, budget and cancel.
- 16 long-pattern cases for the scratch ring.
- Dynamic tiers with insert and delete against the naive scanner. **Ids are never reused** (`SDX-D1`).
- SLP scanning against naive scanning of the expanded text. **Boundary rules are always `.None`** (`SDX-D2`).
- `radix_dw` is exercised only through `build_automaton`, not called directly. `dyn_rebuild_tier` and `dyn_flush_dirty` are not called directly.

### `SDS` (`dragonfly-spanner`)

| Section | Cases | Compared against |
| --- | ---: | --- |
| Simple patterns and captures | 1200 | own backtracking matcher **and** donor `oracle_scan` |
| Layer-2 (balanced skip, scope, unordered, not-contains, bind/eq) | 1200 | donor `oracle_scan` **only**, so not independent |
| More than 64 positions | 256 | own matcher and donor `oracle_scan` |
| Scan limits | 256 | reported status and partial output being a subset |

The wide section uses alternations of gaps so that it does not hit `SDS-D1`. The layer-2 generator avoids the `SDS-D2` shape.

### `SSV` (`syve`)

- 256 random corpora (1..120 or 300..799 documents), 6 queries each, all 13 scorers, V12 and V13 index configs. Five traversal modes (exhaustive TAAT, BMW, BMM, windowed TAAT, adaptive) against an own exhaustive search. Document ids, order and score **bits** must match.
- 24 queries on a 33000-document corpus to get past the adaptive router's size threshold. The router chose exhaustive, MaxScore and windowed; it never chose WAND, which is run explicitly.
- 1560 oracle queries, 7776 donor searches, 4629 of them pruned or windowed, 163836 blocks or windows skipped on a bound, 125 queries with tied scores in the top k.
- Block codec: 792 round trips covering delta widths 0..32 and term frequencies up to 65535.
- As a check that the comparison can fail, I once reversed the oracle's tie order and once perturbed its prior by 0.01% in a scratch copy. Both produced mismatches. These two runs are not part of the build.

**Limit of this oracle:** it reuses the donor's `score_posting` and `scorer_prior_scale`. It checks traversal, pruning, ACL filtering, aggregation, ties and SIMD-versus-scalar parity. It does **not** check that the scoring formulas are right or that ranking is any good. Syve's own README keeps scientific qualification at HOLD.

Not covered: coalescing of duplicate postings, the 64-query-term clamp, NaN weights, decoding a corrupted arena.

## Donor defects

No donor was changed. Each minimal case below is run by its tile and recorded in its receipt.

| Id | Where | Minimal case | Expected | Actual |
| --- | --- | --- | --- | --- |
| `SKF-D1` | `lazy_sft_init` / `eager_compile` (`eba.odin:257`) | literal of 65 `a` atoms (1 distinct predicate) | compiles | assertion `len(preds) <= 64`, **process dies** (64 atoms works) |
| `SKF-D2` | eager path | `[b] Echo \| [a-c] Echo`, input `c` | `c` | eager emits `a` |
| `SKF-D3` | lazy SFT and eager | `concat(eps/"x", [a-b] Echo)`, input `b` | `xb` | `xa` (derivative path is right) |
| `SKF-D4` | lazy SFT and eager | `(([a-b] Echo) o ([a-b] +2)) o (c/"x" \| d/"z")`, input `b` | `z` | `x` (derivative path is right) |
| `SDX-D1` | `dyn_delete` then `dyn_insert`, same id | insert `abc` id 1; scan; delete 1; insert `xyz` id 1; scan `abc xyz` | 1 match at 4 | 2 matches, first at 0: **the deleted pattern comes back**. Re-inserting the same bytes makes `dyn_scan_leftmost` return an error |
| `SDX-D2` | `slp_scan_ac` | pattern `a` with `Both_Word` on `aaa` | 0 matches, as the static scan reports | 3. The header does not say rules are ignored |
| `SDS-D1` | `dag_enumerate_paths` (capture rules, at most 64 positions) | `class0 gap(0,24) capture0(any) gap(0,24) class0` on 24 class-0 tokens, `max_work` 4000000 | 2024 matches | 27, status Incomplete/Work: **exponential path enumeration** |
| `SDS-D2` | `scan`, anchorless rule without captures | `alt(bind(r0, any), bind(r1, any))` on one token | 1 record | 2 identical records |

One extra observation on `SDS-D1`, from a one-off scratch run that is **not** in any receipt: with default limits (`max_work` 2e9) the same scan had not finished after 100 s and was killed.

## What Cold-H does and does not show

The Cold-H code follows the precedent tiles, and so do its limits.

- Verify, in a new process, compares the four stored 64-byte records with a fresh recomputation, and requires `reopen_bytes=0 sha_checks=0 handles=0` at open.
- The horizon changes only the reported incarnation number. The stored payload is the same for H = 0, 1 and 32.
- The "3/3 tamper refusals" change the **expected** receipt in memory, not the file. Only the byte flip changes stored bytes, at one offset, at H = 32.
- The `cbwa-v2` envelope is sealed and checked in memory during write and is not saved. The `abi=` value printed by verify is the tile's constant, not read from disk.

## Other notes

- The owner listed a "Dragonfly X II". No project of that name was found. `st_02` wraps `dragonfly-spanner` under its real name, and nothing here says it is that project. **The owner needs to confirm what was meant.**
- These are not eyes: no Ocellus fields or slots were added.
- Donor `bench\main.odin` programs were not run, and no performance claim is made. Memory pressure on the machine was a reason to keep data small.
