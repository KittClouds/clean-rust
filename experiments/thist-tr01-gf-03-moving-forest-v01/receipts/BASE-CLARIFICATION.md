# Base clarification · thist-tr01-gf03-snapshot-2026-12-13

This file corrects one sentence of `receipts/ISOLATION-AND-BASE-RECEIPT.md`. That receipt is registered in the Library closeout record by its SHA-256, so it is not edited.

**Correction.** The receipt says the scientific base `f307b8d4e780568a1b9c48a97723da12ff8633cf` is the checkout HEAD with no commit since. That is wrong.

**Facts (checked with git):**
- `f307b8d4` (committed 2026-12-13 03:42:29 -0500) is an ancestor of the checkout's current HEAD on `lab-snapshot-2026-12-06`.
- Two later commits on that branch are not in this campaign's lineage: `533969d4` (GR-04 terminal Q001 receipts) and `39a3b55f` (GR-04 Workbench registration of Q001).
- The GF03 branch `thist-tr01-gf03-snapshot-2026-12-13` starts at `f307b8d4`, the same base used for the GF02 snapshot. It does not include the two GR-04 commits, and it does not modify them.

**Consequence.** The GF03 scientific commit and the receipts commits contain only `experiments/thist-tr01-gf-03-moving-forest-v01/` paths, verified against the base. Nothing outside the campaign is changed by this branch.
