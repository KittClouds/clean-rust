# TWINTSUGI-BEAM-A001 · Results Receipt
## Microengineered 1-Byte `TwinTsugi-1B` + `TwinTsugi-Array` (`[8,4,4]`) & GMN Adaptive Phased-Array Beamforming

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `twintsugi-beam-a001` (standalone under `Orraea-Odin/twintsugi-beam-a001/`; live-imports unmodified `gmn-a001/src`, `cap-hildi-ex-nihilo-a001/src`, and `tilewires/src`; zero edits to any prior/frozen lab)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Unit Test:** `1/1 PASS` (`19.70 ms`, `0` memory leaks)  
**Verification:** `elapsed=6 ms`, `ops=1,175,040`, `max_lerr=0`, `neg_clamps=0`, `cap_drifts=0`, `det_exact_match=true`, `origin_root=0x999f22ee03a7a520`, `TT1_A001_ORACLE_OK=True` (`6/6` checks)

---

## 1. `T1` · Exhaustive 1-Byte (`size_of == 1`) Coding & Thermostat Proofs

| Type | Byte Size | Layout | 1-Bit Heal | 2-Bit Detect | Glitch Immunity (`1,000`t) | Real 3-Tick Welds |
|---|---:|---|---:|---:|---:|---:|
| **`TwinTsugi_1B`** | **`1 B`** | `3b` payload + `3b` `[6,3,3]` parity + `2b` melt | **`48 / 48` (`100%`)** | bonus syn `7` | **`0` false welds** | **`8 / 8` (`100%`)** |
| **`TwinTsugi_Array_Cell`** | **`1 B`** | `4b` payload + `3b` Hamming + `1b` parity (`[8,4,4]` SEC-DED) | **`128 / 128` (`100%`)** | **`448 / 448` (`100%`)** | *(sheet quorum in `T4`)* | *(sheet quorum in `T4`)* |

---

## 2. `T2` · Live `GMN` Phased-Array Beamforming (`12×12` Living `PHYSIS`, Equal `E = 1,536`, `lerr = 0`)

Three `K = 2`-cladded converging arms meeting at focal junction `(5, 5)` from `(1,5)` (`d=4`), `(5,2)` (`d=3`), and `(10,5)` (`d=5`):

| Drive Strategy (`E_in = 1,536` exact) | Focal Peak `pk` | Focal Energy `rx` | Approach Scars | Gain vs Single Stealth |
|---|---:|---:|---:|---|
| `single_stealth` (`1` port, `cap = 240`) | `10` | `930` | `0` | `1.00×` baseline |
| `single_brute` (`1` port, `cap = 720`) | `17` | `454` | **`152`** | `1.70×` peak, **scarred & loses energy** |
| `out_phase` (`3` ports, `cap = 240`, delays `{0, 32, 64}`) | `15` | — | `0` | `1.50×` (unaligned control) |
| **`IN_PHASE` (`3` ports, `cap = 240`, delays `{2, 4, 0}`)** | **`23`** | **`642`** | **`0`** | **`2.30×` single stealth, `+35.3%` ABOVE brute-force `17` & `+41.4%` MORE energy than brute-force `454`, at `0` scars!** |

---

## 3. `T3` · Live 1-Byte `TwinTsugi_1B` Closed-Loop Adaptive Beam Steering in `GMN`

- **Phase 0 (`F0` locked under radiation + glitches):** `F0_pk = 14`, **`6/6` cosmic-ray bit flips healed**, **`6/6` 2-tick glitches ignored**, **`0` false beam switches**.
- **Phase 1 (genuine `F0 → F2` target shift):** 1-byte thermostat melts & welds cleanly (`weld = true`) → **`F2_pk = 10`**, off-target **`off_F0 = 0`** (`100%` `K=2`-cladded spatial selectivity).
- **Phase 2 (both arms of `F2` physically severed):** sensor detects `pk == 0` for 3 ticks → 1-byte controller welds to failover state `6` → triggers embedded live CAP `C=G+E` wake/rehydration (**`24` edges restored**) → **`failover_pk = 14`** (100% full strength restored!), `lerr = 0`, `cap_drifts = 0`.

---

## 4. `T4` · `8`-Byte `TwinTsugi-Sheet` Collective Beam Steering Under Simultaneous 1-Bit + 2-Bit Bursts

Over 12 ticks of simultaneous `3` single-bit flips + `2` double-bit bursts + 2-tick command glitches, followed by a genuine `5 → 13` shift:
- **`36 / 36`** 1-bit flips healed cleanly
- **`24 / 24`** 2-bit burst hits caught as `CONTESTED` (`0` silent miscorrections!)
- **`24 / 24`** contested cells automatically mended from clean neighbor majority
- **`0`** false glitch welds; **`real_steer = true`** (`5 → 13` in 3 ticks)
