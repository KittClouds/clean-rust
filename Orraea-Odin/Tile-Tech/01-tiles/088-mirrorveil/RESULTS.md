# `MIRRORVEIL-A001` — Results (The Babe Ruth Call · Full `2^4 = 16` Factorial Reaction)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `mirrorveil-a001` · Tag: `Tempest`
- **The 4 Live Read-Only Donors (100% untouched, zero reimplementation):**
  - **`A` = `WALSHVEIL` (`067`, `walshveil/src`)** — `wv.holo_frame` / `wv.holo_unpack` exact FWHT demux
  - **`B` = `CAP-FROZEN` (`080`, `cap-frozen/src`)** — `cap_observe_online` / `cap_try_crystallize_step` (`C = F + E`)
  - **`C` = `PRISMATIC` (`066`, `prismatic/src`)** — `pr.observer_init` / `pr.observe` GF(2) contradiction auditor
  - **`D` = `PALINDROMIA` (`060`, `palindromia/src`)** — `128 B` `FEISTEL2X2` reversible shadow custody (`T=16`, `0` history)
- **Build & verification:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `3/3` unit tests in `258.9314ms` (`0` heap allocs, `0` leaks, `0` bad frees).
- **Determinism & oracle:** `run1 == run2` SHA-256 `b9815bb88c91e1f4a1350dc29dcf2c5fda325dfee75d188abc3ea7e1fe8cd83c` (`8,356 B`), `FINAL_RECEIPT_ROOT = 0xf3c6a42240dbf3cf`, `MV_ORACLE_OK=True failed=[]` (`6/6`, exact Python Yates re-verification across all `16 × 3 = 48` terms!).
- **Authority & qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.

## Full `2^4 = 16` Factorial Table (`16` strictly paired seeds · `256` runs)

| Cell (`WCPL`) | `UnNEEx%` | `UnAllEx%` | `UnMAE` | `NE_MAE` | `AvgF` | `PackB` | `Ω` | `Drft` | `PoisQ` | `TampC` | `Rwnd` | `AvalB` | `Stellar` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `0000(none)` | `0.00%` | `0.00%` | `4.157` | `4.001` | `0.00` | `285.7` | `96` | `0` | `0/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| `1000(W)` | `0.00%` | `0.00%` | `4.157` | `4.001` | `0.00` | `320.0` | `96` | `0` | `0/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| `0100(C)` | `0.00%` | `0.00%` | `4.368` | `4.208` | `0.31` | `287.1` | `96` | `0` | `0/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| `1100(WC)` | `51.70%` | `50.00%` | `1.948` | `1.701` | `1.62` | `152.1` | `96` | `0` | `0/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| `0010(P)` | `0.00%` | `0.00%` | `4.166` | `3.998` | `0.00` | `363.3` | `128` | `0` | `96/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| `1010(WP)` | `0.00%` | `0.00%` | `4.166` | `3.998` | `0.00` | `416.0` | `128` | `0` | `96/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| **`0110(CP)`** | **`1.01%`** | **`0.98%`** | **`5.048`** | **`4.893`** | **`1.12`** | `357.9` | `128` | `0` | `96/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| **`1110(WCP)`** | **`93.69%`** | **`90.58%`** | **`0.701`** | **`0.406`** | **`2.00`** | **`63.2`** | `128` | `0` | `96/96` | `0/16` | `0/16` | `0.0` | `0/16 (0.0%)` |
| `0001(L)` | `0.00%` | `0.00%` | `4.157` | `4.001` | `0.00` | `285.7` | `96` | `0` | `0/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| `1001(WL)` | `0.00%` | `0.00%` | `4.157` | `4.001` | `0.00` | `320.0` | `96` | `0` | `0/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| `0101(CL)` | `0.00%` | `0.00%` | `4.368` | `4.208` | `0.31` | `287.1` | `96` | `0` | `0/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| `1101(WCL)` | `51.70%` | `50.00%` | `1.948` | `1.701` | `1.62` | `152.1` | `96` | `0` | `0/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| `0011(PL)` | `0.00%` | `0.00%` | `4.166` | `3.998` | `0.00` | `363.3` | `128` | `0` | `96/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| `1011(WPL)` | `0.00%` | `0.00%` | `4.166` | `3.998` | `0.00` | `416.0` | `128` | `0` | `96/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| `0111(CPL)` | `1.01%` | `0.98%` | `5.048` | `4.893` | `1.12` | `357.9` | `128` | `0` | `96/96` | `16/16` | `16/16` | `126.8` | `0/16 (0.0%)` |
| **`1111(WCPL)`** | **`93.69%`** | **`90.58%`** | **`0.701`** | **`0.406`** | **`2.00`** | **`63.2`** | `128` | `0` | `96/96` | **`16/16`** | **`16/16`** | **`126.8`** | **`8/16 (50.0%)`** |

## Exact `16`-Point Yates / Walsh-Hadamard Factorial Decomposition (`eff / 8`, `MEAN = eff[0] / 16`)

| Term | `UnNEEx_pp` | `UnAllMAE` | `Stellar_pp` |
| --- | ---: | ---: | ---: |
| `MEAN` | `+18.30` | `+3.588` | `+3.12` |
| `A(WALSH)` | `+36.09` | `-1.692` | `+6.25` |
| `B(CAP)` | `+36.59` | `-1.146` | `+6.25` |
| **`AB`** | **`+36.09`** | **`-1.692`** | `+6.25` |
| `C(PRISM)` | `+10.75` | `-0.137` | `+6.25` |
| `AC` | `+10.24` | `-0.481` | `+6.25` |
| `BC` | `+10.75` | `-0.146` | `+6.25` |
| **`ABC`** | **`+10.24`** | **`-0.481`** | `+6.25` |
| `D(PAL)` | `+0.00` | `+0.000` | `+6.25` |
| `AD..ABCD` | `+0.00` | `+0.000` | `+6.25` |

## Surprise Discovery: The Clean-Admission Hallucination Amplifier (`0110(CP)`)
- Giving `PRISMATIC` (clean stream admission + poison quarantine) to `CAP-FROZEN` **without** `WALSHVEIL` interference demux made unseen generalization **strictly WORSE** than doing nothing (`0000: UnMAE = 4.157`, `0100: 4.368`, **`0110(CP): 5.048`, `+0.891` worse!**) — because admitting `128` clean *yet aliased* Walsh frames pushed `CAP-FROZEN` past its `96`-entry birth gate, causing it to confidently crystallize **`1.125` hallucinated rank-1 laws** out of superposition cross-talk!
- Turning on **`WALSHVEIL`** flips the entire phase: **`UnNEEx%` explodes `1.01% → 93.69%`**, **`NE_MAE` drops `12.05×` (`4.893 → 0.406`)**, **`AvgF = 2.00 / 2.00`**, **`PackB` shrinks `6.58×` (`416.0 → 63.25 B`)** vs `1010(WP)`!
