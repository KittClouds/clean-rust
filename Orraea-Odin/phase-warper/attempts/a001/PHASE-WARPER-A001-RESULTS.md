# Project PHASE WARPER `a001` — Results Summary (`PW1-G0`–`PW1-G9`)

- **Campaign / Target:** `ginger-kitsune-odin-lab-v01` / `phase-warper-a001`
- **Authority / Qualification:** `proposed` / `HOLD`
- **Binary:** `G:/phase-warper-target/phase_warper_a001_cli.exe` (`590848` B, SHA-256 `e1f1a60d55ba77714026d348967337eb31edb1f2c593581501d594f4a2a4382f`)
- **Drive Status:** `C:` / `D:` / `G:` mounted (`G:\phase-warper-target\`).
- **Build & Test:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, **`8/8` tests in `182.6487 ms`**, `0` leaks, `0` bad frees, **`warm_allocs_256 = 0`**.

## Gate Summary

| Gate | Status | Key Measured Evidence |
|---|---|---|
| `PW1-G0` | PASS | `cbwa-v2` `28/28`, `mnemosyne-bc01` `45/45` src + `42/42` art, `nullarbor` `6/6`, `exuvia` `2/2`, `praxis` `a001` (`26041a99…`), `ocellus_abi` intact, `rust`/`rust-native` clean (`0` tracked mods in `systems/`) |
| `PW1-G1` | PASS | `0` bright-Ocelli refs, `0` float types, `Mnemosyne_Mirror_3328 == 3328 B` (`#align(64)`), `Hot_Record_64 == 64 B`, `Clock_Fiber_32 == 32 B`, all 3 polymorphic zones `== 1152 B` |
| `PW1-G2` | PASS | `Churn` `2,304` eps (`0` non-monotone gaps), `Clock_Fault_Box` caught (`t_arrival` intact), `Twins` `1,024/1,024` refused, oracle `82,944/82,944` (`0` mismatches) |
| `PW1-G3` | PASS | `123` models, Luz `[9,10]` (`5` surv, `Refuse/Unresolved/Admit`), Hidden-Base `[7,9]` (`33` = `16` lo + `17` hi), `0/1,000` brute-force mismatches, zero `3/2` aliasing, `Skew85` all 5 phases, `JITTER_SNAP` `g0=6` + `(1,2,1,2,1)`, Green Law I, `CLOCK_FAULT_LANE`, `S_256` OFA `0` mismatches |
| `PW1-G4` | PASS | `mix_u64` stride-256 `154/256` buckets, collision `0` false hits, `EMA` `249 -> 0`, full-pin & nested-pin OK, Tier-0 OK, dblbuf `2/2` (single-buf lost order 2), stale inc refused, `6,144` dom/gen refused, `3,072` aff refused, wrap-exhaustion refused |
| `PW1-G5` | PASS | `Decaying_Probe_8` wins 3-scenario net at `c_shadow=1` (**`253480`**) and `c_shadow=2` (**`253480`**); late waste `1,262` vs `Shadow_Only` `4,285` |
| `PW1-G6` | PASS | `knife` `(7, 8, 9)` exact (`9216<9504 / 9504==9504 / 9504<9792`), `1,680` sweep (`523` Fused / `1,053` Bicam / `104` Tie), `17/17` Pin-Drain refused, `Actual_Log` clean kept / dirty bumped, `Ettin_Asym_1_8` grand total **`128,918`** (`72` miss, `192` switches) beating all static modes, `Sym4` (`391` miss), and `NoHyst_Thrash` (`154` miss, `615` switches) |
| `PW1-G7` | PASS | Dev hillclimb `48,945 -> 40,485` (zero held-out peeking); `24`-seed held-out Six-Box **`414,720/414,720`** oracle parity; separate child-process `Cold-H` write/reboot/corrupt exit `0/0/0` (`inc 1 -> 2`, `old_refused=true`, `reopen_payload_bytes=0`, `max_live_handles=0`) |
| `PW1-G8` | PASS | `warm_allocs_256 = 0`, `0` leaks, `0` bad frees, `RUN-01 == RUN-02` byte-identical across receipt, bets ledger, and hillclimb log |
| `PW1-G9` | PASS | Single `0`-mismatch manifest computed last + Workbench R02 registration (see final handoff) |

## Held-Out Six-Box Benchmark (`24` Seeds `16000..16023` × `6` Boxes × `96` Eps, `82,944` Oracle Checks/Rival)

| Rival | Grand Cost | Hits | Protocol | Dependency | Skew85 | Jittered | Cheap | Churn |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `V4_Fiber_Fused` | **194202** | **11139** | 17856 | 16848 | 16848 | 16416 | 15768 | 110466 |
| `V4_Fiber_Peer` | 235674 | 11139 | 24768 | 23760 | 23760 | 23328 | 22680 | 117378 |
| `Passive_LRU` | 322800 | 9177 | 32256 | 25344 | 50256 | 65472 | 20448 | 129024 |
| `V1_GCD_Peer` | 331292 | 9746 | 27840 | 26640 | 40940 | 72432 | 25200 | 138240 |
| `Direct` | 709632 | 0 | 129024 | 129024 | 129024 | 110592 | 82944 | 129024 |

## Bets Summary

- `PW-Bet-01`–`PW-Bet-07`: **`SUPPORTED`** (`7/8`)
- `PW-Bet-08`: **`BOUNDED_MIXED`** (`1/8`, scope boundary preserved)

## Timing Sidecar (Isolated Integer Nanoseconds)

- `pw1_g2_boxes_ns`: `4639200`
- `pw1_g3_warper_ns`: `12049500`
- `pw1_g4_mirror_ns`: `6200`
- `pw1_g5_staging_ns`: `2573800`
- `pw1_g6_ettin_ns`: `2526800`
- `cold_h_write_reboot_corrupt_ns`: `7278700`
- `pw1_g7_crucible_ns`: `73990200`
