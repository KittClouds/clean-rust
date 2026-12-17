# R04-E · Mutation, revision safety and lifecycle cost

Campaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · qualification: HOLD · review: AI only

Evidence: `results/r04e.json`, controls c22-c23. Regenerate with `scripts/build_deliverables.py`.

## One edge at a time

100 random 64-node DAGs. Insertion `u → v` adds exactly `Pred*(u) × Succ*(v)`: 0 mismatches over 1855 new relations.
53 insertions invalidated the linear extension used as a negative filter; keeping it would have produced 446 false "does not reach".
Deletions left 525 cached "reaches" wrong.

## When a cached observation may still be used

| history | rule | served from cache | wrong answers served |
|---|---|---|---|
| mostly_inserts | no_guard | 100.0% | 160280 |
| mostly_inserts | global_revision | 0.0% | 0 |
| mostly_inserts | per_source | 25.7% | 0 |
| mostly_inserts | per_source_and_polarity | 26.9% | 0 |
| balanced | no_guard | 100.0% | 84150 |
| balanced | global_revision | 0.0% | 0 |
| balanced | per_source | 31.4% | 0 |
| balanced | per_source_and_polarity | 36.4% | 0 |
| mostly_deletes | no_guard | 100.0% | 31969 |
| mostly_deletes | global_revision | 0.0% | 0 |
| mostly_deletes | per_source | 37.5% | 0 |
| mostly_deletes | per_source_and_polarity | 53.7% | 0 |

A cached "yes" survives insertions and a cached "no" survives deletions. Stamping each source with the last insertion and the last deletion that could affect it
serves the most answers and served no wrong one. A single global revision is safe and nearly useless.

## Maintaining chain thresholds incrementally

| population | n | mutations | wrong answers | invalid covers | rows written per mutation | chains: start | after maintenance | fresh cover |
|---|---|---|---|---|---|---|---|---|
| random | 256 | 400 | 0 | 0 | 31 | 78 | 124 | 47 |
| narrow | 256 | 400 | 0 | 0 | 63 | 12 | 114 | 58 |
| layered | 256 | 400 | 0 | 0 | 44 | 73 | 143 | 71 |
| planted | 256 | 400 | 0 | 0 | 101 | 35 | 59 | 11 |

Incremental chain indexes are prior work (Pass II cites one from SEA 2025); this is a simple version without chain merging and was not compared with it.
It stays exact. It does **not** stay small: a deletion splits a chain and nothing merges chains back, so width drifts to several times a fresh cover. Periodic re-covering is required.

## Lifecycle cost

Same mutation sequence for every strategy; microseconds per mutation. "Queries to repay" is how many queries per mutation make maintenance cheaper than traversing every time.

| population | n | incremental chains | incremental closure | rebuild chains | rebuild intervals | traversal µs/query | queries to repay (chains / closure) |
|---|---|---|---|---|---|---|---|
| narrow | 2048 | 155 | 83 | 881 | 1197 | 8.1 | 19 / 10 |
| narrow | 8192 | 658 | 842 | 3598 | 4929 | 40.1 | 16 / 21 |
| planted | 2048 | 198 | 120 | 3292 | 6155 | 11.0 | 18 / 11 |
| planted | 8192 | 1819 | 1195 | 34798 | 68361 | 78.0 | 23 / 15 |
| layered | 2048 | 512 | 116 | 3695 | 3472 | 6.7 | 76 / 17 |
| layered | 8192 | 7737 | 1212 | 45488 | 16470 | 47.1 | 164 / 26 |

At these sizes **maintaining the plain closure is usually as fast as or faster than maintaining chains**. Chains win where the order is narrow and large, mainly on memory.
Timings are single runs on a shared workstation.
