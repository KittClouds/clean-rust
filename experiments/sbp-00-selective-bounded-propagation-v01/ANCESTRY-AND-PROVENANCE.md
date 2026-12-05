# ANCESTRY AND PROVENANCE · `SBP-00`

**Originating Observations (Consulted Read-Only Without Active Code Contact):**
1. **CLAUDIA-GF (`CHECKPOINT-HANDOFF-20261201.md` via user brief / `art_2e04f7d54c926c25`):**
   - `RGCNv2 -> RGCNv3`: `DEV_EXTRAP_SIZE` collapse (`0.5430 -> 1.0000`) tied to leaky `sigmoid` reductions diluting `REACHABLE` paths vs sparse clamped normalization + max aggregation + bounded attention.
   - `TPv2 -> TPv3`: `d=6 / R=7..8` decay (`0.9609 -> 0.8906 -> 1.0000`) tied to `1x`-logit gate leakage + cumulative Frobenius `cap_total=3.07` compression vs sharper gates, higher caps, multi-scale saturation, and conditioning.
2. **Frozen Fabrique (`FF-LFM3-04` `art_3eb9790f7aa6889c` & `FF-LFM3-05` `art_b2f3612d38ac7a84`):**
   - Mixed subject+object overlap collapsed global linear/MLP heads (`53.3% -> 33.3%` at `K=8`); factorized candidate arbitration + decoupled completeness restored `92.8%` (`53/60` families).
3. **NEON (`art_106b4ec08c9c7dcc`):**
   - `ND-S02D3V2-01`: eliminating truncation (`384 -> 1024` tokens) kept document mean-pooling diluted (`42.5% -> 45.0%`) when `~25` target tokens sat inside `~480` preamble tokens.
4. **FAS (`art_de8d32954c85284b`):**
   - `S07`: High L2 vector reconstruction (`R^2 ≈ 0.972`) still failed observer behavioral decision fidelity; `S05–S11` showed observer compatibility depends jointly on representation and readout.

**Strict Isolation Statement:** Zero active CLAUDIA-GF files, checkpoints, caches, logs, or CUDA devices were accessed, modified, or imported during `SBP-00`.
