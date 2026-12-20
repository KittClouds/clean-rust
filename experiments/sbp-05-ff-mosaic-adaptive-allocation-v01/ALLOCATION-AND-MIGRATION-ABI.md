# Allocation & Migration ABI (`SBP-05`)

## 1. Frozen 8-Mode Finite Configuration Bank (`C2`, Deployed in `Stage C`)
Every deployable mode declares **all** resident arrays, dtypes, metadata, controller reserves, and temporary peak scratch honestly (`Zero` uncharged shadow structures):
- `CFG_0_NOOP_FALLBACK` (`64 B` meta only): Emergency zero-content safe fallback (`returns UNKNOWN`).
- `CFG_1_LOWRANK_INT8` (`800–960 B` persistent, `1,056–1,216 B` peak): Quantized int8 rank-8 dense (`no authority overhead`, fits tight `2,048 B` shrink!).
- `CFG_2_DENSE_DELTA` (`1,424 B` persistent, `1,680 B` peak): `16x16 fp32` matrix + quantized `400 B` codebook.
- `CFG_3_SPARSE_LRU_GROUP_OR` (`<= 2,048 B` / `4,096 B` / `8,192 B`): Bounded LRU sparse slots + `GroupOR` compressed invalidation bits (`Stage A/B` gated!).
- `CFG_4_SPARSE_LFU_GROUP_OR` (`<= B`): LFU frequency sparse retention + `GroupOR` (`Zipf`-specialized).
- `CFG_5_HYBRID_25_75_WT` (`<= B`): `25%` cache + dense base + version-aware `616 B` write-through/watermark migration contract (`Stage B` gated).
- `CFG_6_HYBRID_50_50_FULL` (`<= B`, `B >= 4,096 B`): `50%` cache + dense + `M6` quality-checked identity-epoch migration (`652 B` contract).
- `CFG_7_DENSE_DUAL_GROUP_OR` (`2,704–3,376 B` persistent, `6,800–7,472 B` peak): Exact regularized dual solver — **EXCLUDED whenever `peak_cap == B` (`1x`) at `<= 4,096 B`**, admissible ONLY when `peak_cap >= 2x B` (`>= 4,096 B`)!

## 2. Allocation Proposal Interface (`C4`)
Every switching decision emits a read-only `AllocationProposal` (`src_mode`, `dst_mode`, `observable_evidence`, `est_benefit_g`, `est_migration_cost_C`, `est_horizon_H`, `est_uncertainty`, `persistent_req`, `peak_req`, `irrecoverable_losses`, `authority_ok`, `rollback_plan`, `decision_outcome`, `reason_code`), charging controller state bytes (`controller_bytes`) symmetrically inside the persistent cap `B`!
