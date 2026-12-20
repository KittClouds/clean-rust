# O-MDF-1 fold proof (V01)

**Code:** `src/direct_runtime.rs` (group loop write paths, group-end fold, `mdf_eligibility_ratio`, `mdf_shadow_check`), features `mdf_fold`, `mdf_shadow`, `mdf_counters`, `mdf_defect_transient`.

## 1. Historical contract

For document `d` and group slots `g = 0..G-1` (G = active group count), the historical value is

`H(d) = min { winner_df(w[d,g]) : w[d,g] != None }`, with `usize::MAX` if no slot is non-None.

Ratio: `R(d) = f32::INFINITY` if `H(d) = usize::MAX`, else `H(d) as f32 / n` with `n = external_ids.len().max(1) as f32`. This is `min_df_ratio` unchanged.

## 2. Slot lifetime (lemma A)

Within one query, the slot `(d,g)` is written only while group `g` is processed. Writes are: the additive path (writes only when the slot is `None`), and the non-additive path (replaces the kind when the candidate impact exceeds the stored score; literal-first skips do not write). No slot is reset to `None` after its first non-None write during the query. The slot's kind is therefore final when group `g` ends.

Proof: the slot index `(d,g)` is accessed only in group `g`'s loop body. The additive write is guarded by `None`, and the non-additive write replaces only with a non-None kind (`kinds[k]` is always a matched kind). Hence once non-None, a slot remains non-None, and its kind changes only by replacement within group `g`. ∎

## 3. Membership (lemma B)

The group list `L_g` gains document `d` exactly when slot `(d,g)` changes from `None` to non-None. Each slot performs that transition at most once (lemma A), so `d` appears at most once in `L_g`. No `group_stamp` array is needed. The additive path pushes inside its `None` guard. The non-additive path pushes when the `mdf_was_none` flag, read immediately before the write, is true.

## 4. Fold invariant (lemma C, induction over groups)

Let `F_j(d) = min { winner_df(w_final[d,g]) : g <= j, w_final[d,g] != None }`, where `w_final` is the kind at group end.

- Base: before group 0, `doc_min_df[d] = usize::MAX = F_{-1}(d)`. Initialization at first touch makes this hold for every document of the query.
- Step: at the end of group `j`, the fold processes `L_j`. For `d` in `L_j`, slot `(d,j)` is non-None and final (lemma A), so `df = winner_df(w_final[d,j])`, and `doc_min_df[d] <- min(doc_min_df[d], df)`. For `d` not in `L_j`, slot `(d,j)` is `None` (lemma B), contributing nothing, and `doc_min_df[d]` is unchanged. Hence `doc_min_df[d] = F_j(d)`.

## 5. Query equivalence (corollary)

At query completion, after the last group, `doc_min_df[d] = F_{G-1}(d) = H(d)`. The eligibility call uses `R(d)` derived from `doc_min_df[d]` with the same expression as `min_df_ratio`. Therefore `R_fold(d) = R_hist(d)` bitwise, and every eligibility comparison (`R <= theta_df`) is identical.

Reset: `doc_min_df[d]` is reset to `usize::MAX` at first touch of `d` in each query; `group_docs` is cleared at query start and at each group end. Documents never touched are never read by the eligibility scan or the shadow loop (both iterate `touched`).

## 6. Edge cases

- **No winner (no matched slot):** `H = usize::MAX`, `R = INFINITY`; the fold keeps `usize::MAX`. Shadow counts these as `shadow_no_winner_docs`.
- **Empty and OOV groups:** contribute no slot writes, no list entries, no folds.
- **Winner replacement:** the fold reads the final kind at group end, so a rare-to-common replacement yields the common frequency, matching `H`. The transient value is never folded in the authoritative path.
- **Equal-impact ties:** a tie does not replace (`cand_sc > prev_sc` is strict), so the first-seen kind stays final; the fold reads that kind, as `H` does.
- **Literal-first suppression:** the suppressed write does not occur, so no list entry and no fold; the final kind is the literal kind, as in `H`.
- **Multiple channels (Lit, Alias, Morph, Stem, Compound, Frag):** `winner_df` is the same function as the historical scan, so channel-specific posting-list lengths are preserved.
- **Zero-impact candidates:** `cand_sc = 0` is not `> prev_sc = 0`, so no write, the slot remains `None`, no list entry. Historical `H` also excludes it.
- **Additive groups:** the additive path writes the kind only when `None`, so the retained kind is the first additive kind in the group. The fold reads that retained kind, reproducing the historical semantics. No minimum over all additive contributions is substituted.
- **Mixed groups:** additive and non-additive writes in the same group both leave a single final kind per slot; lemma A applies to both.
- **Zero and exceptional numerics:** `df` is a `usize` posting length and `n >= 1`; the conversion `usize -> f32` and division are identical to the historical expression, so `R` matches bitwise, including `INFINITY` for the no-winner case.
- **Threshold adjacency:** equality of `R` bits implies identical `R <= theta_df` outcome for any threshold.
- **Workspace reuse and width changes:** per-document state is reset at first touch; the group list is cleared at query start and each group end; unused slots of a narrower query are never written or read.
- **Refused and empty queries:** no group loop runs; no fold; no eligibility; the historical refusal path is unchanged.
- **Non-V3 engines:** the fold is maintained in the group loop only when compiled in. The authoritative eligibility path is `v3_build_pool` only. Historical `min_df_ratio` remains in every other path (the legacy tier-2 backfill is untouched). This is the declared historical fallback.

## 7. Defective transient fold (control)

The control folds the kind at each write, so a document whose first winner has a small df and whose later replacement has a large df keeps the small value. Then `doc_min_df[d] < H(d)`. The shadow comparator must detect this; on R23, S01 and LONGPROSE it does (45, 85 and 250 mismatches, all with folded below historical). On the SCALE populations the control reports no mismatches. The S1c work counters explain why: SCALE moderate and ubiquitous contain only singleton groups (no multi-expansion group, no replacement); SCALE mixed has 97 multi-expansion groups and 4 replacements in the S1c counting pass, and R23 has 586 multi-expansion groups with 179 replacements. The control is therefore detectable only where replacements with a changed df occur, and it is population-specific.

## 8. Not proved here

- Floating-point scoring beyond identical inputs to the eligibility test (not affected by the fold).
- Equivalence of the multi-expansion replacement case on synthetic hand-built fixtures; the verification here is population-level (R23, S01, LONGPROSE contain multi-expansion groups; SCALE does not).
