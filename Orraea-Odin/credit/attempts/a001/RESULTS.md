# CREDIT-a001 — Native Zero-Backprop, Zero-Float Local Credit Tile

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `credit-a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0` (`ocellus_slots=0`, Cold-H ABI `0x00020500`)
- **Hygiene:** `CRD_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0`
- **Unit tests:** `Finished 3 tests in 2.702ms. All tests were successful.`
- **Binary:** `C:/orraea-odin-target/credit/a001/credit_a001.exe` (`562,688` B, SHA-256 `57aaf8d93cfb85ea9e458496f2eb7ae701d01268dac75664ecb9e95f59c8bab8`)
- **Determinism:** `CRD_DET_OK` (`CRD-A001-RECEIPT.json`, SHA-256 `59468fddd2b977618b47aebb0a4b34738423087f03ecc0c2d8396f18c59dc6e0`)

## ABI Layout (`#assert`)

| Struct | Size | Alignment | Notes |
| --- | ---: | ---: | --- |
| `Crd_Mother_64` | `64 B` | `64` | `CRD_MAGIC=0x43524431`, `abi=0x00020500`, `ocellus_slots=0`, `lut_bytes=64`, `pins6_bytes=32` |
| `Crd_Receipt_64` | `64 B` | `64` | Belnap verdict, metric summary, CRC-32 |
| `Crd_State_64` | `64 B` | `64` | VdC clock, calm streak, stiffness units, PINS6/RNG state |
| `PINS6_Schmitt_32` | `32 B` | `1` | Dual-sided `i4` Schmitt nibble bank (64 nibbles/slot) |

## Native Results (`CRD-A001-RECEIPT.json`)

| Suite | Metric | Value |
| --- | --- | --- |
| `lc1_idfa_256` | Clean / Noise-10% / LastSkip | `224/256` (`87.5%`) / `155/256` (`60.5%`) / `13.28%` (`1328 bp`) |
| `lc1_iff_256` | No-norm (joint / dir) -> RMSNorm (joint / dir) | `172/205` -> `215/216` (`84.0% / 84.4%`) |
| `lc2_ipc_gs` | Gauss-Seidel `iPC` error / `mono_viols` | `9738 -> 6453` / `mono_viols=0` |
| `lc3_pins6_8192` | `perf15` buggy vs Schmitt / `cold25` Schmitt | `55` (`219` writes) vs `64` (`0` writes) / `64` (`34` writes) |
| `lc4_shared_abc_8seeds_bp` | Unconstrained vs `meta_vdc` (`A_pre, A_ret, B, C` bp) | `[10000, 5966, 9980, 9941]` vs `[10000, 7558, 9677, 9414]` |

## Benchmarks (`CRD-A001-BENCH.csv`, single-host wall-time)

- `lc1_idfa_and_iff`: `252,776,400 ns`
- `lc4_shared_8seeds_abc`: `166,448,900 ns`

## Cold-H Persistence & Tamper Check (`abi=0x00020500`)

- Digest: `07b43d51e2f2a8fa` across `H=0` (`inc_w=1, inc_r=2`), `H=1` (`inc_w=2, inc_r=3`), `H=32` (`inc_w=33, inc_r=34`).
- `reopen_bytes=0`, `sha_checks=0`, `handles=0`.
- Tamper detected (`snap_ok=false`) for `H=0`, `H=1`, `H=32`.
- Byte-flip CLI refusal: `CRD_COLD_BYTEFLIP_REFUSED exit=4`.

## Caveats & Boundaries

- Exploratory single-host AI-only self-audit; no external human adjudication or production promotion.
- `lc4` metaplasticity improves task-A retention (`59.66% -> 75.58%`) with modest plasticity cost on B (`99.80% -> 96.77%`) and C (`99.41% -> 94.14%`).
- Upstream file `Pasted text(20261222-203311).txt` was not on disk; built from inline specs and math provided in the commission.
