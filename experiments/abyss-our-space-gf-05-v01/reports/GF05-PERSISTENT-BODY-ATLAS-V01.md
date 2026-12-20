# GF-05 Persistent Body Atlas v01

V03 storage experiment: 18 cells across DEV, SELECT, STRESS; 4,096, 16,384 and 65,536-byte pages; natural and shuffled update layouts. Each cell performs 16 generations and 256 updates. All three bodies produced identical final SHA-256 values in all cells (zero mismatches).

For 4 KiB pages, median full/COW modeled retained payload by role:

| Role | Full payload | Vec COW payload | Single-run median full / Vec COW |
|---|---:|---:|---:|
| DEV | 2,228,224 B | 1,011,712 B | 1,015,150 / 286,300 ns |
| SELECT | 8,912,896 B | 1,527,808 B | 3,003,950 / 322,000 ns |
| STRESS | 17,825,792 B | 2,068,480 B | 3,090,700 / 464,950 ns |

Across roles, Vec COW often reduces modeled payload and run time at 4 KiB and 16 KiB. At 64 KiB, DEV COW retains the full modeled payload and is slower; SELECT and STRESS COW are also slower than full-copy medians. Tree COW is workload dependent and adds a larger index lower bound than Vec COW.

The payload and logical-read fields are architecture accounting, not actual filesystem writes. Index numbers are lower bounds; allocator, manifest and metadata overhead is additional. Physical I/O, true cold cache, peak private memory, durability and long retention were not measured. Do not generalize from one host run.
