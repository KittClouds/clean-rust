# DE-01 Regional Continuation Atlas

This bounded mutation arm tests complete changed-ID receipts against exact recomputation. The score-selection controls repair winner/outsider identities and return exact parity; an incomplete change receipt refuses and requests reconstruction.

| Control | Changed IDs | Repaired IDs | Retained score entries | Result |
|---|---:|---:|---:|---|
| mut-single-winner-v1 | 1 | 3 | 12 | parity=True |
| mut-two-boundary-v1 | 2 | 3 | 12 | parity=True |
| mut-cluster-v1 | 3 | 4 | 16 | parity=True |
| mut-incomplete-receipt-v1 | — | — | — | REFUSED_INCOMPLETE_RECEIPT |

The implementation accounts for affected comparisons using `a(n-k)+b(k-a)` in the admitted fixed-membership model. Three complete small mutations match exact reconstruction; the incomplete receipt refuses. No polygonal region-survival or conservative-shrinking engine was implemented. The continuation-reserve counterexample (a currently redundant constraint that becomes necessary after another constraint is removed), arbitrary changes to query/task, reconstruction of discarded constraints, overlapping generations and full mutation economics remain unavailable.

Therefore this is limited evidence for exact delta repair of score fields, not a regional survival certificate and not a claim that a compressed present-state field supports arbitrary future mutation.
