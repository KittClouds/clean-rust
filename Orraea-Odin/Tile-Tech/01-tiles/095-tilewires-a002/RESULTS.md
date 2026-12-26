# `tilewires-a002` — Results (Mandatory Inheritance Amendment)

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `tilewires-a002` / `a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review kind:** `ai_only_self_audit`
- **Inheritance:** Strictly imports frozen `tilewires/src` (`a001`) directly — **zero** duplicated transport, routing, netlist compilation, DRC, or Tubulina repair machinery; **zero** edits to `tilewires/` or any frozen donor tree.
- **Hygiene scan (`src/*.odin`):** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- **Inherited `tilewires-a001` regression (`odin test ../tilewires/src`):** `3/3` passed in `481.1µs`
- **`tilewires-a002` unit tests (`odin test src`):** `5/5` passed in `661.4µs` (`0` leaks, `0` bad frees, `0` warm allocs)
- **Determinism (`run1 == run2`):** `tw2_raw.json` (`2,303 B`, SHA-256 `463fde8bae33f0842fb13e8ce147c6ba4a41836f4b22b8fc3c8100a78dd3ca20`)
- **Oracle (`verify_tw2.py`):** `TW2_ORACLE_OK=True`, `failed=[]` (`8/8` checks; `oracle_verify.json` `452 B`, SHA-256 `3209916dcb86a1c4f6921016a888ccecb90905e3ebb6867699ff76dc9a1d990e`)
- **Binary:** `C:\orraea-odin-target\tilewires-a002\tilewires_a002.exe` (`626,688 B`, SHA-256 `3a94e1639a5f288dfef25c565ef3fb502bfe5767af49d0c4d614f943e1e220bb`)
- **Final receipt root:** `0xdfd49f475225a381`

## 1. Per-Endpoint Memory Reduction & Immutable Anatomy

| Struct | Bytes (`a002`) | vs Monolithic `Tw_Adapter_State` (`7,744 B`) / `TileChip` (`290,176 B`) |
| --- | ---: | --- |
| `Tw2_Palindromia_Ep` | `80` | **`96.8×` smaller** |
| `Tw2_Holotsugi_Ep` | `112` | **`69.1×` smaller** |
| `Tw2_Physis_Ep` | `112` | **`69.1×` smaller** |
| `Tw2_Walsh_Ep` | `296` | **`26.2×` smaller** |
| `Tw2_Qst_Ep` | `384` | **`20.2×` smaller** |
| `Tw2_Cap_Ep` | `1,088` | **`7.1×` smaller** |
| `Tw2_Tubulina_Ep` | `2,176` | **`3.6×` smaller** |
| `Tw2_Holo_Ep` | `4,272` | **`1.8×` smaller** |
| `Tw2_Anatomy` (immutable blueprint) | `1,048` | **`276.9×` smaller** than `TileChip` (`290,176 B`) |

## 2. Live Persistent Cellular Chips (`16` ticks over inherited `tw.TileChip` + `tw.tw_run`)

| Chip | Tiles / Wires | DRC | Delivered | Refused (CRC / Fence) | Notes |
| --- | ---: | --- | ---: | ---: | --- |
| `QUANT_MEASURE_R0` | `4T / 3W` | `true` | `46` | `0 / 0` | `PHYSIS(r=0)->TUB->HOLO->CAP`: `tip_len=30`, `cap_pred=80` |
| `QUANT_MEASURE_R4` | `4T / 3W` | `true` | `46` | `0 / 0` | `PHYSIS(r=4)->TUB->HOLO->CAP`: `tip_len=2`, `cap_pred=66` |
| `SERPENT_CELL_4` | `4T / 5W` | `true` | `78` | `0 / 0` | `WALSH->QST->HOLO->CAP` |
| `SPIDER_CELL_4` | `4T / 12W` | `true` | `180` | `0 / 0` | 4-tile full mesh |
| `FANO_NEURO_7` | `7T / 14W` | `true` | `192` | `0 / 18` | `PG(2,2)` 7-organ tissue (18 legitimate cross-epoch fences after catastrophe) |

## 3. Amendment Verification (`18/18` Boolean Checks Passed)

- **Standalone parity & non-pass-through (`6/6`):** `cap_parity`, `walsh_parity`, `holo_parity`, `qst_parity` (resists spike `1`, holds `6`), `physis_parity` (exact $\mathbb{Z}[\zeta_8, 1/\sqrt{2}]$), `pal_rewind` (exact BBM inverse).
- **Honest failures & control ACKs (`3/3`):** `holotsugi_honest` (unwritten `UNKNOWN`, 1-bit flip heals `TRUE`, severe corrupt `CONTESTED`), `tub_refuse_bad_q` (refuses non-unitary `QUANT_PHASE` with `.REFUSED_QUANT_DOMAIN`), `ctl_honest` (all 8 endpoints return `false` for unsupported `.CREDIT` / `.GRAFT`).
- **Quantum-to-classical causality (`1/1`):** `causal_quant_to_cap` (`r0 tip=30, cap=80` vs `r4 tip=2, cap=66`, plus distinct `HOLOTSUGI` sheets).
- **Measurement-boundary & functional-port DRC (`5/5`):** `drc_unmeasured_rej` (`PHYSIS --AXON_CRC--> CAP`), `drc_qst_rej` (`PHYSIS --QUANT_PHASE--> QST`), `drc_ht_rej` (`PHYSIS --QUANT_PHASE--> HOLOTSUGI`), `drc_loop_rej`, `drc_port_factor_rej` (`CAP(.FACTOR_LAW) -> WALSH`).
- **Native animal ablations (`3/3` in CLI + `6/6` in unit tests):** `ablate_freeze_ok`, `ablate_sever_ok`, `ablate_organ_ok` (plus `set_delay`, `disable_repair`, `replace_organ` in `tw2_test.odin`).
