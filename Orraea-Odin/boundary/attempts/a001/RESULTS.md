# BOUNDARY · `boundary-a001` Results

- **Campaign:** `boundary-a001` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots allocated:** `0` (`ocellus_slots_used: 0`)
- **Inheritance note (`G00`):** `BoundaryIOKernelsV2`, `boundary_pass2.py`, and `boundary_pass2_results.txt` were not present on disk in `Orraea-Odin/` or `d:\1Download\`. The native implementation uses the exact mathematical spec and Pass II formulas from the directive with pinned primitive polynomial `p(t) = t^9 + t^4 + 1` (`0x211`) in `GF(2^9)` (codeword-index parity with the uninspected file is not claimed).

## Hygiene, Tests & Reproducibility

- Static hygiene: `BND_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`.
- Unit tests (`odin test`): `4/4` passed in `1.3417 ms` (includes FIPS-202 `SHAKE-256` empty-string KAT repair: fixed `KECCAK_PIL` permutation table after the KAT caught a table typo).
- Binary: `590,848` B, SHA-256 `b9e3dfae727063251d0fdbde14d8c51a0e4b11e73802bf886812b56366ebe133`.
- Dual-pass determinism: `BND_DET_OK`, `BND-A001-RECEIPT.json` SHA-256 `93314388eacff2e6eeaadf866d0e33b51dbf2dea5295b617fce054443a68dbe7` identical across both passes.

## Verified IO1–IO4 Outcomes

- **IO1 Kerdock (`G02`–`G05`):** `poly=0x211` primitive=`true`, generator payload = `128` B (`tr_mask` `64` B + `h_mask` `64` B; dense 524,288-word codebook = `64 MiB` binary payload, excluding code/workspace/token maps/arbitrary learned embeddings); exhaustive integer FWHT verified **`130,816/130,816`** distinct coset pairs (`0` spectral fails, `0` orthogonality fails) in `1.178 s`. Economics: `1,024` codewords on-demand `6.35 ms` vs cached coset masks (`2.83 ms` build once + `0.69 ms`/1,024 = `~9.2×` faster amortized).
- **IO2 HDC (`G06`–`G09`):** `perm_fail_rotxor=100/100` (ordered control only); `perm_fail_canonical=0/100` (FIPS-202 `SHAKE-256` `IO2-tie-v1`, mean disjoint dot `-4.4`); `perm_fail_fast_comm=0/100` (commutative mod-$2^{64}$ multiplicity-preserving mix, mean disjoint dot `-0.9`, `2.39×` faster: `9.62 ms` vs `22.95 ms` per 2,000 bundles); static tie-mask phantom dot mean `+138.7` (vs analytical `D*tau_4^2 = 144.0`). Positional retrieval (`M=15`, `8×15`): **`120/120`** exact (`pos_min_margin=52`).
- **IO3 Probability (`G10`–`G15`):** Q16 unity stored in `u32` (`65536`, no wrap). `w16_q16=1`, `w17_q16=0`, `w17_q32=32768`. Adversarial tail (`m=65,536`): `u17_q16=32768` (`33.33%`), `u18_q16=16384` (`20%`), `u20_q16=4096` (`5.88%`); division-free `u128` check (`1 bp`): `admit_d17_1bp=false`, `admit_d30_1bp=true`. Nucleus rounding discrepancies reproduced: **`336/33,280`**. Lemire-NoDiv widths `2..10`: **`2,044/2,044`** bounds exact (`0` fails); native `u64` adversarial bound `2^63+1` (`10,000` calls) took `20,206` draws (`2.02×`).
- **IO4 Search & `RADIX-CROWN` (`G16`–`G20`):** Bit-sliced vs scalar parity `dot_mm=0` (`2,000/2,000`). `RADIX-CROWN`: **`2,000/2,000`** exact (`0` fails), `1,999/2,000` strictly tighter than 16-band bound, mean magnitude slack removed `3,510.14`, max `5,127`. Hierarchical Top-1 pruning (`32×32=1,024` members, `64` queries): `meta_ok=true`, `top1_mm=0`, `invalid_prunes=0`, stage counts `c0=1071`, `c1=0`, `c2=207`, `c3=41`, `c4=729` (`64.4%` clusters pruned).
- **Cold-H Continuity (`G22`, ABI `0x00020500`):** `H=0`, `H=1`, `H=32` write/verify passed (`reopen_bytes=0 sha_checks=0 handles=0 digest=e0e2931a69cb7d0b`); tamper caught (`state_ok=false`); byte-flip refused (`exit=4`).

## Honest Negative / Economic Findings

- On the `32×32` (`1,024`-member) search workload, the full hierarchical cascade (`13.31 ms`) is **`1.15×` slower** than flat scalar scan (`11.62 ms`) because query bitplane + 16-band sorting setup exceeds scoring savings on small 32-member clusters.
- `BND-A001-BENCH.csv` records pass 1 single-host timings. `G26` applies to `omega-v2`. AI-only self-audit; no independent human review or production authorization.
