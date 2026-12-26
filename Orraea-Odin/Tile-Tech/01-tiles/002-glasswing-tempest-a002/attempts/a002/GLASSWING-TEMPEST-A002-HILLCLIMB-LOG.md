# `glasswing-tempest-a002` — Hillclimb Log (`iter1` – `iter13`)

- **Tag:** `Tempest` · **Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `a002`
- **All 12 intermediate CSVs (`results_v5_iter1.csv` – `results_v5_iter12.csv`) and final `GLASSWING-TEMPEST-A002-V5.csv` (`iter13`) are archived verbatim in `attempts/a002/`.**
- Every rung is labeled honestly as **ADOPTED**, **PARKED**, or **REJECTED/REVERTED**.

## Summary Trajectory (`iter1` → `iter13`, Fresh Seeds `701..732`)

| Iter | CSV SHA-256 (prefix) | Abrupt (`det/lat`) | Gradual `os` / `sg` (`det, l256, fl`) | `dual` (`368`) | `joint` (`l256/t3`) | `unbal` (`l256/t3`) | `paired` (`l256/t3`) | `newSk` (`l256/t3`) | `pure3x` (`l256/t3`) | `V5-5` (`l256/st`) | Status & Key Change |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `iter01` | `17a1628ac227` | `0/99999` | `32,7900` / `0,5980,838` | `364` | `6000/32` | `5974/32` | `2502/32` | `5990/32` | `5172/32` | `5448/32` | **SUPERSEDED** — `mom_flat` used impossible `mx1*10 < 20*samples`; `flush_period=128` looped (`838` flushes); raw `abs_mag` dipped `364/368`. |
| `iter02` | `7645c359381f` | `9/322` | `25,8887` / `25,7732,23` | **`367`** | `9164/4` | `8489/6` | `6586/31` | `8153/4` | `7092/95` | `7442/32` | **ADOPTED (`GW2-G2`!)** — Width-normalized `(abs_mag^2)/(ku*kv*kw)` + `n_seeds=24` hit `367/368` (`decoy=32/32`); gated CUSUM behind `views_ready`; deferred flush until `age>=512`. |
| `iter03` | `e01598614eae` | `9/322` | `25,8896` / `25,8451,21` | `367` | `9542/4` | `9512/6` | `4746/44` | `8505/4` | `6839/97` | `8466/16` | **ADOPTED** — Restored `sum32/recent[32]` ring; added Top-20 `|C2|` energy check (still passed total `samples` instead of `pair_samples`); independent per-bit `bit_r64` flush in `V5-5` halved stalls `32->16`. |
| `iter04` | `820b06da20f2` | `22/1495` | `28,9111` / `28,7124,69` | `367` | `7387/25` | `7087/21` | `4575/1` | `7015/25` | `5182/64` | **`9999/0`** | **ADOPTED (`V5-5` + `harvest`!)** — Guarded `settle_observe` behind `all_settled` + `|t3_cal|<40` flush in `V5-5` → **`99.99%, 0 stalls`!** Frequency-voted top-12 `gw_tw5_harvest_t3_bank` → exact `A=12, B=12` (`t3_trig=64`). Unbounded `do_flush` (`69` flushes) & per-tick `mom_flat` hurt 2-XOR. |
| `iter05` | `4bea1ff32bee` | `21/2409` | `31,8718` / `31,8765,1` | `367` | `8233/22` | `8572/16` | `8667/2` | `8170/22` | `7801/64` | `9999/0` | **ADOPTED** — Reset `flush_cnt` in `gw_settle_enter`, bounded `do_flush` to `ramp_age<=1280` & `sum64>192`, protected `bank_n>=18 && mom_flat`, widened `seal_sum64=128`. Still tested `mom_flat` every tick `pair_samples>=200`. |
| `iter06` | `addf19c00da5` | `28/3132` | `32,6125` / `32,8725,0` | `367` | `9110/3` | `9114/1` | `9141/0` | `9339/3` | `9420/63` | `9999/0` | **PARTIAL** — Single-point `age==512` `mom_flat` + `filled==8` `fb` early-exit + `ramp_age>=1152` escape hatch jumped `pure3xor_gates` to `94.20%` and `GR det` to `32/32`, but dropping `fb_ctx<0` + `warmup=16` caused premature `fb` alarms (`relock=58`, `oneshot=61.25%`). |
| `iter07` | `4eb8a35e357b` | `27/2785` | `31,8897` / `31,8692,0` | `367` | `8861/0` | `8941/0` | `8269/0` | `8834/0` | `9310/64` | `9999/0` | **ADOPTED (`t3_trig=0`!)** — Restored `fb_ctx<0` (`warmup=32`) and tightened `mom_flat` to `1650/512` → **`t3_trig=0, 0, 0, 0`** on all 2-XOR regimes, `64/64` (`768` feats) on `pure3xor_gates`! |
| `iter08` | `386bef6902f1` | `12/5608` | `32,8153` / `32,7679,17` | `367` | `9055/0` | `8558/1` | `4484/0` | `7671/0` | **`9933/64`** | `9999/0` | **REJECTED/REVERTED** — Blocking `age>=1024 && fb_ctx>=0` froze incomplete `P0(A)` banks (`abrupt=12/32`, `paired=44.84%`), even though `pure3xor_gates` peaked at **`99.33%`** (`shifts=64/64`). |
| `iter09` | `7c0b43b2741d` | `9/322` | `26,9028` / `26,8932,0` | `367` | `9554/0` | `9366/0` | `9303/0` | `8996/0` | `8603/63` | `9999/0` | **ADOPTED** — Restored `a001` exact `gw_tw_grow` + `64t` `fb` core (`48t` on `bn>=18` only); `6/6` sampled `pairedEven` seeds hit `100.00%`; `diff_701` caught `age==2048` wiping `vn=0/0` at `t=2047` + unzeroed `sum32` in `gw_tw5_restart`. |
| `iter10` | `14458e9a5f82` | `28/350` | `26,8735` / `26,8496,5` | `367` | **`9754/0`** | `9423/0` | **`9444/0`** | `9004/0` | `9513/63` | `9999/0` | **ADOPTED** — Zeroed `sum32/recent/rpos` in `gw_tw5_restart`; `early_ok` restricted to `bn>=18`; `locked_ok` guard at `age==2048` (`lt>=32`) jumped `abrupt` `9->28/32 @ 3.50t` and `paired` `93.03->94.44%`. |
| `iter11` | `c3822cf360a8` | **`30/390`** | `26,8735` / `26,8474,26` | `367` | `9344/0` | `8522/0` | `5984/0` | `8375/0` | `9114/63` | `9999/0` | **PARTIAL** — Removed `lt>=32` from `locked_ok` → **`abrupt=30/32 @ 3.90t`** (`<=4.0t`!). Removing `views_settled` from `do_flush` in `[768..1024]` caused `26` false mid-fallback flushes (`paired=59.84%`). |
| `iter12` | `d1e1276b639d` | `30/390` | `26,8735` / `26,8474,20` | `367` | `9736/0` | `9225/0` | `6030/0` | `8457/0` | `9497/63` | `9999/0` | **REJECTED (flush)** — Even requiring `views_settled && sum64>320`, `do_flush` still fired `20` times on `GR` (`84.74% < oneshot 87.35%`) and damaged `pairedEven` (`60.30%`). |
| **`iter13` (final)** | **`1eb1b706c1d0`** | **`30/390`** | `26,8735` / `26,8306,0` | **`367`** | `9505/0` | **`9550/0`** | `8216/0` | `9089/0` | **`9525/63`** | **`9999/0`** | **FROZEN FINAL** — Ablated destructive mid-episode `do_flush` from `gw_tw5_step` (retaining `gw_settle_observe` flush API); beats `a001` on `pure3xor_gates` (`+45.18 pp`) and `unbalanced` (`+0.07 pp`) with `t3_trig=0` on all 2-XOR regimes, `abrupt=30/32 @ 3.90t`, `V5-5=99.99%`. |

