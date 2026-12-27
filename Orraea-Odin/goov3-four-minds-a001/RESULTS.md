# GOOV3-FOUR-MINDS-A001 — Results

- **Campaign:** `goov3-four-minds-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Live Unmodified Donors Welded Inside Live GOO V3 (`tilewires-a003` + `gmn-a001` + `tilewires`):**
  - `GW`: `glasswing-phoenix-a001` (`PHX_WingV3`)
  - `PW`: `phantomwing-a003` (`pw4_compile_6wire`)
  - `MM`: `mimesis` (`mim.meet`, `mim.answer`, `mim.face`)
  - `SL`: `synapse_law/a002` (`synapse_a002` bitplane dyadic-2 SwiGLU, 2-layer XOR, compaction, LoRA fold, Top-2 MoE, interval audit, Feistel reversibility & F1 credit repair)

## Build, Hygiene & Verification Summary

- **Static scan (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
- **`odin test`:** **2/2 PASS** (`1.90 s`, `0` memory leaks)
- **Binary:** `C:\orraea-odin-target\goov3-four-minds-a001\goov3_four_minds_a001.exe` (`144.30 ms`, `det_ok=true`, `all_ok=true`, `combos_ok=15/15`, `max_abs_lerr=0`, `origin_root=0x544c0b61963d25a5`)
- **Pure-Python Oracle:** `GOOV3_FOUR_MINDS_A001_ORACLE_OK = true`, dual-run JSON SHA-256 `66b76a1d47b493fb9e18b2141f950b927e3394131b075fc7d7c7e7b52fef9368`

## Complete 15-Combo Combinatorial Scoreboard (`C01`–`C15`)

### Part A — All 6 Pairwise Combos Inside Live GOO V3 (`C(4,2) = 6`)

| ID | Combo & Physical GOO V3 Medium | Key Measured Outcomes | Conservation | Pass |
| --- | --- | --- | --- | :---: |
| **`C01`** | `GW → GOO_CLAD → PW` | `gw_bank=12`, `4/4` packed stealth packets (`0` scars); `PW` reconstructs `GW` XOR (`0x6666666666666666`) with `0` clean err (`48/64`) and `0` 1-bit-poison err | `lerr = 0` | PASS |
| **`C02`** | `GW → GOO_PORE → MM` | `16/16` confident words delivered, `16/16` sub-threshold noise bursts blocked by `K=2→64` membrane; `MM` clones `GW` `2/2 SURE`, `0` mistakes (`2,843` pokes, `face=0x8b840a4e291bd684`) | `lerr = 0` | PASS |
| **`C03`** | `GW → GOO_CLAD → SL` (no `MM`) | Raw arbitrary-world `GW` → `SL` **refuses** (`st=7`, `err=1216/2304`); XOR-trained `GW` (`1,000 pm`) → `2/2` stealth packets (`0` scars) → `SL` fits `ST_EXACT_FIT`, `1,000 pm` on 64 fresh vectors | `lerr = 0` | PASS |
| **`C04`** | `PW ↔ GOO_TRUNK / GOO_CLAD ↔ MM` | Forward (`PW` repairs 1-bit-poisoned bent `0xe1111eee1eee1eee` → 31-hop `GOO_RELAY_TRUNK` `4/4`, `warm=1` → `MM` `SURE`, `0` err, `2,765` pokes); Reverse (`MM` → `GOO_CLAD` `2/2`, `0` scars → `PW` `0` err); **exact symmetry** (`face=0xa950b283f34d68f4`) | `lerr = 0` | PASS |
| **`C05`** | `PW → GOO_CLAD → SL` | `PW`-repaired 2-wire XOR (`0` err) → `SL` `ST_EXACT_FIT`, `1,000 pm` fresh, box `[0, 64]`; `PW`-repaired 4-wire bent (`0` err) → `SL` **refuses** (`st=7`, `0 pm` — honest grammar wall) | `lerr = 0` | PASS |
| **`C06`** | `MM ↔ GOO_CLAD ↔ SL` | Forward: `MM` distills XOR → `SL` `1,000 pm` fresh; oblique law `1,000 pm`; compaction `3→1`; LoRA fold `2→1`. Reverse (`SL → MM`): `MM` clones live certified 2-layer `SL` blind (`SURE`, `0` err, `2,218` pokes, `roundtrip_exact=true`, `face=0x50e0258b4a0a0810`) | `lerr = 0` | PASS |

### Part B — All 4 Triples Inside Live GOO V3 (`C(4,3) = 4`)

| ID | Combo & Physical GOO V3 Medium | Key Measured Outcomes | Conservation | Pass |
| --- | --- | --- | --- | :---: |
| **`C07`** | `(GW + PW) → GOO_CLAD×2 → MM` | Top triangle + **cross-mind wire borrowing**: cold `MM` `2,781` pokes → warm `MM` (with `PW` mask in `old`) **`2,249` pokes (`-19.1%`)**, `borrowed=1`, `2/2 SURE`, `0` mistakes, `0` scars | `lerr = 0` | PASS |
| **`C08`** | `GW (12.5% noisy) → GOO_PORE → MM → GOO_CLAD → SL` | `GW` averages 12.5% stream noise (`1,000 pm`), `GOO_PORE` blocks `16/16` glitches, `MM` distills exact `SURE` (`0` err), `SL` fits `ST_EXACT_FIT` (`1,000 pm` fresh) | `lerr = 0` | PASS |
| **`C09`** | `PW → GOO_CLAD → MM → SL` vs `No-PW` | With `PW`: `0` err → `MM` `0` err → `SL` `1,000 pm`. Without `PW`: `MM` **faithfully clones 1-bit poison (`mm_err=1`)**, while `SL`'s robust clipped-L1 holdout still recovers `1,000 pm` XOR (independent error-resistance layers) | `lerr = 0` | PASS |
| **`C10`** | `(GW + PW) → GOO_CLAD×2 → SL` Top-2 Law-MoE | 8-expert certified bitplane Top-2 MoE (`4 GW + 4 PW` experts): **`64/64` exact matches**, `2,304 / 4,096` bitplanes read (**`43.7%` early-exit bitplane savings**), interval audit pass | `lerr = 0` | PASS |

### Part C — Full 4-Tile Diamond, Order Reversal, Ouroboros Loop, Media Torture & Six Honest Walls (`C11`–`C15`)

| ID | Architecture / Stress Test | Key Measured Outcomes | Conservation | Pass |
| --- | --- | --- | --- | :---: |
| **`C11`** | **Canonical 4-Tile Diamond LIVE on One `Tw3_Chip`** (`2× GOO_CLAD + 1× GOO_PORE + 1× GOO_TRUNK`) | `drc_ok=true`, `clad_scars=0`, `pore_blocked=8/8`, `mm_sure=true`, `mm_borrowed=1`, `SL` XOR `1,000 pm`, oblique `1,000 pm`, compact `3→1`, 4-block Feistel exact round-trip `true`, closed-loop 31-hop `GOO_RELAY_TRUNK` feedback verified (`0x6666`) | `lerr = 0` | PASS |
| **`C12`** | **Order Reversal (`SL` First vs Canonical)** | Canonical `(GW+PW)→MM→SL`: `st=1`, **`1,000 pm`**. Reversed (`SL` first on raw 25%-corrupted stream): `st=7` (`ST_REFUSED_PURE_NOISE`), **`0 pm` (`delta = +1,000 pm`)** — confirms Law #1 (Non-Commutative Pipeline Order) | — | PASS |
| **`C13`** | **Closed Ouroboros Loop (`GW_t → MM → SL → GOO_TRUNK → GW_s`)** | 4 paired virgin `PHX_WingV3` students (`1,536` ticks): raw 25%-noisy environment **`809 pm`** vs `SL`-crystallized 31-hop `GOO_RELAY_TRUNK` feedback **`1,000 pm` (`+19.1 pp` gain, `warm=1`)** | `lerr = 0` | PASS |
| **`C14`** | **V3 Media & Live Fault-Torture Shootout** | `AXON_V2`: `8/8`; `GOO_CLAD`: `8/8` (`0` scars); `GOO_PORE`: `8/8` + `4/4` blocked; `GOO_TRUNK` (2 dead relays @ `12,18`): `4/4`, **`failovers=1`**; `CHIRAL` (`d=15` crater): `4/4`, **`depth_sensor=15`**; `HOLONOMIA` (edge forgery): `4/4`, **`healed=1`**; `SL` Feistel F1 bias fault: **repaired exact ID `513 = (2<<8)|1`** | `lerr = 0` | PASS |
| **`C15`** | **Six Honest Walls & Discovered GOO V3 Seams** | `W1` noise: `MM=false, SL=st7`; `W2` 4-state Mealy: `MM=SURE(MACHINE), SL=st7`; `W3` 4-wire bent: `PW=0 err, MM=SURE, SL=st7`; `W4` illegal GOO DRC: `3/3` rejected; **`W5` discovered `GOO_CLAD` stealth evaporation: `18/64` pkts**; **`W6` discovered `GOO_PORE` RFC-1982 window stall: `52/64` pkts** | `lerr = 0` | PASS |
