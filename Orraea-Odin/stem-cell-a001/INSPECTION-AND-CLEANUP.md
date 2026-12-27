# STEM-CELL-A001 · Mandatory Inspection & Cleanup Receipt

- **Campaign / Attempt:** `stem-cell-v01` / `stem-cell-a001`
- **Standing:** `proposed` · `HOLD` · `ai_only_self_audit`

## 1. What Was Inspected
- **Predecessor Notebook Readback:** Fetched `lacey-first-bit-act1-20261226` (`r-orraenix-5022d71d9101d187f3670540de86306390b848f2d2253944e33979f913bb58ec`) via ORRÆNIX Workbench R02 (`website-agent.json`) and verified exact payload readback (`994 B`, SHA-256 `fc2c0ca48d163b7ca840c5ba08a8d041ae2fe18227bee6684ce3e39d05731ed0` matched `payload_digest`).
- **Live GMN Source Audit (`Orraea-Odin/gmn-a001/src/`):** Read `gmn_types.odin`, `gmn_pool.odin`, `gmn_mesh.odin`, and `gmn_suite.odin`. Cataloged every persistent state variable in `Gmn_Pool`:
  - `kh[256]`, `kv[256]`, `kz[64]` (`u32`, active range `[k_min=2, k_max=112]`, `16×16` 2D pool has `480` active edges = `3,360` packed 7-bit / `15,360` raw `u32` persistent bits).
  - `u[256]` (`u32`, `8,192` volatile wave bits — explicitly flushed to `0` and verified `pool_wave_sum == 0` before every frozen evaluation query).
  - Verified `0` TwinTsugi code or imports anywhere in `stem-cell-a001` (`twintsugi_hits = 0`).
- **Donor Immutability Audit:** Verified `gmn-a001` against `gmn-a001/ARTIFACT-MANIFEST.json` — all `10/10` source/receipt/binary manifest files SHA-256 unchanged (`0` edits).
- **Anti-Leakage & Hidden-Memory Audit:** Audited every procedure in `src/sc_rules.odin` and `src/sc_suite.odin`:
  - Identical initial cell state `m = 0` across every population.
  - Strict `m &= bit_mask_u16(b)` masking after every cell state update (zero hidden extra bits).
  - Zero task IDs, zero target masks inside cell rules, zero exhaustive search disguised as local learning.
  - Zero pre-eval wave leaks (`total_wave_leaks = 0`), zero frozen eval scars (`total_eval_scars = 0`), exact integer conservation (`max_lerr = 0`, `total_neg_clamps = 0`).

## 2. Defects Discovered & Repaired During Implementation
1. **Truth-Table Bit-Order Preflight Catch:** Initial exploratory script checked `0x69` (even parity / XNOR) instead of `0x96` (odd parity `x0 ^ x1 ^ x2`). Corrected to `SC_TGT3_PARITY = 0x96`, `SC_TGT3_NPARITY = 0x69`, `SC_TGT3_MAJORITY = 0xE8`, `SC_TGT3_MUX = 0xCA` before writing Odin.
2. **GMN 2D Channel Bleed Preflight Catch:** Driving `u_carve = 1024` across 2-row spacing bled vertically into `row + 2` (`adj_K = 30`). Lowered carving pulse to `u_carve = 512` and widened layout to `8` channels on `16×16` with `3` empty guard rows and `5` empty guard columns, achieving **`max_off_rx = 0`** (exact zero crosstalk) and `min_on_rx = 300`.
3. **Orthogonal Control & Catastrophic-Forgetting Test Assertions:** First `odin test` caught two imprecise test expectations: `MAJORITY (0xE8)` has Hamming distance `6` (not `4`) from `PARITY (0x96)` → switched orthogonal negative control to exact distance-`4` `MUX (0xCA)` (`4/8`); and wiping `PARITY` to learn `~PARITY` yields exact **`0/8`** retention on `PARITY` (worse than `4/8` chance!) → updated test and oracle assertion to exact `0/8`.
4. **CLI JSON Formatting:** Odin `fmt.sbprintf` interpreted `{` as a format verb; replaced JSON opening braces with `strings.write_byte(&b, '{')` / `strings.write_string` and re-verified clean JSON parsing via Python 3 oracle.

## 3. Experiments Rerun After Final Repairs
- Static hygiene scan: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 twintsugi_hits=0`
- `odin test`: **1/1 PASS** (`1.51 s`, `0` memory leaks)
- Dual-pass release runs (`run1`, `run2`): byte-identical `4,281 B` (`sha256:1890980a53500151259c1d020c16c23fafe8f68fd192c0c1a0d736f23267dbc0`, `origin_root = 0x611ae5addafe3268`)
- Independent Python 3 oracle (`oracles/verify_sc.py`): **`STEM_CELL_A001_ORACLE_OK = true` (6/6 checks)**

## 4. What Remains Unresolved / Open
- Scientific qualification remains **`HOLD`** (`ai_only_self_audit`, no independent human adjudication).
- `SC-G1` exhaustive `k = 3` (`256`-function) sweep was run exhaustively on isolated cells and `Ref_Sub` (`256/256`) and on the `3` canonical `SC-G5` benchmarks (`PARITY`, `MAJORITY`, `MUX`) + all `16` `k = 2` functions on live GMN; running all `256` `k = 3` targets on live GMN is straightforward (~`5 s`) if requested in `a002`.
- Order-independent `1`-bit regulation on *living adaptive* GMN without a second lock bit remains an open structural boundary (`b = 1` vs `b = 2` consolidation seam); testing stochastic or refractory multi-pass consolidation is left for future work.
