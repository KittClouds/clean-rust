# SYNAPSE · `synapse-a001` (Tile 01 · The Arithmetic Cell) Closeout

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `synapse-a001` (foundational baseline, preserved separately from `synapse-omega-v2`)
- **Platform:** AMD Ryzen 7 5800X3D (8C/16T, 3.4 GHz, 96 MiB L3 V-Cache) · Odin `dev-2026-12-nightly:709b1cf` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`, bounds checks ON)
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit` (`reviewers: []`)
- **Hygiene & Custody:** `SYN_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`; `ocellus_slots_allocated = 0` (`0..22` intact); `11/11` frozen roots unchanged (`ocellus_abi_v2`, `vitalis`, `aether_mnemosyne`, `dendrite_axon`, `spectre`, `phantomwing`, `prism`, `reality-sigma`, `chronospindle`, `cbwa-v2`, `mnemosyne-bc01`).
- **Inheritance Note (`G00`):** No standalone R1/R2 `.py` files existed under `D:/1Download` or `Orraea-Odin`; the R2 results and script excerpt embedded in the Owner GO served as the inherited exploratory reference.

## Acceptance Gates (`G00`–`G13`)

| Gate | Verified Result | Status |
| --- | --- | --- |
| `G00` | `Synapse_Interval_16 = 16 B`, `Synapse_Receipt_64 = 64 B`, `Synapse_Mother_64 = 64 B` (`#assert` zero padding); `0` new `ocellus_abi_v2` slots | **PASS** |
| `G01` | `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0` across `src/` and `cli_a001/`; `0` warm heap allocs in certified hot path (`mem.Tracking_Allocator`) | **PASS** |
| `G02` | `384/384` exact scalar/native MAC parity (`INT4`, `INT8`, ternary spikes, T-MAC `g=2`/`g=4`), `0` mismatches; naive XNOR negative control failed **`126/128`** | **PASS** |
| `G03` | Proven bound `K * 2^(B-1)` (`1,000,000 × INT8 -> 128,000,000`, fits `i32`); chunked `i32 -> i128` adversarial `-128 × -1` & 64 randomized checks: **`0` mismatches** | **PASS** |
| `G04` | Exact round-trips across `DUAL_BITPLANE`, `BITCOS_SPARSE`, `PACKED_TRIT` at **`8/8`** densities (`0%..90%`); crossover confirmed on actual serialized bytes (`z=0%: PACKED_TRIT 3,297 B`, `z=40%: BITCOS 3,290 B`, `z=75%: BITCOS 2,582 B`); **`7/7`** malformed inputs rejected (`Truncated`, `Bad_Magic`, `Bad_Version`, `Bad_CRC`, `Overlap_Bitplane`, `Bad_Trit_Byte`, `Bad_Bitcos_NZ`) | **PASS** |
| `G05` | `Top-8` (`512×256`, `64` fresh queries, deterministic tie-break smaller-row-wins): **`0/64` flips**, **`0` soundness errors**; `plane_major = 3.25%` (`386%` weight reads), `row_nat = 9.87%` (`100%`), `row_adv_tail = 8.47%` (`100%`), **`row_active_mask = 23.72%` (`100%`)** | **PASS** |
| `G06` / `G07` | `FIRE` (`0` flips, `0` soundness errors across calibrated & independent thresholds incl. exact ties): dense static `6.23%` vs active `7.01%`; **75%-sparse static `0.45%` vs active `17.62%`**; independent thresholds **`27.26%`** | **PASS** |
| `G08` | Heterogeneous mixed-sign scales (`-9..+9`, biases `-100..+100`, `shift=3`): `251` raw-vs-scaled Top-8 divergences, **`0` certified flips**; optional exact integer FWHT identity error **`0`** (`HOLD / optional`) | **PASS** |
| `G09` | Child-process `Cold-H` (`0x00020500`) `H0/H1/H32` `ok=true` (`reopen_bytes=0, reopen_sha=0, live_h=0`), tamper `mom_ok=false`, byte-flip `exit=4`; dual-pass `RUN-01 == RUN-02` byte-identical | **PASS** |
| `G10` | Real Ryzen 7 5800X3D hardware timings in [SYN-A001-BENCH.csv](SYN-A001-BENCH.csv) (`RUN1_WALL_MS = 480.62 ms`); see [ECONOMICS-AND-CONTROLS.md](ECONOMICS-AND-CONTROLS.md) | **PASS** |
| `G11` / `G12` | `4/4` `odin test` (`2.3206 ms`), `9/9` `verify_syn.py` (`0` mismatches), `11/11` frozen roots unchanged, manifests sealed | **PASS** |
| `G13` | Fresh disjoint seed population (`500001..`) evaluated cleanly against scalar reference | **PASS** |

**Terminal Disposition:** `SYNAPSE_A001_COMPLETE__READY_FOR_REVIEW` · **`Qualification: HOLD`** · **`Authority: proposed`**.
