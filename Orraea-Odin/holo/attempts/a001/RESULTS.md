# HOLO · `holo-a001` Results

- **Campaign:** `holo-a001` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots allocated:** `0` (`ocellus_slots_used: 0`)
- **Inheritance note (`G00`):** Original `Pasted text(20261222-203311).txt` was not on disk; built from the complete inline `HoloKernels`/`HoloKernelsV2` specification supplied in the directive.

## Hygiene, Tests & Reproducibility

- Static hygiene: `HOLO_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`.
- Unit tests (`odin test`): `4/4` passed in `2.473 ms`.
- Binary: `581,120` B, SHA-256 `caa6a7c6c4e1ef68be42bbc8c232d13cbebd64198c439e5a7d0833e12ce2a1f6`.
- Dual-pass determinism: `HOLO_DET_OK`, `HOLO-A001-RECEIPT.json` SHA-256 `a020020142b7f9505d377d6cf8601e80f9022ba364ba1f16e76ed340edd60b33` identical across both passes.

## Verified `A01`–`A10` Outcomes

- **`A01` GF(2) `(-1)^b` isomorphism & Bug 0:** legacy sign-inverted unbind `0/16` (`dot=-1024`) vs fixed GF(2) `16/16` (`dot=+1024`), exact parity with `boundary-a001`.
- **`A02` Capacity ladder (`N=8,16,32,64,128,256`, bp):**
  - `1D_Bin`: `10000, 10000, 9375, 4687, 1875, 781`
  - `1D_i32`: `10000, 10000, 9687, 8281, 5937, 1406`
  - `SDM_16B`: `10000` across all 6 loads
  - `HOPFIELD-EXP`: `10000` across all 6 loads
- **`A03` Decayed-bank overwrite (`64` trials, age=10):** blind `-W` ghost dot mean **`456,685`** vs amplitude-estimated `>> 10` **`23,522`** (`19.4×` smaller), `ov_est_ok=64/64`, `unt_est_ok=704/704`. *(Note: estimated subtraction is not exact deletion; residual scales as `c - c_hat`.)*
- **`A04`–`A05` `HOLO-SDM16` (`28,992` B `#assert` verified: `28,672` B payload + `256` B Hadamard-128 + `64` B clocks):**
  - Noise `0 / 15 / 25 / 35%` (`64` queries): route **`64, 64, 64, 58`**; isolated 896b recall **`64, 64, 54, 5`**; `HOPFIELD-EXP` **`64, 64, 64, 64`**.
  - OOD (`128` queries each): `ood_rand=0/128`, `ood_adv_hdr=0/128`, `ood_hop=0/128`.
- **`A06` Committed-clock VdC decay (`1,024` writes, `k=4,6,8`):** mul-shift `W=1024` peak `|M|` = `[12212, 25691, 44837]` (**`i16` overflow at `k=8`!**) vs 0-mul 0-extra-RAM VdC `W=32` peak `[381, 804, 1402]`; recall `[16, 30, 19]` vs `[16, 30, 20]`.
- **`A07` `HOPFIELD-EXP` safe upsert (`256` B/pair before metadata):** append-only overwrite `6/8` vs in-place upsert **`8/8`** (`len=32/32`). Neighbor collision control (~10% bit flips, `dot >= 768`): `collision_replaced=true`, `collision_exact_key=false`.
- **`A08`–`A09` `RESONATOR-RELU+` (32 trials each, `[exact, silent_wrong, unresolved, avg_dots]`):**
  - `V=16`: `[32, 0, 0, 160]` · `V=32`: `[32, 0, 0, 762]` · `V=48`: `[29, 0, 3, 4387]` · `V=32 (15% noise)`: `[32, 0, 0, 1791]` · `V=64`: `[29, 0, 3, 11646]`.
  - **`0/160` silent wrong answers**; OOD garbage composite → `UNRESOLVED=true`. Exhaustive `UNIQUE`/`AMBIGUOUS`/`REJECTED` checks passed in `holo_test.odin`.
- **`A10` Cold-H (`0x00020500`):** `H=0, 1, 32` write/verify (`reopen_bytes=0 sha_checks=0 handles=0 digest=116801829f944b93`), tamper caught (`snap_ok=false`), byte-flip refused (`exit=4`).

## Honest Economic Control (`MITM` vs `RESONATOR-RELU+`)

- At clean `V=48` (`110,592` triples, `HOLO-A001-BENCH.csv`), **`mitm_exact_v48`** averaged `1,009` hash ops (`0.239 ms / 8 = 0.030 ms/trial`), **`16.4×` faster** than `resonator_relup_v48` (`15.686 ms / 32 = 0.490 ms/trial`). However, MITM hash lookup requires exact clean composites and cannot operate directly under 15% bit-flip noise where `RESONATOR-RELU+` achieved `32/32`.
- AI-only self-audit (`ai_only_self_audit`); no independent human adjudication or production promotion.
