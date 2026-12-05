# REGULATORY-ACTION-CONTRACTS · FIREFLY XII (`SBP-10`)

Fixed organizational action vocabulary permitted to controllers (`DEV`-frozen coefficients; zero online weight/primitive learning):

| Action | State Transformation | Precondition / Viability Guard | Explicit All-In Charge |
| --- | --- | --- | --- |
| `KEEP` | Preserve $\mathcal{O}_t$ unchanged | Always admissible | `0` migration cost |
| `MIGRATE_TO(M_dst)` | Prepare -> Copy/Transform `C(s)` -> Validate -> Commit -> Retire `M_src` | Target invariants preserved (distinctions conserved OR authorized explicit fallback); `peak_temp = src + dst <= budget_peak`; cooldown dwell `>= tau_dwell` | `c_mig = 0.04`, live temporary overlap bytes, `1`-tick warmup/validation latency |
| `SPLIT_GROUP` / `MERGE_GROUP` | Adjust shared dependency group size `k_j` (`8 <-> 4 <-> 2 <-> 1`) | Version & CRC equivalence verified across replicas before commit | `c_mig = 0.03`, replica sync bytes |
| `COORDINATE_SERIAL` | Serialize contending simultaneous role requests via bounded fair token/EDF queue | Deadlock & starvation counter bounded (`max_wait <= W_max`) | `c_coord = 0.005`/step, queue header state |
| `PROBE_EVIDENCE` | Query external permitted public channel for noisy disambiguating signal | `probe_budget_ok == True` (strictly capped queries/episode) | `c_inq = 0.05`/probe, response latency `+1` step |
| `RECOVER_MONOTONE` | Restore corrupted block from CRC+monotone valid canonical snapshot `(gen >= cur_gen)` | Stale replicas explicitly rejected; no silent resurrection | `c_rec = 0.06`, restore check bytes |
| `DEFER_SAFE` | Hold/abort operation cleanly without committing stale, unverified, or infeasible write | Never silently drops valid opportunity count from evaluator denominator | Task omission penalty `+0.25` ONLY if ground truth was actually valid |
