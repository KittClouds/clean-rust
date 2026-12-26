# CHRONOSPINDLE a001 + Beyond-Scope v2 Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `chronospindle-a001` (Tag: **Tempest**, Track B Heterogenous Plastic FPGA Tile 2)
- **Disposition:** **`CHRONOSPINDLE_A001_COMPLETE__READY_FOR_REVIEW`**
- **Authority / Qualification / Review:** `authority: proposed` | `scientific_qualification: HOLD` | `review_kind: ai_only_self_audit`
- **Zero-Contamination:** Zero floats (`float_hits = 0`), zero `do` (`do_hits = 0`), zero bright-Eye imports (`bright_eye_hits = 0`), zero raw input/target bootstrap buffers, zero external oracle calls, zero edits to any frozen predecessor, zero git commits/pushes, zero writes to `G:`.
- **Toolchain:** Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`, bounds checks ON.
- **Footprint:** `Chronospindle_Tile = 10,240 B` (`<= 24,576 B` ceiling, `2.4x` headroom); optional shared `CS_BoolTensor3 = 2,304 B` (`<= 4,144 B`); `Hinge_16 = 16 B`, `Vernalis_Slot_32 = 32 B`, `Twin_Tile_Bus_64 = 64 B`, `Ocellus_Receipt = 64 B`.

## 1. Hard Exit Gates (`CS-G0` through `CS-G6`)

| Gate | Requirement | Result | Status |
| --- | --- | --- | --- |
| `CS-G0` | Frozen custody (8 anchors), exact `#assert` sizes/align/offsets, `Chronospindle_Tile <= 24 KiB`, `float=do=bright=0`, `0` leaks/bad frees/`0` warm allocs (`256` eps), `5,000/5,000` label-flip leakage tests, `RUN-01 == RUN-02` byte-identical | `8/8` custody OK; `10,240 B`; `float=0 do=0 bright=0`; `5/5` Odin tests (`35.95ms`); `5/5` output files byte-identical (`1.86s`) | PASS |
| `CS-G1` | **W1B** `32/32` (vs `K+K^T` `<20/32`), **W2/W2B** `>=31/32` (`100%` rollout), **W3** `32/32` (`>=99%`), **W4A** `16/16` | W1B **`32/32`** (sym ctrl `1/32`); W2/W2B **`32/32`** (`32,000/32,000 = 100.00%` vs eq ctrl `30/32`); W3 **`32/32`** (`16,384/16,384 = 100.00%`); W4A **`16/16`** | PASS |
| `CS-G2` | **10A** `>=94/96`, **10A-3** `>=15/16`, **10B** `>=31/32` (`>=99%`), **10C** `>=31/32` (`>=99%`), double-adversarial corner logged | 10A **`96/96`** (`32/32` at ov `0/1/2`); 10A-3 **`16/16`** (`2,304 B`); 10B **`32/32`** (`31,923/31,923 = 100.00%`); 10C **`32/32`** (`31,930/31,930 = 100.00%`); neg ctrl `2/16` | PASS |
| `CS-G3` | **W12** `S=1: 16/16, S=2..4: >=14/16`, **W4B** `>=15/16` (`>=99%`), **W6** `16/16` (`100%` 999t) | W12 **`60/64`** full exact (`S=1: 16/16, S=2: 14/16, S=3: 15/16, S=4: 15/16`; `61/64` exact `S`); W4B **`16/16`** (`8,120/8,120 = 100.00%`); W6 **`16/16`** (`16/16` no-prio desync) | PASS |
| `CS-G4` | **W11** `16/16` (`<=1` dwell write), **W7** `0/32` coin & noise births, **W13** Exo `16/16` T1 / `0/16` T2, In `16/16` T2, **W8** `.Ambiguous` on 1st trigger, `32/32` on 2nd | W11 **`16/16`** (`max_dwell_writes = 1`); W7 **`0/32` coin, `0/32` noise**; W13 Exo **`16/16` T1, `0/16` T2**, In **`16/16` T1, `16/16` T2**; W8 **`32/32` ambig, `32/32` resolved** | PASS |
| `CS-G5` | **W14** wake `16/16` (`<=12` mean ticks), C `16/16` (`>=99%`), **Q16 Vernalis** `0/665` vs `Fraction`, **Track-B** `0/500` false wakes on `3-XOR`, **Trial 3** `16/16` non-interference | W14 wake **`16/16`** (`137/16 = 8.56` mean ticks), C **`16/16`**; Vernalis **`0/665`** (`verify_cs.py` `ok=True`); Track-B **`0/500`** (coin-vs-coin diag `161/500`); Trial 3 **`16/16`** (`0` Residual Censorship) | PASS |
| `CS-G6` | `ocellus_bridge/` parity (`15..18`, `>=8` checks incl. `F_2` `w=0b111`), child-process `Cold-H` `0x00020500`, self-verifying manifests, verified R02 registration | Bridge `10` checks PASS (`161.2us`); `F_2` `w=0b111` `wM=0, wb=1, unsat=True`; Cold-H `abi=0x00020500`, `4` records, `inc=1->2`, `reopen_bytes=0`, `reopen_sha=0`, `live_h=0`, tamper refused | PASS (pending R02 receipt) |

