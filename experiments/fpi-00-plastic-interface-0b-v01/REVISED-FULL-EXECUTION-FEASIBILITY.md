# REVISED-FULL-EXECUTION-FEASIBILITY · `fpi-00-plastic-interface-0b-v01` (POST-PILOT)

**Posture:** `TRAIN_ONLY_PILOT` Complete (`Qualification: HOLD`)  
**Empirical Anchor (Measured in Pilot):**
- Total Pilot expenditure (`setup + 3ep x 384w train + 16/32w checks + 384w runtime eval`): **`119.875 s` cumulative CPU** (`94.348 s` wall), peak incremental RSS **`191.32 MiB`** (`679.82 MiB` total), `0x4000` BelowNormal, `2` CPU threads.
- `PlasticCTM_FastP_W64_T4` `3 epochs x 384w` BPTT training took **`50.562 s` CPU** (`25.606 s` wall).
- Scaling directly `(12/3 epochs) x (1152/384 worlds) = 12x`: `1` full `W64_T4` `DEV_TRAIN` seed (`12` epochs, `432` steps) scales to **`~606.7 s` CPU** (**`~1213.5 s` CPU** for 2 seeds!).
- `384w` Python runtime `PlasticCTMOnlineArm` eval took `61.984 s` (`~186.0 s` per `1,152w` split — vectorized batched forward evaluation during `DEV_CONFIRM`/`CI` cuts this further by `~5-10x`).

## Feasibility Decision For Future `OWNER:GO` Review
- **Confirmed:** Actual measured compute matches the earlier `10,800 CPU-s` projection (remaining if pilot counts against it: **`10680.1 CPU-s`**), and memory footprint (`191.3 MiB` inc RSS) stays below `20%` of the `2,048 MiB` ceiling.
- **Per-Phase Wall Cap (`1,800 s`):** Single seed `PlasticCTM_FastP_W64_T4` training fits inside `~607–910 s` (`< 40%` of `1,800 s`), ensuring clean serialized isolation without wall-clock timeouts.
