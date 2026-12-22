# CROWN-DIALECTIC `a001` — Results (`Seeker Jingleton` · Camp I)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `crown-dialectic-a001`
- **Authority / Qualification:** `proposed` / **`HOLD`** (AI-only self-audit; no human adjudication; no production promotion)
- **Lineage:** `Seeker of the Eight Universal Paths` (*Seeker Jingleton*) — Camp I, mounting **`Eye V (dialectic)`** as the sole permanent bodily bright Eye alongside native **`Eye IV (Dark)`** (`BODILY_MOUNT_MASK = 24`), keeping Eyes I/II/III/VI/VII/VIII strictly closed as lease-checked spells.
- **Compiler & Hygiene:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks **ON**, **`5/5` tests passed in `10.3709 ms`**, **`0` leaks**, **`0` bad frees**, **`0` warm allocs** across `256` hot cycles, **`0` floats**, **`0` specialist bright-Eye imports**.
- **Binary:** `G:\crown-dialectic-target\crown_dialectic_a001_cli.exe` (`D:` and `G:` both mounted, `564.82 GB` free).

## Gate Summary (`CD1-G0`–`CD1-G9`)

| Gate | Key Measured Evidence | Status |
|---|---|---|
| `CD1-G0` | Frozen custody verified pre/post across `cbwa-v2` `a007` (`28/28`), `mnemosyne-bc01` `a007` (`45/45` src + `42/42` art), `nullarbor`, `exuvia`, `praxis`, `phase-warper`, `syzygy`, `arachne`, `orraea-eyes`. | PASS |
| `CD1-G1` | `Echo_Manifest_64 == 64 B (#align(64))`, `Crown_Core_State == 832 B (<= 16,384 B)`, `BODILY_MOUNT_MASK = 24`, `0` specialist imports, `0` floats. | PASS |
| `CD1-G2` | **`0 / 4,096`** Bellman oracle disagreements + **`0 / 1,024`** adversarial prereq/braking disagreements; `P_y -> P_destroy = 16` (`< 24 < 200 < 204`), `FL-08 = Stay_Blind_Rent_Optimal (8)`, `ARM -> READ = 8`, tight-retreat `Controlled_Retreat (80)`, prereq cycle `Controlled_Retreat (80)`, unsafe/leak blocked (`48`), overflow rejected. | PASS |
| `CD1-G3` | `24 / 24` bitwise-OR `Narcissus` permutation invariance (`0` order flips, `d_testimony = 2`, `same_root_conflict = true`, `contested = true`); `100` clones collapsed to `d_testimony = 1` (`Flat_Unanchored`, `0` phys weight, overridden by `1` Dark Eye dissenter); `8 / 8` `Polarity_Fence` vetoes; exact **`25,740`** fiber-invariant / **`39,796`** align-dependent pairs over `65,536` 8-bit trace pairs. | PASS |
| `CD1-G4` | Refined Two-Phase Court (`28,887`, `0` trap deaths, `4,775` echoes) beats `Optimist_First` (`82,418`, `1,411` deaths), `Blind_ShortCircuit` (`31,477`), and untrimmed Two-Phase (`31,854`); `direct_inline_equiv` ties at `28,887` (`0` echoes); raw Hamming `4` / `axes_diff = 1` (`7 vs 8`) blocked, Heretic `axes_diff = 4` admitted; **`7 / 7`** corrupted Crown proposals blocked by `V_const`. | PASS |
| `CD1-G5` | Non-oracle `veil` control (`15` masks × compatible worlds × `12` budgets): `ticks = 1,464`, `real_checks = 180`, `A = 125`, `B = 63`, `RETREAT = 196`, `unsafe_acts = 0`, `over_budget = 0`, `decided_births = 0`, `births: inline=0 vs echo=240` (`inline == echo` exact tie). | PASS |
| `CD1-G6` | Separate child-process `Cold-H` (`abi=0x00020500`, `5` records, `inc 1 -> 2`, `stale_leases_revoked = 2`, `reopen_payload_bytes = 0`, `reopen_payload_sha_checks = 0`, `max_live_handles = 0`, `corrupt_frame_rejected = true`, digest `b58192b5…`). | PASS |
| `CD1-G7` | `CD-Bet-01`–`CD-Bet-06` `SUPPORTED`; `CD-Bet-07` & `CD-Bet-08` honestly **`BOUNDED_MIXED`**. See `CROWN-DIALECTIC-A001-NEGATIVE-RESULTS.md`. | PASS |
| `CD1-G8` | `warm_allocs = 0`, `warm_frees = 0`, `leaks = 0`, `bad_frees = 0`; byte-identical `RUN-01 == RUN-02` (`5ee4b06d…` receipt, `0002a2a1…` bets ledger). | PASS |
| `CD1-G9` | Single `0`-mismatch `CROWN-DIALECTIC-A001-ARTIFACT-MANIFEST.json` + verified Workbench R02 seal. | PASS |

## Hillclimb & Beyond-Scope Explorations (Logged)

1. **Exact Alpha-Beta Upper-Bound Pruning (`cd_ariadne.odin`):** At depth `3` (`6` probes, `8` worlds), exact lossless upper-bound pruning cuts Bellman search visits from **`276 -> 138` (`2.00×` fewer nodes)** with identical cost, verdict, and chosen probe.
2. **Metabolic `FL-08` Internal Tick Price Sweep:** Swept internal thought price `0..20` against fixed external penalty `10` — `Stay_Blind_Rent_Optimal` activates cleanly at exact integer knee `tick_price = 3`.
3. **Generalized Fiber-Invariant Adjudication Across `65,536` 8-Bit Pairs:**
   - Offsets `{0, 1}`: `25,740` (`39.28%`)
   - Offsets `{0, 2}`: `25,880` (`39.49%`)
   - Offsets `{0, 4}`: `27,744` (`42.33%`)
   - All `8` circular shifts `{0..7}`: **`1,804` (`2.75%`)** invariant across every circular phase.
4. **Adaptive Whole-Tree Stealth Swap Guard (`check_adaptive_tree_stealth`):** Catches second-step instrument-choice and outcome correlations that bypass naive static root `secret_trace` equality (`stealth_adaptive_leak = true`, `stealth_adaptive_block = true`).
