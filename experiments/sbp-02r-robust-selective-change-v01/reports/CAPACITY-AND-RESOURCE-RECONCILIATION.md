# Capacity & Full-Byte Resource Reconciliation (`A2`)

## 1. Resolution of `1,024 B` Sparse `0.3500` vs `6/20 = 0.3000`
SBP-02 (`exp01_worlds_cd.py` lines 420-423) decoded missing/evicted sparse items to `np.zeros(16)`, yielding `cb @ np.zeros(16) == 0` for all 20 codebook rows. `np.argmax(zeros)` deterministically returned index `0`, giving a spurious `+1/20 = +0.0500` free hit (`6/20 = 0.3000 -> 0.3500`) whenever item `t == 0` had been evicted. Additionally, SBP-02 charged `hybrid_cache_plus_dense` (`16x16` float32 M = 1024 B + 3 cache slots = 480 B => 1,504 B algorithm-managed) into the `1,024 B` bin by checking `(b_bytes - 512) // 160` while keeping `M_h` at full `16x16` (1,024 B), exceeding its nominal 1,024 B cap by 480 B; AND the `8,192 B` preregistered budget row was omitted.

## 2. Complete Budget Sweep (`1,024 / 2,048 / 4,096 / 8,192 B`, 5 fresh seeds x 24 episodes = 120 episodes)
All arms share `shared_codebook_bytes = 1280 B` (`20 x 16 x float32`), which must be budgeted on top of algorithm-managed memory when total footprint is compared!

| Nominal Budget | Sparse Max Slots | Bugged Sparse (`argmax(0)`) | Repaired Sparse (Abstain `unknown`) | Unknown Rate | Dense `G02` (`1024 B` `M`) | Dense Dual (`G04` + `K_est` `2304 B`) | SBP-02 Hybrid (`M` + cache actual bytes) |
|---|---:|---:|---:|---:|---:|---:|---|
| 1024 B | 6 | 0.3500 | 0.3000 | 0.6971 | 0.6529 | 0.9996 | 0.7729 (1504 B used) |
| 2048 B | 12 | 0.6500 | 0.6000 | 0.3971 | 0.6613 | 0.9983 | 0.7937 (1664 B used) |
| 4096 B | 25 | 1.0000 | 1.0000 | 0.0000 | 0.6604 | 0.9996 | 0.7983 (1664 B used) |
| 8192 B | 51 | 1.0000 | 1.0000 | 0.0000 | 0.6704 | 0.9992 | 0.8100 (1664 B used) |

## 3. Fairness Audit Findings
- **True Static Capacity Ceiling (`1,024 B`):** With tied `argmax(zeros)` removed, `sparse_LRU` retains `min(slots, 20) / 20`: `0.3000` (`6/20` at `1024 B`), `0.6000` (`12/20` at `2048 B`), and `1.0000` (`20/20` at `4096 B` & `8192 B`).
- **Over-Budget Bug on Hybrid (`1,024 B` bin):** SBP-02's `hybrid_cache_plus_dense` used `1,504 B` algorithm-managed bytes (`1024 B` full `16x16` matrix + `3 x 160 B` cache slots) while claiming a `1,024 B` budget bucket, and failed to include `codebook_bytes` (`1,280 B`) in its budget ceiling.
- **Implication (`C2-04` / `H06R`):** Fair matched-byte crossover at `1,024 B` (if total algorithm-managed `<= 1,024 B`) compresses dense `M` to `16 x 8` (`512 B`) + `3` cache slots (`480 B`) = `992 B` OR keeps dense `16x16` (`1024 B`) alone vs sparse `6` slots (`960 B`) — blocked from claiming SBP-02's `1024 B` `hybrid` win without exact matched byte budget!
