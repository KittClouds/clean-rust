# HYPOTHESIS-DISPOSITION · FIREFLY XI (`SBP-09`)

| ID | Hypothesis | Disposition | Verified Evidence |
| --- | --- | --- | --- |
| `XI-S1` | Common distinctions | **SUPPORTED (LAYOUT-SCOPED)** | Shared exact factors reduce duplicated fixed-field bytes (`36.67%` Stage C, `39.29%` Stage F vs dup caches) when agreement holds, while `compact_unified` matches the exact same quotient. |
| `XI-S2` | Functional occupancy | **SUPPORTED** | Sparse & orthogonal/factorized representations sustain `K=8` roles (`1.0000` joint) inside `2-4 KiB`, whereas dense superposition collapses as overlap/density grows (`0.0483` at `100%` activity). |
| `XI-S3` | Read/write asymmetry | **SUPPORTED** | `B4` proves read feasibility (`1.0000` at `m/d=2.0, s=0.1`) does NOT guarantee selective write feasibility (`Residual=0.5945, Prot Leak=0.4780` on `m=64, d=32`; `20.0` blowup norm on rare axis). |
| `XI-S4` | Selective organization | **SUPPORTED (PARITY WITH UNIFIED)** | `FSP` passes economy (`-36.67%` / `-39.29%` vs dup) & occupancy (`+0.9517` / `+0.0831` vs superpos) gates while tying `compact_unified` identically (`0.0000` diff; no architectural magic). |
| `XI-S5` | Shared authority | **SUPPORTED** | `Stage D` proves scoped write + monotone version/gen atomic CAS yields `0` known-stale/`0` resurrections/`1.0000` cov vs `4` stale & rollback resurrections without versioning; local safety `!=` global freshness (`D4`). |
| `XI-S6` | Common-mode failure | **SUPPORTED** | `Stage E` verifies `Var[shared] = K^2 p(1-p)` vs `Var[indep] = K p(1-p)` (`12.996` vs `1.692` at `K=8, p=0.3`), `P(all)=p` vs `p^K`, and shows `CRC+monotone` eliminates silent corruption (`0.0000`, `0` stale restorations). |
| `XI-S7` | Substrate integrity | **SUPPORTED** | `FSP` & `compact_unified` sustain `1.0000` joint success and `0.00` protected damage across `T=1..500` (`C4`) and all `3` Stage F workloads (`0` known-stale). |
| `XI-S8` | Shared computational economy | **SUPPORTED** | Billing state + meta + codebooks + ops + scratch disqualifies `R0`/`R1`/`R4`/`R5` at `2 KiB` and shows `checksum_detect_only` (`144 B`) & `FSP` (`544 B` / `1824 B`) retain net all-in savings. |
| `XI-S9` | Spectral reference connection | **QUALIFIED_EXPLORATORY** | `0C` & `F5` fix binary flattening log-rank (`1.0`), verify `H_target <= H_init + H_wire` across uncached/cached triangles over `R`/`F2`, and keep dynamic conflicts as `SPECTRAL_PRICE_NOT_ESTABLISHED`. |