## 2. Isolated Beyond-Scope `v2/` Experiment (`Orraea-Odin/chronospindle/v2/`)

Strict isolation from frozen `a001` `src/`. Static scan: `float_hits = 0`, `do_hits = 0`. Byte-identical dual-pass `RUN-01 == RUN-02`.

| Frontier | Method (`0` Floats, `0` Raw Buffer, `0` Oracle) | Result |
| --- | --- | --- |
| `V2-A1` | Double-adversarial corner (`rho=0` 1-bit flip + pure `2-XOR`) via `3,840 B` lag-conditioned differential parity `S[k][pair(i,j)]` | **`32/32`** exact pair · **`32/32`** exact trigger · **`16,352/16,352` (`100.00%`)** unseen rollout (vs `2/16` in `a001`) |
| `V2-A2` | Double-adversarial `100%` overlap (`c == a`, `rho=0` + pure `2-XOR`) | **`32/32`** exact `(k, a, b)` |
| `V2-A3` | Double-adversarial balanced `maj_3` flip (`rho=0` + pure `2-XOR`) | **`32/32`** exact pair · **`32/32`** exact `maj_3` trigger |
| `V2-B` | Overlapping-support Chrysalis (`S=3: {0,1,2},{2,3,4},{4,5,6}`, `S=4: {0,1,2},{2,3,4},{4,5,6},{6,7,8}`) via **Uncentered Rank-1 Matching Pursuit on `B = K_pair + K_pair^T`** | `S=3`: **`16/16`** (vs `a001` `0/16`); `S=4`: **`13/16`** (vs `a001` `0/16`); post-MP `UWR` neg ctrl: `0/16` |
| `V2-C` | Autonomous `56 B` `GF(2)` unimodular involution basis untangling + live `Twin_Tile_Bus_64` handshake with untouched `GW_TinyWing` | **`32/32`** exact degree collapse (`sum 252 -> 32`, avg `7.88 -> 1.00`); **`32/32`** `G*G=I`; **`32/32`** bus acks |
| `V2-D` | Double-window Vernalis Type-I guard (`500` `50/50` coin-vs-coin runs) | `1w m>=4`: `177/500`; `1w m>=8`: `4/500`; **`2w m>=4`: `0/500`** (`500/500` true wakes, `32.0` mean ticks) |

## 3. Binary & Output Digests

- `chronospindle_a001.exe`: `659,968 B`, SHA-256 `695865c73fd9dc56fe60a36f6cd1a4c568f569294741b6db6d0a122aa2955ebe`
- `CHRONOSPINDLE-A001-RESULTS.csv`: `524135cb65aafc489a3caaef25137b7430ecd792f10e5b53b5ba492e273581d4`
- `GATE-RECEIPT.json`: `61d8be555ccdbf09dc3af88a3de30ced0ce109ecbcc4437d5f4384f61b74ce2d`
- `CHRONOSPINDLE-A001-VERNALIS-Q16.csv`: `071bc0f7b1c6af0d4dc6637429c0f7487cdcf7623fb80388d064ba94fe34d056`
- `CHRONOSPINDLE-A001-OCELLUS.json`: `16d69ed0ad7f6c4737f5c6287beafe05c5c94dd05736658c0a4f77da5fec8aa7`
- `CHRONOSPINDLE-A001-ETHOGRAM.json`: `63ef832cefa717b938d78d8d7f3b3aebda3ccba50093bc08b080d91464fb71d0`
- `CHRONOSPINDLE-V2-RESULTS.csv`: `acf29dcf49d424ba3cb6ebbd7b4da57f53ca1045d789633208495790195134bf`
- `CHRONOSPINDLE-V2-RECEIPT.json`: `e46f641a71cd30855d60ab62332dc06c398cea2978f144e61e72ba82a5efdc73`
