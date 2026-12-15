# GF-05R exact ranking contract

- Identity universe and query are fixed within one run; candidate insert, update and delete actions are complete, ordered and validated.
- Score is an exact integer dot product. Ranking keys are `(score descending, candidate_id ascending)`; candidate IDs are unique.
- A successful operation returns the exact current `top min(k, active_count)` identities in total-key order. Missing coverage is resolved by a full exact scan or returned as an error.
- `M>=k`. `FixedCapacityRescan` scans and rebases when its bounded frontier overflows. `RisingBoundary` trims only known exact frontier keys and raises the total-key boundary. Both full-rescan when frontier cardinality cannot cover the current answer.
- A current-result certificate does not promise future continuation at lower thresholds. Reacquisition costs are charged each time they occur.
- Workload mutation is not permission mutation. These tests establish no source authority or disclosure rights.

