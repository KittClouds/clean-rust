# Authority-Memory Starvation & `2^N` Lower Bound (`D3`)

Enumerated all **`256` (`2^8`)** binary supersession histories over `8` items with current payload evicted and backing `v1` present:

| Retained Meta Slots | Expressible vs Required States | Optimistic Stale Return | Sound Policy Stale Return | Sound Current-v1 Coverage | Sound Unknown Rate |
|---:|---|---:|---:|---:|---:|
| 0 / 8 | 1 vs 256 | 0.5000 | 0.0000 | 0.0000 | 1.0000 |
| 1 / 8 | 2 vs 256 | 0.4375 | 0.0000 | 0.1250 | 0.9375 |
| 2 / 8 | 4 vs 256 | 0.3750 | 0.0000 | 0.2500 | 0.8750 |
| 4 / 8 | 16 vs 256 | 0.2500 | 0.0000 | 0.5000 | 0.7500 |
| 6 / 8 | 64 vs 256 | 0.1250 | 0.0000 | 0.7500 | 0.6250 |
| 8 / 8 | 256 vs 256 | 0.0000 | 0.0000 | 1.0000 | 0.5000 |

**Verified Mathematical Lower Bound:** Any finite-memory system retaining fewer than `N` authority bits (`2^cap < 2^N`) MUST either suffer nonzero stale resurrection (`optimistic: 0.5000` at `cap=0` down to `0.1250` at `cap=6`) OR abstain (`UNKNOWN`, cutting valid `v1` recovery coverage linearly to `cap / N`). Only full `N`-slot authority metadata (`cap = 8`, `256 == 256`) achieves `0.0000` stale return AND `1.0000` coverage!
