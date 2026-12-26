# QUANTSUGI-A003 · Negative Results & Hard Boundaries

**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

## 1. Exact Information-Theoretic Ceiling at `22×22` Full-Cell (`0 / 40`)
Exhaustive geometric enumeration over `FANO_SEAT = {(26,22),(14,30),(3,12),(25,10),(24,0),(15,20),(4,2)}` on the `32×32` torus proved:
- For `side <= 21`, `max_members_in_square = 4 / 7` (`0 / 1,024` families with `>= 5` erased; every family retains `>= 3` alive members).
- For `side = 22`, `8 / 1,024` families have `5 / 7` members inside the square (`alive = 2 < k = 3`), which is strictly below the `[7,3,5]` MDS Singleton erasure bound (`d - 1 = 4`). No `[7,3,5]` decoder can uniquely reconstruct `22×22` full-cell patches (`0 / 40` is an exact mathematical wall).
- For `side = 24`, `272 / 1,024` families have `>= 5` members inside the square.

## 2. Failed Intermediate Attempts Preserved Honestly
1. **Unconditional `uniq && agree == 4` voting in Round 1 `whole_doubt`:** Raised `21×21` full-cell to `30 / 40`, **but regressed `8..20` from `432 / 432` to `403 / 432`** and dropped `22×22 COLOURS_ONLY` from `7 / 8` to `4 / 8`. Cause: on a `4`-corrupt / `3`-clean `alive = 7` family, `35` triads have `~38%` probability of hitting a spurious 4-byte match (`4/256` per triad), falsely accusing clean cells; additionally `agree == 4` prematurely triggered whole-cell erasure on `COLOURS_ONLY`. Rejected.
2. **Certifying `alive = 5, agree = 4` inside `mend_single_family`:** Although `[5,3,3]` has `d' = 3` (`t = 1` when at most 1 error exists), when `2` errors remain in `5` alive symbols, `C(5,3) = 10` triads produce a `~7.8%` per-family spurious `agree = 4` collision rate, poisoning clean cells on `19×19` (`45/48`) and `20×20` (`35/48`). Rejected — `mend` strictly retains `agree == alive || agree >= 5`, while punctured `alive <= 6, uniq, agree == 4` is restricted to multi-family `whole_doubt` consensus (`bar = 7, 6`) where 7-family summation suppresses isolated spurious votes.
3. **Strict `vouched == 0` certified peeling:** Regressed `8..20` to `211 / 432` because corrupted cells occasionally match `1 / 7` original bytes by chance (`1/256` per byte), setting `vouched = 1` and permanently shielding the corrupted cell. Rejected.
4. **Mend-between-bars without Wave-2 peeling:** Because the `7` member slots `(cell, m)` belong to `7` disjoint MDS families, mending one family never changes the alive/clean count of any other family passing through the same cell; full-cell recovery requires peeling all corrupted cells before the final pure-erasure mend.

## 3. Remaining Unresolved Gaps
- **`21×21` remaining `16 / 40` full-cell misses (`SCRIBBLE 7/8`, `BLANK 4/8`, `STAMP 6/8`, `FOREIGN 4/8`, `SHIFTED 3/8`):** Caused by structured codeword coalitions (`BLANK`/`FOREIGN`/`SHIFTED` forming `4`-cell opposing coalitions in Wave 2 punctured `agree == 4` voting) and rare multi-family spurious `alive = 5` collisions. Improving `21×21` from `24 / 40` toward `40 / 40` would require spatial contiguity / patch-shape priors or list decoding, which we did not introduce to preserve patch-agnostic generality.
- **`24×24 COLOURS_ONLY` remains `1 / 8` (tied `a002`, `28×28` and `32×32` remain `0 / 8`):** Hard `4-vs-4` coalition ambiguity ceiling under `d = 5`.
- **`SHA-256` Origin Seal detects but cannot recover weight-5 forgeries:** Detection is `32 / 32 (100%)` (`.WHOLE_FORGED_REFUSED`), eliminating silent corruption, but algebraic recovery of `>= 5` coordinated errors in one `[7,3,5]` family is impossible by the Singleton bound.
