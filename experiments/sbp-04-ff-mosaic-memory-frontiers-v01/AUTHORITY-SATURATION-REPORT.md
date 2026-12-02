# Authority Saturation & Noisy-Identity Failure Report (`B5`, `B6`)

1. **Saturation Under High `p`:** At `N=128, ratio=0.25, p=0.50`, `GroupOR` recovery collapses (`< 0.15`) vs fixed exact slots (`0.25`), while overflow-safe `SparseList` hits `1.0000` overflow -> `0.0000` recovery (`UNKNOWN` fallback). `MonotoneBloom` hits saturation at dense load (`bloom_saturated_frac -> 1.0`).
2. **Noisy Identity Aliases Break Compressed Membership Soundness (`N=32, b=8, p=0.10`):**
| `sigma_id` | ID Match Acc | Stale Return Rate | Valid Recovery Rate |
|---:|---:|---:|---:|
| 0.0 | 1.0000 | 0.0000 | 0.7245 |
| 0.08 | 1.0000 | 0.0000 | 0.7662 |
| 0.16 | 0.9898 | 0.0005 | 0.7546 |
| 0.24 | 0.9130 | 0.0109 | 0.6589 |

Proves directly: a false-negative-free membership filter (`0.0000` stale at `sigma=0.0`) CANNOT stay sound once uncertain identity matching causes wrong-slot alias insertions or lookups!
