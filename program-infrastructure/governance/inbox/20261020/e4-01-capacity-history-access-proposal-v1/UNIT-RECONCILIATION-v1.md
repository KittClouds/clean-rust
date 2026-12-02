# E4-01 Unit Reconciliation: Complete-Frame Support

**Versioned correction:** `FF-E4-01-UNIT-RECONCILIATION-v01`  
**Status:** prospective clarification; not an execution grant or successor contract.

## Authority and predecessor

Chief's consolidated recovery review `CONSOLIDATED-REVIEW-v1.json` (SHA-256 `ec139731d7a28f0fc61d400421136043b55bf03bddcbdb9b8677db133c8bc55d`; evidence seal `9bbc2acc41abad691b036e5e98b7bb24e747d948a11e9337e7af54ac5602b673`) records finding `RP01`: the recovery note used families where the sealed candidate contract uses rows.

The controlling value is exactly:

```text
contracts/e4-01-semantic-freshness-v02.json
SHA-256: 3c91c17dd2d3796aeb6180c838e66a3e24d6e18a43c74034bbd3042104877ed1
JSON Pointer: /capacity/frame_rows_per_surface
Value: 2000
Unit: eligible rows per terminal surface
```

The original recovery preparation remains immutable. This note corrects its unit prospectively; it does not amend or approve E4-01 v02.

## Correct unit and denominator

The gate is **at least 2,000 eligible complete in-domain rows on each terminal surface**. Count only row records that satisfy the frozen E3 complete-frame eligibility predicate and have all five registered task targets needed to assemble the frame. Eligibility is a denominator rule; correctness is not part of support counting. The frame-accuracy numerator later counts eligible rows for which all five frozen predictions equal their five labels.

Each semantic family contains four latent row instances per surface. For paired terminal surfaces, those same four latent rows are rendered once on each surface. Therefore:

- Four rows from one family are four row observations for the frame denominator, but they are **one semantic-family resampling unit**, not four independent families.
- If all four rows from a family satisfy the complete-frame eligibility predicate, 500 families would arithmetically supply 2,000 eligible rows on one surface. This is a unit conversion only; **500 is not a selected or approved population count**.
- If fewer than four rows per family qualify, the row-support total must be computed from the exact eligible rows. Do not infer it from the family count alone.
- Paired surfaces share the same family and remain paired in inference. Resampling and uncertainty calculations operate on complete families, carrying every eligible row and both surfaces together.

## Exact successor wording

Replace the recovery-preparation sentence “The complete-frame in-domain pool requires at least 2,000 families per surface” with:

> The complete-frame support gate is at least 2,000 eligible complete `IN_DOMAIN` rows on each terminal surface, exactly as `/capacity/frame_rows_per_surface`. Each semantic family has four row instances per surface; those rows remain clustered within one family and are not four independent semantic families. The support audit counts only rows meeting the frozen complete-frame eligibility predicate. Family-level resampling retains all eligible rows and paired surfaces together.

This correction changes no task, source, floor, split, population count, estimand, or authorization. The v02 contract still requires prospective recovery and a newly reviewed successor before execution.
