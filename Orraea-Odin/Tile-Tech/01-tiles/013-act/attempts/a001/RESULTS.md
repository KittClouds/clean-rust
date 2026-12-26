# ACT · `act-a001` (Tile 02 · The Nonlinear Computational Cell) Closeout

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `act-a001` (foundational baseline, preserved separately from `act-omega-v2`)
- **Platform:** AMD Ryzen 7 5800X3D · Odin `dev-2026-12-nightly:709b1cf` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`, bounds checks ON)
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit` (`reviewers: []`)
- **Hygiene & Custody:** `ACT_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`; `ocellus_slots_allocated = 0`; `13/13` watched frozen dirs unchanged (incl. `synapse/src`, `synapse/v2`, `vitalis/src`, `aether_mnemosyne/src`, `ocellus_abi_v2`, `cbwa-v2/src`, `mnemosyne-bc01/src`); `0` warm heap allocs in composed RMQ path.

## Acceptance Gates (`G00`–`G18`)

| Gate | Verified Result | Status |
| --- | --- | --- |
| `G00` / `G01` | `Act_Interval_16 = 16 B`, `Act_Receipt_64 = 64 B`, `Act_Mother_64 = 64 B`, `Act_PWL_Table_32 = 32 B`, `Act_Flex_Packed_48 = 48 B`, `ROM wire = 48 B`; `0` floats/`do`/bright-eye, `0` new Ocellus slots | **PASS** |
| `G02`–`G05` | Full **`65,536`** Q8.8 domain verified against external Python `math.exp`/`math.erf` reference: **`SiLU max_ulp = 3` (`ssq=1,640`, `f(0)=0`, `f(-32768)=0`, `|-32768|=32768`)**, **`GELU max_ulp = 1` (`ssq=262`, `f(0)=0`, `f(-32768)=0`)**, `scalar_mismatches = 0` | **PASS** |
| `G06` | Multiplier-free `FlexPWL` (`48 B` packed: `16 B` base + `16 B` dict + `16 B` pair IDs; actual shift/add/sub/zero dispatch): `dict = 12` (SiLU) / `13` (GELU), `max_diff = 3/3` Q8.8 ULP vs PWL | **PASS** |
| `G07` | Full-width `i64` `SwiGLU` / `GeGLU`: `4,096/4,096`, `0` product errors, `0` unexpected saturations | **PASS** |
| `G08` / `G09` | Exact orthogonal product grids (`4×4=25`, `8×8=81`, `16×16=289` → **`395/395`, `0` mismatches**); Sobol 64-bit `max_err = 135 / 4,096 (3.296%)` vs correlated negative control **`1,024 / 4,096 (25.0%)`** | **PASS** |
| `G10` / `G11` | Dip-aware block-64 RMQ (`4 KiB` min/max table) vs naive endpoint-only negative control: **`naive_fails = 1,363/2,000`** vs **`dip_aware_fails = 0/2,000`**; 4-corner outward-rounded `BOUND_PRODUCT` | **PASS** |
| `G12` | `BOUND_REAL` explicitly retained as **`HOLD_ANALYTIC_DERIVATION_ONLY`** (never conflating sampled agreement with a formal real proof) | **HOLD (honest)** |
| `G13` | Composed `SYNAPSE → ACT → SYNAPSE` 8-lane gated network (`1,200` nets): **`0/1,200` mismatches**, **`0` soundness errs**; `random = 0%`, `cancellation = 0%`, **`large_margin = 36.00%`** (`1,024/1,600`, `stops = [0, 0, 176, 224, 0]`) | **PASS** |
| `G14` | Framed `48 B` wire serialization + **`6/6`** malformed rejections (`Truncated`, `Bad_Magic`, `Bad_Version`, `Bad_Kind`, `Bad_CRC`, `Bad_Zero_Preserve`); child-process `Cold-H` (`0x00020500`) `H0/H1/H32` `ok=true`, tamper `mom_ok=false`, byte-flip `exit=4`; dual-pass `RUN-01 == RUN-02` | **PASS** |
| `G15`–`G18` | `4/4` `odin test` (`3.1465 ms`), `9/9` `verify_act.py` (`0` mismatches), `RUN1_WALL_MS = 214.44 ms`, `13/13` frozen dirs unchanged; see [ECONOMICS-AND-NEGATIVE-RESULTS.md](ECONOMICS-AND-NEGATIVE-RESULTS.md) | **PASS** |

**Terminal Disposition:** `ACT_A001_COMPLETE__READY_FOR_REVIEW` · **`Qualification: HOLD`** · **`Authority: proposed`**.
