# DO-CALC-a001 — Native Zero-Float, Zero-Div-Core Causal Intervention Tile

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `docalc-a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0` (`ocellus_slots=0`, Cold-H ABI `0x00020500`)
- **Hygiene:** `DCL_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0`
- **Unit tests:** `Finished 3 tests in 1.7351ms. All tests were successful.`
- **Binary:** `C:/orraea-odin-target/docalc/a001/docalc_a001.exe` (`530,944` B, SHA-256 `5116de13ba3e3390f64d0326a37fea26673e22267152200cc9116244bba93635`)
- **Determinism:** `DCL_DET_OK` (`DCL-A001-RECEIPT.json`, SHA-256 `ffb14526a27285f5027de2be99ce9c7c1d0d40ad6d3bcbd7418e7cc6818a8438`)

## ABI Layout (`#assert`)

| Struct | Size | Alignment | Notes |
| --- | ---: | ---: | --- |
| `Dcl_Mother_64` | `64 B` | `64` | `DCL_MAGIC=0x44434C31`, `abi=0x00020500`, `ocellus_slots=0`, `max_nodes=16`, `max_card=6` |
| `Dcl_Receipt_64` | `64 B` | `64` | Belnap verdict, bug1..4 proof fields, DC2/DC3/BP/Narcissus counts, CRC-32 |
| `Dcl_State_64` | `64 B` | `64` | Eval/intervention counters, firewall root/dream/taint counters, RNG state |
| `Dcl_Gate_16` | `16 B` | `16` | `lut: u64`, `srcs: [6]u8`, `flags`, `reserved0` |
| `Dcl_Cut_Guard_16` | `16 B` | `16` | `mask: u64`, `val: u64` |

## Native Results (`DCL-A001-RECEIPT.json`)

| Check | Buggy Draft | Fixed `DO-CALC` |
| --- | --- | --- |
| `dc1_banzhaf_mm_384` | — | **`0/384`** exact vs brute-force |
| `dc1_volterra` | — | `xor=0`, `and=16`, `mux_sa=16`, `or11_card=2` |
| Bug 1 · Self-Volterra `(AND,0,0)` | `16` (leaks Banzhaf) | **`0`** exact |
| Bug 2 · `OR3(1,1,1)` flip set | `card=0` (false constant) | **`card=3`, `count=1`, `mask=7`** (`0b000111`) |
| Bug 3 · Exogenous root clamp | `32/64` (ignored) | **`64/64`** exact |
| Bug 4 · CUT unmasked dirty bit | `bit7=1` (corrupted) | **`bit7=0`, `bit6=1`** exact |
| `dc2_confounder` | — | `obs=28/32`, `mutilate1=32/64`, `mutilate0=32/64` |
| `dc3_backup_cause_pn_ps` | — | `[8, 24, 8, 16]` |
| `balke_pearl_pn_bounds` | — | `[0/16, 16/16]` (refuses false certainty) |
| `narcissus_firewall` | — | `100` dreams -> `0` dream roots; `2x` physical root `42` -> `1` root (`dup_hits=1`) |

## Benchmarks (`DCL-A001-BENCH.csv`, single-host wall-time)

- `dc1_banzhaf_384`: `11,100 ns`
- `eval4096_scalar_causal`: `164,600 ns`
- `eval4096_anf_causal`: `25,300 ns` (`6.5x` faster on 4 causal gates, exact parity verified)

## Cold-H Persistence & Tamper Check (`abi=0x00020500`)

- Digest: `4bb350a761b748e1` across `H=0` (`inc_w=1, inc_r=2`), `H=1` (`inc_w=2, inc_r=3`), `H=32` (`inc_w=33, inc_r=34`).
- `reopen_bytes=0`, `sha_checks=0`, `handles=0`.
- Tamper detected (`snap_ok=false`) for `H=0`, `H=1`, `H=32`.
- Byte-flip CLI refusal: `DCL_COLD_BYTEFLIP_REFUSED exit=4`.

## Caveats

- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
- Tile 9 (`DO-CALC`) is self-contained; coupled `T9 x T10` interventional minimax-halving DAG planner runs in `forage-omega-v2` (cross-tile companion).
