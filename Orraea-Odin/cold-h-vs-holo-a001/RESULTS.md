# `cold-h-vs-holo-a001` · Head-to-Head Results Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `cold-h-vs-holo-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Toolchain:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds checks ON)  
**Static hygiene (`src/*.odin`, `cli/*.odin`):** `float_hits=0 do_hits=0`  
**Unit tests:** `2/2` passed in `4.8954ms` (`ColdH_vs_Holo_Receipt_64` `64/64`, NaN-safe roundtrip, tamper refusal, `reopen_payload_bytes=0`)  
**Determinism:** `run1 == run2` [ch_raw.json](file:///C:/orraea-odin-target/cold-h-vs-holo-a001/run1/ch_raw.json) (`6,407 B`, SHA-256 `7b68c3941b980c46a773847adea62943f5399a6e5a58c819784b1a5614832ba6`)  
**Final receipt root:** `0x1055aa8f787ee6b3`  
**Oracle:** `CH_ORACLE_OK=True` (`7/7`, `failed=[]`, `sdm_ood_fp_observed={"rand":1,"adv":1,"of":128}`)  
**Frozen organs compared (zero edits):** `mnemosyne-bc01` (`a006`/`a007` + `cbwa-v2` `0x00020500`) vs `holo/src` (`1D_i32`, `Holo_SDM16`, `Holo_Hopfield`)

## B1 · Capacity Ladder (`1024`-bit pairs, `256 B` raw/pair)

| `N` | `Q` | `1D_i32` (`4,096 B`) | `SDM16` (`28,992 B`, 896b) | `HOP_EXP` (`256 B/pair`) | `CH_SEQ` (disk / floor B) | `CH_BKT` (skip / read chunks) |
| ---: | ---: | :---: | :---: | :---: | :---: | :---: |
| `8` | `8` | `8/8` | `8/8` | `8/8` (`2,048 B`) | `8/8` (`5,208` / `3,032`) | `8/8` (`8` / `8`) |
| `16` | `16` | `16/16` | `16/16` | `16/16` (`4,096 B`) | `16/16` (`9,720` / `5,368`) | `16/16` (`30` / `18`) |
| `32` | `32` | `31/32` | `32/32` | `32/32` (`8,192 B`) | `32/32` (`18,744` / `10,040`) | `32/32` (`117` / `43`) |
| `64` | `64` | `50/64` | `64/64` | `64/64` (`16,384 B`) | `64/64` (`36,920` / `19,512`) | `64/64` (`534` / `106`) |
| `128` | `64` | `24/64` | `64/64` | `64/64` (`32,768 B`) | `64/64` (`73,144` / `38,328`) | `64/64` (`1,069` / `147`) |
| `256` | `64` | `7/64` | `64/64` | `64/64` (`65,536 B`) | `64/64` (`145,592` / `75,960`) | `64/64` (`2,131` / `237`) |

- `reopen_payload_bytes=0`, `reopen_sha_checks=0` across every `COLD-H` archive.
- `CH_BKT` (bank-sorted chunks) skipped **`2,131/2,368` (`90.0%`)** of chunk reads at `N=256`, cutting query bytes `3,889,296 → 917,724 B` (`4.24×`).

## B2 · Noise Resilience (`N=64`, `0..35%` query bit flips)

| Noise | `1D_i32` | `SDM_rt` | `SDM_896` | `HOP_EXP` | `CH_EXACT` | `CH_FUZZY` (read / skip) |
| ---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `0%` | `25/64` | `64/64` | `64/64` | `64/64` | `64/64` | `64/64` (`116` / `524`) |
| `5%` | `14/64` | `64/64` | `64/64` | `64/64` | **`0/64`** | `64/64` (`116` / `524`) |
| `15%` | `7/64` | `64/64` | `64/64` | `64/64` | **`0/64`** | `64/64` (`116` / `524`) |
| `25%` | `0/64` | `64/64` | `61/64` | `64/64` | **`0/64`** | **`64/64`** (`116` / `524`) |
| `35%` | `0/64` | `60/64` | `20/64` | **`64/64`** | **`0/64`** | **`60/64`** (`117` / `523`) |

- All 4 misses of `CH_FUZZY` at `35%` noise match `SDM_rt = 60/64` (Hadamard-128 bucket misrouting); `HOP_EXP` (unrouted) hit `64/64`.

## B3 · Out-of-Distribution Rejection (`128` random + `128` adversarial Hadamard-header keys)

| Organ | Random FP (`of 128`) | Adversarial Header FP (`of 128`) |
| --- | :---: | :---: |
| `1D_i32` (`tau_sq=18`) | `0` | `0` |
| `SDM16` (`tau_sq=18`) | **`1`** | **`1`** |
| `HOP_EXP` (`thr=220`) | `0` | `0` |
| `CH_EXACT` | `0` | `0` |
| `CH_FUZZY` (`thr=220`) | `0` | `0` |

## B4 · Storage Corruption & Tamper Symmetry (`32` trials/zone; `det` = refused, `ok` = silent recall survival)

| Zone / Flip | `COLD-H` (`det/served`) | `1D_i32` (`det/ok`) | `SDM16` (`det/ok`) | `HOP_EXP` (`det/ok`) |
| --- | :---: | :---: | :---: | :---: |
| `hdr_1bit` | **`32 / 0`** | `0 / 1` | `0 / 16` | `0 / 32` |
| `idx_1bit` | **`32 / 0`** | `0 / 3` | `0 / 16` | `0 / 32` |
| `pay_1bit` | **`32 / 0`** | `0 / 3` | `0 / 17` | `0 / 32` |
| `pay_lsb` | **`32 / 0`** | `0 / 12` | `0 / 32` | `0 / 32` |
| `pay_msb` | **`32 / 0`** | `0 / 0` | `0 / 0` | `0 / 32` |
| `burst_64b` | **`32 / 0`** | `0 / 0` | `0 / 2` | `0 / 32` |
| `burst_256b` | **`32 / 0`** | `0 / 0` | `0 / 11` | `0 / 32` |

## B5 · Overwrite, Ghost & History Audit (`N=32`, `8` overwrites, `24` untouched)

| Mode | `COLD-H` | `HOP_EXP` | `SDM16` (blind write) | `1D_i32` (proj. delta) |
| --- | --- | --- | --- | --- |
| `age0_fresh` | `8/8`, `g=0`, `unt=24/24`, **`hist=true`** | `8/8`, `g=0`, `unt=24/24` | `3/8`, `g=5`, `unt=24/24` | `8/8`, `g=0`, `unt=24/24`, `gd=657,352` |
| `age10_decayed` | `8/8`, `g=0`, `unt=24/24`, **`hist=true`** | `8/8`, `g=0`, `unt=24/24` | `8/8`, `g=0`, `unt=24/24` | `8/8`, `g=0`, `unt=17/24`, `gd=1,883,668` |

## B6 · Temporal Stress (`1,024` sequential writes, `VdC k=6` on `i32`/`SDM16`)

- **Bytes:** `1D_i32 = 4,096 B` · `SDM16 = 28,992 B` · `HOP_EXP = 262,144 B` · `COLD-H = 580,536 B` disk (`floor = 302,008 B`, `147` chunks, `reopen_bytes = 0`).
- **Recall by lag (`8, 32, 64, 128, 256, 512`):** `1D_i32`: `[1,0,0,0,0,0]` · `SDM16`: `[1,1,0,1,0,0]` · `HOP_EXP`: `[1,1,1,1,1,1]` · `COLD-H`: **`[1,1,1,1,1,1]`** (`read=9–11`, `skip=136–138` of `147` chunks).

## B7 · Latency Sidecar (`run1/ch_timing.json`, `N=256`, `Q=256`, `.Buffered_OS_Cached`)

- `COLD-H`: write `3,185 us`, reopen `5,553 us`, query no-cache `16,622 us` (`3,716,472 B`), query LRU-32 **`6,626 us`** (`792` cache hits).
- `1D_i32`: write **`51 us`**, query `501,586 us`.
- `SDM16`: write `67 us`, query `82,539 us`.
- `HOP_EXP`: write `72 us`, query `224,225 us`.
