# RESULTS · `ophidian-articulus-v-a002` (RECONCILIATIO)

- **Principal Disposition:** **`COMPLETE__RECONCILIATION_READY_FOR_SCIENTIFIC_REVIEW`**
- **Authority:** `proposed` · **Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`
- **Binary:** `ophidian_articulus_v_a002.exe` (`551,424` B, SHA-256 `c1749ff8c46017a5...`)
- **Hygiene:** `float_hits=0 do_hits=0 div_hits=0 mod_hits=0` · `odin test`: **5/5 PASS** (0 leaks) · `cbwa-v2`: `196 B`, `ok=true`
- **Determinism:** Dev pass `run1 == run2` (`4d107e2be4035f27`); `H8R` pass verifying via `h8r_run1 == h8r_run2` (`7eaf0816420d3487`).
- **Real ticks executed (dev pass):** `R1` `788,529,152` ticks (`130.2M/s`) + `N1 LIVE` `394,264,576` ticks (`5.4M live-ticks/s`, `8.7M pkts/s`, `321,915,698` real WALSH ops, `383,640,742` real CAP ops).

## Core Verdict Across Primary Contrasts

| Contrast | Question | Reconciled `N1` Result | Verdict |
| --- | --- | --- | --- |
| `V6 vs V5*` (`tau=256`) | Acquisition vs optimized static? | `E2`: **`-3,737.31`** (`d=-0.372`); `E7`: `+1,886`; `H8R`: **`+2,165`** | Mixed (loses `E0..E6`, wins `E7`/`H8R`) |
| `V6 vs V1` | Acquisition vs periodic rate? | `E2`: **`+7,581.96`** (`d=+0.800`); `H8R`: **`+7,833`** | **V6 wins net** (slower `H5` `Ta_rmst`) |
| `V6 vs V3/V4` | Viscosity vs reconciled UCB? | `E2`: **`-13,269` / `-16,623`** (`d=-1.829`); `H8R`: **`-8,384` vs `V4`** | **V4 wins net**; `V6` wins `H5` bloom discovery |
| `V6 vs V8_DISC_UCB` | Viscosity vs discounted UCB? | `E2`: **`+13,534.01`** (`d=+1.700`); `H8R`: **`+13,215`** | **V6 wins** (`V8` over-probes) |
| `R1 vs N1` | Reduced vs live anatomy? | `E2` `V6`: **`-6,176.96`** (`d=-0.683`); `H7` `V3`: **`+59,026`** | **Numerical & ordinal diverge; mechanisms survive** |
| `T2 vs T3` | Viscosity vs utility transplant? | `T2`: `T_probe=1.113`, `T_net=0.468`; **`T3`: `0.0000`** | **Causal dissociation CONFIRMED in live organs** |
| `S3 vs S0` | Schedule mediation? | `S3 == S0` (`361,114` `H5`, `340,149` `H7`) | **100% schedule-mediated** |
| `D_DISC` shuffle | Rel-specific viscosity? | `unshuf=163,232` vs `shuf=163,247` (`+15`) | **NOT supported** (global scalar suffices) |

See dedicated reports: `PREDECESSOR-RECONCILIATION.md`, `CORRESPONDENCE-RESULTS.md`, `MATCHED-SCHEDULE-RESULTS.md`, `TRANSPLANTATION-RESULTS.md`, `RANDOMIZED-SEASONS-RESULTS.md`, `TRANSFER-RESULTS.md`, `ABLATION-RESULTS.md`, `NEGATIVE-RESULTS.md`, `PERFORMANCE-REPORT.md`.
