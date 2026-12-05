# IG-01R Access Decomposition Atlas V01

One-pass Phase B: eight arms, 944 calls. Per-query output stores digests and result identifiers/scores, not query text.

| Population | Layout | Queries | Spans | Occurrences | Bytes counter | Directory steps |
|---|---|---:|---:|---:|---:|---:|
| LONGPROSE_DEV_V01 | IDX-R0 | 36 | 3923 | 21288 | 170304 | 33355 |
| LONGPROSE_DEV_V01 | IDX-P0 | 36 | 3923 | 21288 | 170304 | 33355 |
| LONGPROSE_DEV_V01 | IDX-P1 | 36 | 3923 | 21288 | 59560 | 33355 |
| LONGPROSE_DEV_V01 | IDX-P2 | 36 | 3923 | 21288 | 59560 | 314562 |
| SCALE_100000_mixed_G8_seed102 | IDX-R0 | 200 | 21316 | 35619 | 284952 | 127896 |
| SCALE_100000_mixed_G8_seed102 | IDX-P0 | 200 | 21316 | 35619 | 284952 | 127896 |
| SCALE_100000_mixed_G8_seed102 | IDX-P1 | 200 | 21316 | 35619 | 102519 | 127896 |
| SCALE_100000_mixed_G8_seed102 | IDX-P2 | 200 | 21316 | 35619 | 102519 | 400589 |

Counter meanings differ: R0/P0/P1 directory_steps are binary-search probes; P2 counts stream headers walked. R0/P0 bytes count 8-byte pool reads; P1/P2 bytes count encoded span bytes. Do not compare these as equivalent work.

Saved diagnostic-only p50 values (type-7 interpolation): LONGPROSE R0 115.450, P0 98.150, P1 97.950, P2 157.900 microseconds; SCALE R0 5321.000, P0 4529.700, P1 3889.850, P2 5447.450 microseconds. One instrumented pass is not clean performance evidence.

Unavailable: per-request namespace/document/term keys, repeated-key counts, per-stream query traces, header bytes, descriptor allocations/capacity, separate eligibility/scoring/scratch counters. Redundancy replay and causal decomposition are unsupported.
