# `tilewires-a001` — Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `tilewires-a001` / `a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review kind:** `ai_only_self_audit`
- **Toolchain:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds checks ON)
- **Hygiene scan (`src/*.odin`):** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- **Unit tests (`odin test src`):** `3/3` passed in `392.7µs` (`0` leaks, `0` bad frees, `0` warm steady-state allocs)
- **Determinism (`run1 == run2`):** `tw_raw.json` (`1,450 B`, SHA-256 `d9036435dee4c2a946f064fa28336ef1fc02a2a4157cf4a39231e689eb371789`)
- **Independent Python 3 stdlib oracle:** `TW_ORACLE_OK=True`, `failed=[]` (`6/6` checks, `oracle_verify.json` `366 B`, SHA-256 `ce2545f619115247413b419c3f23ca553a73d6836cfceb62e174962f29b40cf2`)
- **Final receipt root:** `0x3f8e8a9a919eeac2`
- **Binary:** `C:\orraea-odin-target\tilewires-a001\tilewires.exe` (`575,488 B`, SHA-256 `76c57c640b73d0bfd0c7dce49ac27c953cd48dd634514e6c15e54fe681e3164f`)

## 1. Chip-Design Netlist Demos (`tw_run`, `16` ticks)

| Chip | Tiles / Wires | DRC | Delivered | Dropped (Dormant) | Refused (CRC / Fence / Dup / Backp) | Digest | Root |
| --- | ---: | --- | ---: | ---: | --- | --- | --- |
| `SPIDER_4` | `4T / 12W` | `true` (`e=0 w=0`) | `180` | `0` | `0 / 0 / 0 / 0` | `0xbc8d4e3d61951871` | `0x7d5d0eee7b3c353b` |
| `SERPENT_4` | `4T / 5W` | `true` (`e=0 w=0`) | `78` | `0` | `0 / 0 / 0 / 0` | `0xa156f8b129a5b5ff` | `0xf1fdd35bdb2fca4c` |
| `FANO_PG22` | `7T / 14W` | `true` (`e=0 w=0`) | `210` | `0` | `0 / 0 / 0 / 0` | `0x4bf11f523f88163d` | `0x2ba013af739f3205` |
| `QUANT_BRIDGE_CHIP` | `4T / 3W` | `true` (`e=0 w=0`) | `61` | `0` | `0 / 0 / 0 / 0` | `0x78499bbbff0baf4d` | `0x262a794a9cc8d0f2` |

`QUANT_BRIDGE_CHIP` connects `PHYSIS [.QUANT]` → (`QUANT_PHASE`, `width=2`, `delay=1`) → `TUBULINA-V2 [.QUANT|.QUANT_BRIDGE]` → (`TUBULINA_REWIND`, `width=1`, `delay=1`) → `HOLOTSUGI [.SELF_MENDING|.QUANT_BRIDGE]` → (`AXON_CRC`, `width=1`, `delay=0`) → `CAP`.

## 2. Seam Repair & Negative DRC Checks

| Check | Result | Meaning |
| --- | --- | --- |
| `drc_loop_rejected` | `true` | `tw_compile` rejects zero-delay combinational cycle (`ERR_ZERO_DELAY_LOOP`). |
| `drc_qst_quant_rejected` | `true` | `tw_compile` rejects direct `QUANT_PHASE` wire into `QST` (`quant-inspired`, not `.QUANT`). |
| `dendrite_slot_roundtrip` | `true` | Lossless `Dendrite_Slot_32` ↔ `Axon_Packet_64` pair packing & CRC32 verification. |
| `tub_tau_quiesce_ok` | `true` | `Command.deploy_tau_quiesce` plants Tau barricade on `Track` and emits Axon `.QUIESCE`. |
| `tub_catastrophe_detach_fence` | `true` | Tip catastrophe syncs `Tip.tip_len -> track_set_tip`, detaches stranded motor, emits `.FENCE`. |
| `tub_1flip_rewind_ack` | `true` | `tb2.log_repair` rescues single-bit flip and emits `.ACK` (`TW_BELNAP_TRUE`). |
| `tub_2same_refused_contested` | `true` | Two flips on same tick are refused with `.FENCE` + `TW_BELNAP_CONTESTED` (zero silent wrong). |

## 3. `Tile-Tech` Catalog & Quantum Tagging

- Added 4 non-destructive NTFS directory junctions (`top_level: 90 -> 94`, `total_junctions: 153 -> 157`):
  - `091-catbox` → `catbox` (`13` `.odin`)
  - `092-tubulina` → `tubulina` (`15` `.odin`)
  - `093-tubulina-v2` → `tubulina-v2` (`15` `.odin`)
  - `094-tilewires` → `tilewires` (`6` `.odin`)
- Tagged **`quant`** (`9` entries): `007-spectre`, `071-physis`, `072-entropia`, `073-epr`, `074-anamnesis_kodi`, `02-eye-tiles/eye_10_quantum_mind`, `091-catbox`, `092-tubulina`, `093-tubulina-v2`.
- Tagged **`quant-inspired`** (`3` junctioned + `1` donor note): `075-qst`, `076-lst-qst-vk`, `044-zenia-r1`, plus `qst-v3` (unjunctioned donor).
- Tagged **`axon_api: tilewires-v1`** (`8` shipped reference adapters): `cap-frozen`, `walshveil`, `holo`, `qst`, `holotsugi` (donor), `palindromia`, `tubulina-v2`, `physis`.
- Left `meiosis-a001`, `morphogen-evo`, `morphogen-evo-a002`, and all frozen donor source trees untouched.

## 4. Artifact Inventory

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| `TW-A001-SOURCE-MANIFEST.json` | `1,427` | `3c1531350d68d2608704fa80ed742b04842f6573ab5933db2da71737ec3746ce` |
| `C:\orraea-odin-target\tilewires-a001\tilewires.exe` | `575,488` | `76c57c640b73d0bfd0c7dce49ac27c953cd48dd634514e6c15e54fe681e3164f` |
| `C:\orraea-odin-target\tilewires-a001\run1\tw_raw.json` | `1,450` | `d9036435dee4c2a946f064fa28336ef1fc02a2a4157cf4a39231e689eb371789` |
| `C:\orraea-odin-target\tilewires-a001\run2\tw_raw.json` | `1,450` | `d9036435dee4c2a946f064fa28336ef1fc02a2a4157cf4a39231e689eb371789` |
| `C:\orraea-odin-target\tilewires-a001\oracle_verify.json` | `366` | `ce2545f619115247413b419c3f23ca553a73d6836cfceb62e174962f29b40cf2` |