## Optional Stretch Shots

| Stretch Shot | Result | Status |
| --- | --- | --- |
| **Two-Speed Integer CUSUM** (`fast 1024/4096` + `slow 384/7168`) | `0/300` FA across `1.5M` stationary ticks; `32/32` mild `20%` ramp; `30/32 @ 3.90t` abrupt swap in `TinyWingV5` | **ADOPTED** |
| **Residual-`M1` Weak-Bit Booster** (`SupportLut6`) | `skew_42111` support recovery: `23/32 (98.20%)` → **`31/32 (99.96%)`** (`+8` exact supports, `+1.76 pp`) | **ADOPTED** |
| **Unified `MetaWingV5` (`32 × 37,888` ticks)** | `paired_1401_1432`: `V4` `tail512=99.66%, cost=18906, alarms=255` vs `V5` `tail512=99.32%, cost=19235, alarms=254` (`fresh_701_732`: `99.30%, cost=19235, alarms=254`) | **PARKED** (does not beat `V4`) |

## Archived CSV Manifest (Exact Bytes & SHA-256)

| File | Bytes | SHA-256 |
| --- | --- | --- |
| `results_v5_iter1.csv` | `5985` | `17a1628ac22715e5d2fd96a57d4e95f10bbf9cb7eb8033812c151b0a0f66890d` |
| `results_v5_iter2.csv` | `5986` | `7645c359381f31a9fb6e233995e27df91a4efe8ff189f267af64f67e449500ef` |
| `results_v5_iter3.csv` | `5985` | `e01598614eae2af831ad29b93fb393c4410da82aabd0c93d3c55d238228fdeea` |
| `results_v5_iter4.csv` | `5991` | `820b06da20f2adabc0199468c4d282ce310e35dbe828935784b33db5e5b2bd24` |
| `results_v5_iter5.csv` | `5996` | `4bea1ff32bee6f9f3b831c917a2812a5e91e38fd86c8aba83454f0c1c58296f0` |
| `results_v5_iter6.csv` | `5990` | `addf19c00da518137644e7bff4a65aec8ba4ad7d1c45704d2686f861a561c5d6` |
| `results_v5_iter7.csv` | `5986` | `4eb8a35e357b3c9a632a59636a591149dddeb26197232fb38f607da64e225e98` |
| `results_v5_iter8.csv` | `5984` | `386bef6902f19f7315d8ffdc3f32ad64cd4c3dddf0db9e5463068bfbc6e7459c` |
| `results_v5_iter9.csv` | `5980` | `7c0b43b2741d691d42d2f460d2eb1b2224e264278ef92f1940874948c9efe898` |
| `results_v5_iter10.csv` | `5981` | `14458e9a5f82945354441d11d3823131b3636c7495ae01739472128f204a517a` |
| `results_v5_iter11.csv` | `5985` | `c3822cf360a8ac7b2b3cc2522c27a9bdebdc18e16f61856979d8168adf1fafaa` |
| `results_v5_iter12.csv` | `5986` | `d1e1276b639d15a8422dd26eb2965c4f85ebedf68813ba795a4051753e0c2a63` |
| `GLASSWING-TEMPEST-A002-V5.csv` (`iter13`) | `5985` | `1eb1b706c1d0cf2a5b58777c4c4cea15058acb69a9afcc101be465b737f7821a` |
