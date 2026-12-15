# ORGANIZATIONAL-MODE-REGISTRY · FIREFLY XII (`SBP-10`)

Retaining `<= 4` genuinely distinct deployable operational modes frozen for principal Stage `D`/`F` adaptive comparisons (redundant FSP/unified duplicates collapsed after XI's exact tie verification):

| Mode ID | Organization $\mathcal{O} = (P, R, G, A, B)$ | Persistent Bytes (`K=4 / K=8`) | Peak Cap (`2x`) | Strengths | Failure / Vulnerability Boundary |
| --- | --- | --- | --- | --- | --- |
| `M0_sparse_exact` | Sparse indexed values+keys, private residuals, versioned CAS | `592 B / 1152 B` | `832 B / 1344 B` | Lowest footprint & fast exact isolation when active sparsity `<= 0.25` | Exceeds sparse slot budget / degrades under dense multi-role updates (`s >= 0.5`) |
| `M1_compact_shared` | Compact shared-private / unified packed `1` common + `K` priv + `(ent,gen,scope)` CAS | `544 B / 1824 B` | `768 B / 2080 B` | Best dense/common economy (`-39.29%` vs dup); `0` known-stale under scoped updates | High blast concentration under shared faults (`Var = K^2 p(1-p)` unless guarded) |
| `M2_grouped_cow` | Partial `k_j=2` grouped replication + copy-on-write overlays + CRC verify | `768 B / 2432 B` | `1088 B / 3072 B` | Halves blast radius variance vs full common; isolates divergent COW overrides cleanly | Higher byte/sync overhead during stationary clean common workloads |
| `M3_isolated_tmr` | Independent private/replicated copies + versioned TMR / monotone ref restore | `1280 B / 3840 B` | `1664 B / 4992 B` | Maximum fault tolerance (`P(all) = p^K` or `~0` with TMR) & zero write cross-talk | Heavy all-in persistent/peak cost; ineligible under tight memory pressure (`<= 1 KiB`) |
