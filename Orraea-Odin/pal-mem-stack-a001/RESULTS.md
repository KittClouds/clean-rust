# PAL-MEM-STACK-A001 — Lean `PALINDROMIA`-on-Memory Matrix (`4 × 4 × 4`)

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `pal-mem-stack-a001`
- **Status:** `completed` | **Authority:** `proposed` | **Qualification:** `HOLD` | **Review:** `ai_only_self_audit`
- **Hardware / Scale:** Hephaestus RTX 3080 Vulkan 1.3 Compute — `64` cells (`4` Memory Substrates × `4` `PALINDROMIA` Stack Modes × `4` Attack Regimes) × `4,096` episodes/cell = **`262,144` episodes** in **`8.6 ms` wall** (`0.1 ms` GPU kernel).
- **Verification:**
  - `glslc` + `spirv-val` Vulkan 1.3: **PASS**
  - GPU↔CPU bit-exact parity (`pms_cpu_ref.odin` vs `pal_mem_stack_a001.comp`): **`0 / 4,096` mismatches**
  - Dual-run determinism root: **`0xb67867bcb548b476`** (bit-identical)
  - Clean-room Python oracle (`oracles/verify_pms.py`): **`PMS_ORACLE_OK=True`**
  - Pure integer discipline: `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; zero writes to `G:`; all frozen donors untouched.

---

## 1. Best Lean Spaghetti Options

| Tier | Config | Heal (`A1+A2+A3`) | `A1` 2-bit | `A2` 8-bit Burst | `A3` 12-bit Bypass | Silent Wrong | False Melt | Overhead | Mean Ops |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **#1 Lean 100%-Heal** | **`S3_PLAIN_MEM \| P3_MULTI_PAL_96B`** | **`100.0%`** | **`100.0%`** | **`100.0%`** | **`100.0%`** | **`0`** | **`0`** | `+48 B` | **`128`** |
| **#2 Single-Bank Hybrid** | **`S0_LIQUITSUGI_A002 \| P2_PAL_T2_REWIND`** | `33.3%` | `0.0%` | **`100.0%`** | `0.0%` | **`0`** | **`0`** | `+36 B` | `214` |
| **#3 Parity + Rewind** | `S1_QUANTSUGI_A002 \| P2_PAL_T2_REWIND` | `16.7%` | `0.0%` | `50.0%` | `0.0%` | **`0`** | **`0`** | `+40 B` | `124` |
| **#4 Ultra-Lean Guard** | **`S0_LIQUITSUGI_A002 \| P0_NO_PAL`** | `0.0%` *(drops)* | `0.0%` | `0.0%` | `0.0%` | **`0`** | **`0`** | **`+4 B`** | **`72`** |
| *Unprotected Control* | `S3_PLAIN_MEM \| P0_NO_PAL` | `0.0%` | `0.0%` | `0.0%` | `0.0%` | **`12,288`** | `0` | `+0 B` | `64` |
| *Parity-Only Trap* | `S1_QUANTSUGI_A002 \| P0_NO_PAL` | `0.0%` | `0.0%` | `0.0%` | `0.0%` | **`2,048`** | `0` | `+8 B` | `70` |

## 2. Key Takeaways & Honest Caveats
1. **`P3_MULTI_PAL_96B` (`FEISTEL2X2 + BBM + ROT90` 2-of-3 majority)** is leaner AND faster than single-bank CRC trial-healing (`128` vs `214` ops!) and heals **`100.0%`** of single-bank strikes (`0` silent wrong, `0` false melts).
2. **`S0_LIQUITSUGI_A002`'s rotated XOR-CRC** eliminates `S1_QUANTSUGI_A002`'s `2,048 / 12,288` 2-word silent parity collisions (`0` silent wrong across all 4 stack modes!).
3. **Honest Caveat:** In `P3_MULTI_PAL_96B`, single-bank attacks leave `BBM` and `ROT90` intact, so 2-of-3 majority succeeds by construction; simultaneous 2-bank corruption requires pairing with `SHA-256` / `CBWA v2.5` origin verification to avoid miscorrection.

## 3. Artifact Inventory (Client-Computed SHA-256)

| File | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraea-odin-target\pal-mem-stack-a001\pms_results.json` | 5,275 | `253b756d0bb13c8edaea53e01125173894093ac8c4f01e43fe21372b86a5b724` |
| `C:\orraea-odin-target\pal-mem-stack-a001\spv\pal_mem_stack_a001.spv` | 28,484 | `c765b0dbdeff595054a1641d597889c2ce530e6a4c8155fb9b1f914052e00c32` |
| `C:\orraea-odin-target\pal-mem-stack-a001\pal_mem_stack_a001.exe` | 466,944 | `159a10a74917a38c83704d654fc6389111976dee3a2eb560e1030583b67eeaab` |
| `Orraea-Odin/pal-mem-stack-a001/shaders/pal_mem_stack_a001.comp` | 9,439 | `3531e6da1f39c262bd3bb6411b73c28f5516f9db5f4af3767fe157abacc714f2` |
| `Orraea-Odin/pal-mem-stack-a001/src/pms_cpu_ref.odin` | 9,753 | `5097751d050461c216605d14b4e3914ed6c09bc0d9b1626909ba9e3c8ee40227` |
