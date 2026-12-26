# CHRONOCYTE · `chronocyte-a001` Results

- **Campaign:** `chronocyte-a001` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Target:** Native zero-float, multiplier-/divider-/mod-free 64-lane `K=10` symmetric two's-complement bit-sliced programmable temporal cell in Odin (`build-a001.ps1`).
- **Ocellus ABI slots allocated:** `0` (`ocellus_slots_used: 0`).

## Hygiene, Tests & Reproducibility

- Static hygiene: `CHR_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 bitslice_muldivmod=0` (zero floats, zero `do`, zero `bright_eye`, zero `*`, `/`, `%` in `src/chr_bitslice.odin`).
- Unit tests (`odin test`): `3/3` passed in `1.4652 ms`.
- Binary: `514,560` bytes, SHA-256 `90e968c439f776a4179eaec0ebbe686f0e96500b74d902b7073c2bddcf0b9923`.
- Dual-pass determinism: `CHR_DET_OK`, `CHR-A001-RECEIPT.json` SHA-256 `5792b98b63b7aa652b94df63cdc23e31de06e05a2f548b44c8a115605dbfa3c6` identical across both passes.

## Verified `a001` Outcomes (`R01`–`R08` / `C01`–`C10`)

- **Profiles (`sizeof`):** `Chr_Compact_168` = `168` B, `Chr_Conserved_328` = `328` B, `Chr_Conserved_Trap_408` = `408` B, `Chr_Clock_32` = `32` B.
- **C03 Clock aliasing (`even_only`, `m0=400`, `T=2048`):** Global VdC negative control `gvdc=400` (complete periodic aliasing stall — zero decay) vs committed-clock VdC `cvdc=148` vs 2s-complement conserved residual decay `res2s=147`.
- **C04 Conservation identity:** `D * sum(d) == sum(s) + r0 - rT` (`D=1024`, `2048` steps) = `true`.
- **C05 Certified transactional `ROTATE_LIFT` (`256` fwd + `256` inv, `p=2`, `O(a^4)`):** `safe_ovf=0`, `boundary_ovf=4056`, `roundtrip_errs=0`.
- **C02 PINS6 7-pin + ROBDD compiler (`200` random 6-var LUTs):** `200/200` exact 64/64 single-call verification; swap hillclimbing reduced mean basic ops `49.3 → 45.3` (`fixed_mean_ops_x10=493`, `hc_mean_ops_x10=453`, `-8.1%`).
- **C06/C07 Multi-faculty automaton (`256 × 64` = `16,384` lane-ticks + trapezoidal coupling + ROBDD gates):** `0` mismatches vs scalar reference, `93` rising threshold-crossing events.
- **Cold-H Continuity (`ABI 0x00020500`):** `H=0`, `H=1`, and `H=32` write/verify passed (`reopen_bytes=0 sha_checks=0 handles=0 digest=b28412cc16a245f3`); tamper caught (`state_ok=false` at all three horizons); corrupted byte-flip refused (`exit=4`).

## Native Carry-Network Benchmark (`C08`, `200,000` calls = `12.8M` lane-adds)

| Adder | Pass 1 (`ns`) | Pass 2 (`ns`) | `sink` |
| --- | ---: | ---: | ---: |
| `RCA` | `448,500` | `627,400` | `0` |
| `BrentKung` | `478,300` | `649,100` | `0` |
| `KoggeStone` | `17,714,300` | `17,579,900` | `0` |

- **Honest negative/engineering finding:** In 10-bit software bit-slicing on CPU, `RCA` and `BrentKung` are nearly tied (`~2.2–3.2 ns` per 64-lane call), whereas `KoggeStone` is `~28–39×` slower due to stage-by-stage `ng`/`np` array copying across prefix levels.
- **Benchmark caveat:** `sink=0` across `RCA/BK/KS` because `pa[0] ^= u64(i)` perturbs only bit 0 (weight 1) over an even iteration count (`200,000`), and none of the low-16 test lanes crossed the carry/MSB threshold, so `c_out ^ po[9]` canceled under XOR. Treat the `RCA/BK/KS` timings as unperturbed-carry microbenchmark baselines rather than worst-case carry-propagation stress tests.

## Non-Claims & Scope Limits

- AI-only self-audit (`ai_only_self_audit`); no independent human adjudication or production promotion.
- `C08` timings are single-host wall-clock snapshots (`CHR-A001-BENCH.csv` records pass 1).
