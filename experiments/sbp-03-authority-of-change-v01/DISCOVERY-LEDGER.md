# Discovery Ledger (`sbp-03-authority-of-change-v01`)

1. **Historical Identity Anchors Require Explicit Retraction & Version Invalidation (`Stage A`):**
   - Separating identity interval vs relation interval vs authority checks (`V06`) cut harmful commits `0.4167 -> 0.0000` (`accuracy 0.5833 -> 1.0000`), while `V05` without anchor revocation turned `04_id_reassignment` into `1.0000` stale corruption.
2. **Pairwise Content/Correlation Discount Bridges Partial & Missing Provenance (`Stage B`):**
   - Pure DAG-lineage deduplication (`E07`) broke down (`0.8333 -> 0.5833` acc) under partial/forged provenance (`B/C`), whereas combining public provenance dedup with pairwise correlation discounting (`E09_calibrated_chain`) retained `1.0000` accuracy / `0.0000` harm across `A/B/C`, neither swallowing aliases (`05`) nor suppressing genuine multi-claim sources (`06`).
3. **Functional Joint Conjunction vs Physical Modularity (`Stage C`):**
   - Accounting for `I`, `V`, AND `F` jointly (`C5_unified_calibrated` bilinear or `C8_indep_IVF`) is indispensable to eliminate blind-feasibility harm (`IVF_3: 1.0000 -> 0.0000`), while a unified calibrated policy on identical features matched `C8` (`0.0000` harm, `+0.2167/+0.1833` utility) with superior probability calibration (`Brier 0.0058` vs `0.0465`).
4. **Atomic Version-Precondition Commit Closes Pre-Commit `TOCTOU` Races (`Stage C5`):**
   - Read-only `Proposal` checks caught `100%` (`1.0000`) of intervening supersessions, retractions, anchor reassignments, conflicts, and feasibility drops across `600` trials with `0.0000` stale mutation.
5. **Supersession Integrity Demands Monotonic Watermarks + Tombstones & Hits `2^N` Bound (`Stage D`):**
   - Eviction flush alone (`S3`, `376 B`) fails delayed-packet & post-retraction hazards (`1.0000` stale); `S5_wb_tombstone_unknown` (`628 B`, `+252 B`) achieved `0.0000` stale return across eviction, delayed packets, retraction, historical reads, and same-value `v4` reissue. Under metadata starvation (`< N` bits), sound policies degrade linearly (`coverage = cap / N`) to avoid stale resurrection.
