# Project ÆON · `AEON-FORGE-a002` — *The Algebra of Search & The Inner Web*

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` / `aeon-forge-a002` (revision `01`)
- **Authority / Qualification:** `proposed` / **`HOLD`** (AI-only self-audit; no human adjudication or independent re-audit; stop after `a002`)
- **Inherited `a001` Pins (Reconciled Byte-for-Byte on Disk & R02):**
  - Notebook: `research-run-ginger-kitsune-odin-lab-v01-aeon-forge-a001-a001` (`r-orraenix-fe211fbd671dd7359149b3eda5d2decbcc314947bf2f55c6d63a89466714183f`)
  - Library commit: `c-lib-77b2a1e464a04044d937128f7aa980423da939f6b869e046ad1d898869f1f0de`
  - Source / Artifact manifests: `66b91516…` (`8/8`), `fef791e5…` (`12/12`)
- **Frozen Pre-Score Design Lock:** `AF2-DESIGN-LOCK.json` (`8,204` B, SHA-256 `3f4e71c130e1a709958253854d28443e4dde6c0e576c04a7bafb937ec17bd764`, blind seed commitment `a87cee0e4f6cf24056be57bd7e8b7348d5565f2f604fd33a766c795238ddaac6`)
- **Native Binary (`G:` mounted):** `G:/aeon-forge-a002-target/aeon_forge_a002_cli.exe` (`620,032` B, SHA-256 `1c2fd97d1f3841045e5c1aba0bcebd4c713c4fb735e7b5d47c6f58659bb1bf04`)
- **Toolchain & Hygiene:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks **ON**, `5/5` tests in `2.8848345s`, `0` floats, `0` bright-Eye imports, `leaks=0`, `bad_frees=0`, `warm_allocs=0` (`256` cycles, `sink=367104`), `RUN-01 == RUN-02` (`4,443,891 µs` `RUN-01`)

## 1. Kitt's 3-Column Golden Ledger (`AF2`)

| What we gave her | What she became | What she learned to put away |
|---|---|---|
| Forensic matrix (`newest × pool` vs `pool × pool`, `full32` vs `masked`, diagonal retained) | Rank-preserving commutative pruner (`0` monotonicity violations across `720` perms; R3 `480 -> 600 / 720` under `10k`) | `cur_first` (`i2 > i1`) reversal & defective `drop_diag` |
| Certified Pull-Delay-Up (`f(Du,Dv) -> D(f(u,v))` iff `f(0,0)=0`) | Exact `8/8` truth-table split (`XOR/AND/OR` pass; `EQ/NAND/NOR` fail), `0` missing fns on small oracle, tariff reversal witness (`8 vs 9`, parent `15 vs 12`, DAG `4 vs 8`) | Uncertified `EQ`/`NAND`/`NOR` shift-commuting rewrites (`DIAG_defective` `vf=2..4`) |
| Quarter-step grid (`w_core=4, H=48, OFF=255`) + 3-lane 90-bit training identity | `0 / 3,072` verification failures across ALL `16` acceptance arms (`unit-1 w_m=3` zombie wall `0/3` vs quarter-step `2/3`) | Single-trace `(7/8)^30` collisions & zombie weights (`w_m >= c_exp`) |
| Zero-cost `evals_attributed` demotion + `O(|AST|)` subtree wakeup + scheduled audits | `Inward Sentinel` (`A5`) saving `+27,058.5` (`excl0=True`) over win-only `A4` | Unaudited win-only censorship (`Sleeping Faculty`) |
| Contextual `(parent_op -> child_op)` edges (`<= 32 × 32 B`, root-op key) | `The Inner Web` (`A7` `168/192`, winning `abrupt_shift_boolean` `24/32` vs `16/32`) & `HC2_InnerWeb_ScanOnly` (`168/192`, `3,763,576`) | Value-only dedup under parent-dependent prices (`9 vs 6`) & blind `slot % 6` wasted trials |
| `3` persistent + `4` reset-on-miss Echoes (`HC1_HybridEcho_3P4R`) | **`168/192` at `3,233,320`**, beating `A3_dev` (`3,303,688`) by **`-70,368`!** | Blind persistent-history dogma (`A9` lost to `A8_7slot` and `A9_reset`!) |

## 2. Gate Verification (`AF2-G0`–`AF2-G9`)

- **`AF2-G0` Inheritance:** `a001` pins reconciled on disk & R02 (`8/8` src, `12/12` art, `r-orraenix-fe211fbd…`, `c-lib-77b2a1e4…`); pre/post custody identical across all `21` pinned roots (`cbwa-v2` `28/28`, `mnemosyne-bc01` `45/45` + `42/42`, `nullarbor` `6/6`, `10` siblings incl. `aeon-c1` & `aeon-forge-a001`).
- **`AF2-G2` Exact Single-Eval Forensic Reconciliation (`AF2-FORENSIC-REPORT.json`):**
  - Odin `a001` `SplitMix64(20261220)`: `R1=466`, `R2=68,899 -> 10,765` (`cur_first + drop_diag + zero-shift skip`), `R3=4,448 -> 41,083`. **0 unexplained evals.**
  - Luz Python `MT19937(20261220)`: `R1=466`, `R2=66,323 -> 10,675`, `R3=4,359 -> 41,053`. **0 unexplained evals.**
  - Uncapped `720`-perm full-32-bit Odin audit: **`mono_violations = 0`**, `R2 unp/rp/cf = 0 / 0 / 432`, `R3 unp/rp/cf = 480 / 600 / 0`.
- **`AF2-G3` Oracle (`AF2-ORACLE-TRACES.json`):** `8/16` pass (`f(0,0)==0`), `8/16` fail (`f(0,0)==1`), small oracle `unp=206/pruned=206/miss=0` (Py) & `39/39/0` (Odin), `orig=8, pull=9, parent_orig=15, parent_pull=12, dag_orig=4, dag_pull=8, val_only_key=9, root_key=6`, `scaling_parity=true`.
- **`AF2-G8` Process-Severance `Cold-H`:** Separate child processes exited `0/0/0/0/0` (`abi=0x00020500`, `records=7`, `inc 1->2`, `val_traces=4096 val_errs=0`, `unseen_ok=true unseen_errs=0`, `reopen_bytes=0`, `max_handles=0`, `corrupt_rej=true`, `stale_rej=true`, `partial_rej=true`, digest `12a2be2cdd7ca7366751d18489d822cbd753515c59c6cf63768cee25c062392d`).

## 3. Blind 8-Stream Tournament (`192` Tasks, `B = 15,000`, `0` Acceptance `vf`)

| Arm | Odin Solved | Odin `c_v1` | Odin `c_v2` | Odin `c_v3` | Py Solved | Py `c_v1` | `vf` (Od/Py) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `A0` | `144/192` | `5,617,960` | `10,312,344` | `5,617,960` | `136/192` | `5,907,776` | `0/0` |
| `A1` | `144/192` | `5,316,264` | `9,727,320` | `5,469,240` | `152/192` | `5,535,384` | `0/0` |
| `A2` | `144/192` | `5,294,352` | `9,686,064` | `5,456,472` | `160/192` | `5,398,648` | `0/0` |
| `A2_bridge` | `160/192` | `5,398,648` | `10,117,928` | `5,510,464` | `160/192` | `5,398,648` | `0/0` |
| `A3_flat` | `168/192` | `3,596,248` | `6,707,496` | `3,874,648` | `168/192` | `3,596,248` | `0/0` |
| **`A3_dev`** | **`168/192`** | **`3,303,688`** | **`6,112,152`** | **`3,548,592`** | **`168/192`** | **`3,303,688`** | `0/0` |
| `A4` | `160/192` | `4,112,983` | `7,413,737` | `4,393,639` | `160/192` | `4,113,003` | `0/0` |
| `A5` | `160/192` | `3,896,515` | `6,751,077` | `4,118,323` | `160/192` | `3,896,487` | `0/0` |
| `A6` | `160/192` | `3,987,435` | `6,904,861` | `4,218,843` | `160/192` | `3,987,407` | `0/0` |
| **`A7`** | **`168/192`** | `4,306,704` | `7,715,176` | `4,582,576` | **`168/192`** | `4,162,032` | `0/0` |
| `A7_scalar_ctrl` | `160/192` | `3,896,515` | `6,751,077` | `4,118,323` | `160/192` | `3,896,487` | `0/0` |
| `A7_shuffled_ctrl` | `151/192` | `4,584,035` | `7,904,977` | `4,858,875` | `154/192` | `4,302,728` | `0/0` |
| `A8` (2-slot) | `144/192` | `5,030,320` | `9,134,344` | `5,387,736` | `144/192` | `5,030,320` | `0/0` |
| `A8_7slot` | `160/192` | `3,985,711` | `7,103,569` | `4,245,087` | `160/192` | `3,985,672` | `0/0` |
| `A9` (7-Echo) | `152/192` | `4,459,200` | `8,001,112` | `4,693,136` | `152/192` | `4,459,197` | `0/0` |
| **`A9_reset`** | **`168/192`** | `3,702,522` | `6,765,650` | `3,984,410` | **`168/192`** | `3,702,743` | `0/0` |
| `DIAG_w3_zombie` | `168/192` | `4,148,088` | `7,782,728` | `4,258,744` | `168/192` | `4,148,088` | `0/0` |
| `DIAG_defective` | `144/192` | `5,275,020` | `9,668,152` | `5,282,140` | `166/192` | `5,044,692` | **`2/4`** |

### Separate Legal Hillclimb Lane (`0` `vf`, Strict `B = 15,000`)

| Variant | Solved | `c_v1` | Evals | Finding |
|---|---:|---:|---:|---|
| **`HC1_HybridEcho_3P4R`** | **`168/192`** | **`3,233,320`** | **`767,136`** | **Beats `A3_dev` (`3,303,688`) by `-70,368`!** (`3` persistent + `4` reset-on-miss Echoes) |
| **`HC2_InnerWeb_ScanOnly`** | **`168/192`** | **`3,763,576`** | `887,904` | **Cuts `A7` by `-543,128`, beats `A5` on BOTH coverage (`+8`) AND cost (`-132,939`)!** |
| `HC0_DevGentleWake` | `144/192` | `4,962,712` | `1,107,608` | Negative hillclimb result (missed `sleeping_specialist_return` recovery) |

## 4. Eight Predeclared Bets (`AEON-FORGE-A002-BETS-LEDGER.json`)

- **`SUPPORTED` (`6`):** `AF2-Bet-01`, `AF2-Bet-02`, `AF2-Bet-03`, `AF2-Bet-04` (`A5` saves `+27,058.5`, `excl0=True`), `AF2-Bet-07`, `AF2-Bet-08` (regime reversal verified: `A3_dev` leads `stationary_temporal`, `A7` leads `abrupt_shift_boolean`, `A9_reset` surges on `gradual_mixed`).
- **`BOUNDED_MIXED` (`1`):** `AF2-Bet-05` (`A7` leads coverage `+8/+8/+17` Odin, `+8/+8/+14` Py, while paying higher root-keyed cost `-51,273.6` vs `A5`/scalar; `HC2_InnerWeb_ScanOnly` closes that gap).
- **`FALSIFIED` (`1`):** `AF2-Bet-06` (`A9` beats 2-slot `A8` solely by slot capacity, losing to `A8_7slot` and `A9_reset`).
