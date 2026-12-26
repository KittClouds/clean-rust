# HEPAR-a001 — Native Zero-Float, Zero-Div-Core Liver Tile

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `hepar-a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0` (`ocellus_slots=0`, Cold-H ABI `0x00020500`)
- **Hygiene:** `HPR_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0`
- **Unit tests:** `Finished 3 tests in 1.2817ms. All tests were successful.`
- **Binary:** `C:/orraea-odin-target/hepar/a001/hepar_a001.exe` (`533,504` B, SHA-256 `5d81ef1a19827217f5fdf5fe44034ce23fa7fb01f5326ee7c1adc5912b41bcae`)
- **Determinism:** `HPR_DET_OK` (`HPR-A001-RECEIPT.json`, SHA-256 `f30097663d60c6910adeeae18145b2233ecdf00780f476dfd4d4dccb887202cf`)

## ABI Layout (`#assert`)

- `Hpr_Mother_64` (`64 B`, `#align(64)`): `HPR_MAGIC=0x48505231`, `abi=0x00020500`, `ocellus_slots=0`, `active_cap=3`, `famine_cap=2`, `archive_bytes=32`, `fee_echo=24`.
- `Hpr_Receipt_64` (`64 B`, `#align(64)`): twin costs, `echo_ret512`, `dir_ret512`, `bandit_wins_256`, exact bounds `[5/86, 428/451]`, CRC-32.
- `Hpr_State_64` (`64 B`, `#align(64)`): lifetimes, wakes, rent, 3-way regen counters.

## Native Results (`HPR-A001-RECEIPT.json`, 128 seeds/world, SplitMix64 RNG)

- **`retained_512`:** `direct=0/512`, `echo=512/512` (exact match to P02).
- **`twins_128`:** `128/128` exact prefix & cost matches (`rec50=389`, `pin50=642`, `shelf50=237`, cross-multiplied bounds `5/86 < p < 428/451`).

| World | `Direct` | `Echo` | `Cheap` | `Shelf` | `Guard` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `Banquet` | `234.00` | `258.00` | `240.00` | `254.00` | `254.00` |
| `Poison` | `372.39` | `628.21` | `610.21` | `392.39` | `392.39` |
| `Spring` | `190.00` | `1084.00` | `1066.00` | `210.00` | `210.00` |
| `Garden` | `823.00` | `759.00` | `741.00` | `796.00` | `821.00` |
| `Parasite` | `344.00` | `398.00` | `380.00` | `364.00` | `364.00` |
| `Useless` | `588.00` | `236.00` | `218.00` | `264.00` | `264.00` |
| `Theseus` | `396.00` | `341.07` | `323.07` | `363.28` | `362.39` |
| `Famine` | `519.50` | `809.09` | `791.09` | `817.10` | `596.76` |

- **Failed Bandit Repro (73,728 choices):** `wins=1/256` (`stable_half=263.58/236.90`, `slow=251.12/236.83`, `fast=274.78/236.83`, `all_eight=445.88/427.39`; Python P02 MT RNG gave `0/256`).

## Benchmarks (`HPR-A001-BENCH.csv`, single-host wall-time)

- `worlds_8x128_and_512`: `6,258,300 ns`
- `failed_bandit_73728`: `49,825,700 ns`

## Cold-H Persistence & Tamper Check (`abi=0x00020500`)

- Digest: `7f9562ffa5592470` across `H=0` (`inc_w=1, inc_r=2`), `H=1` (`inc_w=2, inc_r=3`), `H=32` (`inc_w=33, inc_r=34`).
- `reopen_bytes=0`, `sha_checks=0`, `handles=0`.
- Tamper detected (`snap_ok=false`) for `H=0`, `H=1`, `H=32`.
- Byte-flip CLI refusal: `HPR_COLD_BYTEFLIP_REFUSED exit=4`.

## Provenance & Caveats

- Upstream `D:/1Download/HEPAR_P02` left untouched.
- Note minor RNG difference vs P02: Odin uses SplitMix64 with identical seed integers (`51000..`, `62000..`, `70000..`, `88000..`), explaining small stochastic deltas on `Poison`/`Theseus`/`Famine` and `1/256` vs `0/256` on the failed bandit repro.
- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
