# Information Irreversibility Report (`SBP-05 Stage B`)

- **Collapsed Nonempty States (`m=4`):** `15` (`2^4 - 1`).
- Expanding a marked `group_OR` slot to exact slots (`op1_groupOR_to_exact_conservative`) MUST block all `m` slots in the group (`mean_excess_blocked_slots = 3.5000`), preserving `D_old <= D_new`.
- Attempting optimistic un-blocking (`op1b_groupOR_to_exact_UNSOUND_optimistic`) immediately violates soundness (`4/256` valid).
- Sparse overflow and Bloom saturation are similarly irreversible: truncating overflow (`op6b`) fails safety unless conservative backing/group bits inherit the overflow marker.
