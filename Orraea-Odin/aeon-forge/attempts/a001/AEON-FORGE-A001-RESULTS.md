# Project ÆON · Arc B (`aeon-forge-a001`) — Results & Kitt's 3-Column Golden Ledger

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` / `aeon-forge-a001`
- **Charter Pin (Workbench R02):** `owner-go-aeon-forge-a001-closed-hand-v01` (`r-orraenix-f75bc6a2bbf4ac75d0e2e84442327c039087a3e855c0493fbf3629f387c79923`, `17,420` B, SHA-256 `a8f10c91ed3382a1b77094e9d132c5084a4875f02ab8f21b913bc44c6c60e7a1`)
- **Authority / Qualification:** `proposed` / **`HOLD`** (AI-only self-audit; no human adjudication or independent re-audit)
- **Toolchain & Build Lock:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks **ON**, `-collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"`
- **Binary (`G:` mounted):** `G:/aeon-forge-target/aeon_forge_a001_cli.exe` (`566,272` B, SHA-256 `7f05dce2cdb0060b60f1394bb5ff2b633fb11c48731e876c4a1fadcc0f93a59b`)
- **Timing Sidecar (`RUN-01`):** `770,082 µs` total (`G2/G3: 693,832 µs`, `G4/G5: 31,273 µs`, `G6: 44,977 µs`; `RUN-02: 749,887 µs`)

## 1. Kitt's 3-Column Golden Ledger (*The Instrument Forge & The Closed Hand*)

| What we gave her | What she became | What she learned to put away |
|---|---|---|
| Bounded primitives (`STEP1`, `XOR`, `AND`, `CONST_1`) + zero-lambda `Expr_Node_16` VM (`16 B`) | Compiled `Macro_Template_64` bytecode (`M_EQ`: `3f11185999eac024`, `M_LAG2`: `cfc7b245b1ffe779`, `0 / 245,760` errors across `8,192` fresh traces) | Hand-coded macro lambdas (`0`) and multi-bit zero-test smuggling in `SELECT` (strictly bitwise `(cond & a) | (~cond & b)`) |
| `T1` solved AST (`(A[t-2] == B[t])`) without teacher intermediate targets | Unsupervised `Inventor` extracting identical `M_LAG2` (`cfc7b245b1ffe779`) and `M_EQ` (`3f11185999eac024`) from `T1` cold DAG (`3,232` evals) | Teacher-supplied intermediate target labels |
| `8` legacy bloat macros + `M_LAG2` + `M_EQ` in Mnemosyne (`Macro_Template_64` ASTs) | **Staged Closed Hand** (`6_ClosedHand_Bloat`: `6/6`, `14,430`; `7_Seeker_Jingleton`: `6/6`, `11,856`) beating `Hoarder` (`4/6`, `27,550`) and `Omniscient` (`5/6`, `15,538`) | Exposing all macros at depth `4` (closes the spellbook for `T6_Unwritten_XLag`) |
| `FL-08` per-macro rent check (`+2` used, `-1` unused, `<= -2` dormant) | Autonomous retention of `M_L1X` (`4` uses, rent `+8`), `M_EQ` (`2`, `+2`), and `M_NAND` (`2`, `+2`) | `7 / 10` unused macros demoted to `dormant_flag = 1`: `M_LAG2` (subsumed by `M_L1X`!), `M_D3`, `M_D4`, `M_OR`, `M_NOR`, `M_IMP`, `M_L1A` |
| `4 KiB` `mnemosyne-bc01` `a007` `Cold-H` (`0x00020500`) | Persistent compiled AST bytecode surviving OS process death (`inc 1 -> 2`, `0 / 4,096` reloaded errors, `reopen_payload_bytes = 0`, corrupt frame rejected) | In-memory-only faculties lost on restart |

## 2. Gate Summary (`AF1-G0`–`AF1-G8`)

| Gate | Requirement | Measured Result | Status |
|---|---|---|---|
| `AF1-G0` | Pre/post custody intact (`cbwa-v2`, `mnemosyne-bc01`, `nullarbor`, `8` siblings, `aeon-c1`, `orraea-eyes`, `rust`/`rust-native`/`systems`) | Verified identical pre-flight and post-flight | PASS |
| `AF1-G1` | Zero floats, zero bright-Eye imports, ABI asserts, zero lambdas, bitwise `SELECT` | `Expr_Node_16 = 16 B`, `Macro_Template_64 = 64 B`, `Forge_Core_State = 1,152 B`, `float_hits = 0`, `bright_eye_hits = 0`, `vm_select` exact | PASS |
| `AF1-G2` | Subtraction Paradox + `720` atom perms (`B = 10,000`) | `R1 = 466`, `R2 = 68,899`, `R3 = 4,448` (`15.4×` faster); `720`-perm: R2 `0/720`, R3 **`576/720`** | PASS |
| `AF1-G3` | Compiled AST transfer (`8,192` fresh traces = `245,760` positions) | Dev R2 `1,564`, Dev R3 `1,122`; **`0 / 245,760` errors** (`val_r2_errors = 0`, `val_r3_errors = 0`) | PASS |
| `AF1-G4` | 7-creature crucible (`B_task = 12,000`, `6` targets incl. `T6`) | `Hoarder 4/6 (27,550)`, `Omniscient/Apprentice/Inventor 5/6 (15,538–15,539)`, `Ascetic 6/6 (15,089)`, `ClosedHand_Bloat 6/6 (14,430)`, **`Seeker_Jingleton 6/6 (11,856)`**, `0` val errors everywhere | PASS |
| `AF1-G5` | `16`-seed robustness, unsupervised harvest, `FL-08` suppression | `Seeker 16/16` (`187,916` evals) vs `Hoarder 64/96` (`440,768` evals), `0 / 98,304` val errors; unsupervised harvest exact; `FL-08` suppressed `6/8` bloat + `M_LAG2` (`7/10` dormant) | PASS |
| `AF1-G6` | Separate child-process `Cold-H` write/verify/corrupt | Exits `0/0/0`, `abi=0x00020500`, `records=3`, `inc 1->2`, `val_traces=4096 val_errs=0`, `reopen_payload_bytes=0`, `max_live_handles=0`, `corrupt_frame_rejected=true` (`f0324efa…`) | PASS |
| `AF1-G7` | Honest `AF-Bet-01`–`AF-Bet-08` + Golden Ledger | `AF-Bet-01`..`07` **`SUPPORTED`**, `AF-Bet-08` **`BOUNDED_MIXED`** | PASS |
| `AF1-G8` | Unit tests, leaks, warm allocs, determinism | `5/5` tests in `827.1515ms`, `leaks=0`, `bad_frees=0`, `warm_allocs=0` (`256` cycles, `sink=144384`), `RECEIPT_MATCH=True`, `BETS_LEDGER_MATCH=True` | PASS |

## 3. Canonical 7-Creature Crucible (`B_task = 12,000`, `0` Validation Errors)

| Creature | Solved | Total Evals | Per-Target (`T1`..`T6`) |
|---|---:|---:|---|
| **`7_Seeker_Jingleton`** *(Staged Closed Hand)* | **`6/6`** | **`11,856`** | `Y:980 Y:564 Y:116 Y:191 Y:1067 Y:8938` |
| `6_ClosedHand_Bloat` *(`8` legacy macros + Closed Hand)* | **`6/6`** | `14,430` | `Y:2261 Y:564 Y:116 Y:191 Y:2360 Y:8938` |
| `2_Ascetic_Minimal` *(Core `STEP1, XOR, AND` only)* | **`6/6`** | `15,089` | `Y:3232 Y:564 Y:116 Y:191 Y:4448 Y:6538` |
| `1_Omniscient_Artisan` *(Full primitives)* | `5/6` | `15,538` | `Y:378 Y:1941 Y:220 Y:533 Y:466 N:12000` |
| `4_Apprentice_Curric` / `5_Inventor_NoCurric` *(Open macros)* | `5/6` | `15,539` | `Y:380 Y:1941 Y:219 Y:532 Y:467 N:12000` |
| `3_Hoarder_AllMacros` *(`8` legacy macros exposed flat)* | `4/6` | `27,550` | `Y:1661 N:12000 Y:37 Y:92 Y:1760 N:12000` |

## 4. Hillclimb Experiments (Legal Optimizations Logged Honestly)

| Variant | Solved | Total Evals | Delta vs Baseline | Finding |
|---|---:|---:|---:|---|
| `hc_pruned` (`7_Seeker_Jingleton` + commutative/idempotence pruning) | `6/6` | **`10,526`** | **`-1,330` (`-11.2%`)** | New lowest canonical total |
| `hc_bloat_comb` (`6_ClosedHand_Bloat` + pruning + resumable) | `6/6` | **`11,793`** | **`-2,637` (`-18.3%`)** | Beats canonical `Seeker` while carrying `8` bloat macros |
| `cold_seeker` (`0` macros at `T1`, unsupervised harvest) | `6/6` | `14,108` | baseline cold | Fully self-started, zero teacher targets |
| `hc_cold_comb` (**`0` macros at `T1`** + pruning + resumable) | `6/6` | **`11,877`** | **`-2,231` (`-15.8%`)** | Breaks `< 13,000` **even starting completely cold at `T1`!** |
| `hc_resumable` (resumable alone) | `6/6` | `11,856` | `0` | Stage 1 cap `600` did not exhaust depth `3`, so fail-safe guard refused to skip depth `3` |
| **Hillclimb `720`-Perm Inversion (`AF1-G2`)** | R2 **`504/720`** | R3 **`0/720`** | **`10,765` vs `41,083`** | **Algebraic pruning flips the Subtraction Paradox!** (See `NEGATIVE-RESULTS.md` §1) |
