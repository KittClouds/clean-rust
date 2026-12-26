# MYCELIUM-SIGNAL-A001 · Results Receipt
## Channel Characterization & Optimal Signal Propagation Through Integer Diffusive Goo

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `mycelium-signal-a001` (strictly standalone under `Orraea-Odin/mycelium-signal-a001/`; all prior/frozen labs untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Unit Test:** `1/1 PASS` (`323.28 ms`, `0` memory leaks)  
**Verification:** `det_exact_match=true`, `origin_root=0xbe4c15826519feb3`, `max_ledger_err=0` (`400/400` rows, `recheck_errors=0`), `neg_clamps=0`, `ops=11,652,889`, `elapsed=72 ms`, `MYCELIUM_SIGNAL_A001_ORACLE_OK=True`

---

## 1. Trap Controls (All `7/7` Verified)

- **Trap 1 (Equal energy vs equal peak + honest relay billing):** Every tick uses an absorbing RX sink and exact integer ledger `E_tx_in + E_relay_in == E_rx + E_damp_lin + E_damp_floor + E_resid (+ E_outside in 2D)` (`0` error across all `400` rows). `S2` separates equal-`E = 1,024` unconstrained waveforms from equal-`E = 2,048` / `u_max <= 252` stealth waveforms. `S4` bills relay injections explicitly inside `E_tot = E_tx + E_rel`.
- **Trap 2 (Silent-rest fairness):** Every warm `S4` pass and every `S5c` readout asserts `wave_sum == 0` before excitation (`s4_silent_rest = true`, `s5c_silent_rest = true`).

---

## 2. Experimental Findings (`S1`–`S5`)

### `S1` · Phase Diagram (`1D`, `315` rows, equal `E_in = 4,096`)
- Cold `K = 4`: `2/105` rows reach RX (best: `d = 4, s_u = 8, A = 1,024`, `rx = 271/4,096 = 6.6%`). Negative control `(d = 16, s_u = 4, A = 128)` is `DEADZONE` (`rx = 0`).
- Carved `K = 112`: `56/105` rows reach RX (all `STEALTH`, best: `d = 4, s_u = 8, A = 1,024`, **`rx = 3,670/4,096 = 89.6%`**, `t_arr = 4`, `pk = 109`).
- Living `PHYSIS` (`k_min = 2, theta_w = 256`): `9/105` rows reach RX (all `CARVING`, best: `d = 4, s_u = 8, A = 1,024`, **`rx = 3,376/4,096 = 82.4%`**, `d_meas = 344`).

### `S2` · Waveform & Crest-Factor Law (`1D`, `d = 7`)
| Regime | Winner | `rx / E_in` (`eta`) | `flr` | `d_meas` | `pk_u` | `pk_rx` | `arr` | `fwhm` |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Carved, `E=1,024` | **`W_IMPULSE_1`** | `390/1,024` (`38.1%`) | `519` | `0` | `608` | `11` | `8` | `35` |
| Living, `E=1,024` | **`W_IMPULSE_1`** | `382/1,024` (`37.3%`) | `527` | `8` | `608` | `10` | `8` | `40` |
| Living, `E=1,024` (slowest) | `W_PULSE_Q8` | `223/1,024` (`21.8%`) | `770` | `0` | `190` | `5` | `26` | `46` |
| **`CAP252` Stealth, `E=2,048`** | **`W_DIRICHLET_252`** | **`958/2,048` (`46.8%`)** | `787` | **`0`** | **`236`** | **`11`** | **`11`** | `92` |
| `CAP252` Stealth, `E=2,048` | `W_PULSE_252_D4` | `878/2,048` (`42.9%`) | `888` | `0` | `222` | `9` | `13` | `105` |
| `CAP252` Stealth, `E=2,048` | `W_RAMP_TRI` | `719/2,048` (`35.1%`) | `1,163` | `0` | `198` | `6` | `15` | `142` |

**Law:** Always concentrate energy in time right up to the permitted voltage ceiling (`peak = u_cap`). Unconstrained → single impulse (`W_IMPULSE_1`). Stealth-capped below `theta_write` → flat-top Dirichlet clamp (`W_DIRICHLET_252`).

### `S3` · 2D Beam Width & Fiber-Optic Cladding (`16×16`, `d = 6`, `cap = 512`, `E_in = 2,048`)
| Cladding Mode | `w = 1` (`rx` / `out`) | `w = 2` (`rx` / `out`) | `w = 3` (`rx` / `out`) | `w = 4` (`rx`) | `w = 8` (`rx`) |
|---|---:|---:|---:|---:|---:|
| `CLAD_NONE_K104` | `0` / `1,850` | `0` / `1,673` | `0` / `1,523` | `0` | `0` |
| **`CLAD_LOW_K2`** | **`401` / `667` (`19.6%`)** | `187` / `716` | `62` / `789` | `0` | `0` |
| `CLAD_BULK_K16` | `56` / `1,515` (`2.7%`) | `48` / `1,240` | `20` / `1,085` | `0` | `0` |

- At fixed `E_in`, a **single-row (`w = 1`) core flanked by `K = 2` cladding** delivers **`7.16×` more energy** than `K = 16` bulk and turns unclad `0` into **`401` (`19.6%`)** by cutting outside leakage from `1,850 → 667` (`-63.9%`). Wider clad lanes split fixed energy across more rows and lose it to the `dm = 1` floor (`742 → 1,198`).
- In **unclad `LIVING_PHYSIS`** (self-carving), anisotropy flips from negative to positive between `w = 1` (`dK = -43`) and **`w = 2` (`dK = +204`, `w = 3: +291`, `w = 4: +424`)**.

### `S4` · Relay Spacing & Cold-vs-Warm Inversion (`1D`, `d = 31`, `E_tot = E_tx + E_rel`)
- **Cold start (carving):** `r = 6, thr = 1` is lowest total energy (`E_tot = 27,136`, `E_tx = 8,704`, `E_rel = 18,432`, `arr = 271`). Tighter `r = 3` is faster (`arr = 179`) but costs `+20.3%` more (`E_tot = 32,640`).
- **Warm start (after verified `wave_sum == 0`):** **`r = 3, thr = 2` inverts and wins BOTH energy and speed:** **`E_tot = 8,704` (`arr = 39`, `fires = 58`)** vs warm `r = 6, thr = 2` (`E_tot = 15,488`, `arr = 139`, `fires = 86` — **`43.8%` less energy, `3.56×` faster**).
- **Failure cliffs:** `r = 8`, `thr = 8`, `cool >= 8`, and `cad >= 8` all fail to reach node `31`.

### `S5` · Bitrate (PRBS-15), Parallel Crosstalk & Plasticity Law Shootout
- **`S5a` (`d = 7`, `E_per_bit = 128`):**
  - Passive: `s_u = 6` and `s_u = 7` achieve **`BER = 0/15`, `eye = +1`** at **`T_bit = 32`**.
  - Active clear (`RST`): pushes `BER = 0/15` down to **`T_bit = 24`** (`+33.3%` bitrate).
  - Lower `s_u = 4, 5` attenuate pulses below `1` before arrival at `E_per_bit = 128`.
- **`S5b` (`12×12`, `d = 6`, `cap = 512`, `E_in = 2,048`):**
  - `k_bulk = 2` (cladding): **`rx_A = 576` (`28.1%`), `pk_A = 10`, `rx_B = 0` even at `sep = 1`**.
  - `k_bulk = 16`: `rx_A = 58` (`sep = 1`) vs `47` (`sep = 2..4`), `rx_B = 0`.
  - `k_bulk = 64`: `rx_A = 0, rx_B = 0`.
- **`S5c` (`12×12`, silent rest `wave_sum == 0`, warm probe `E = 1,536`):**
  - `k_min = 4`: **`HYBRID`** (`PHYSIS` ignite → `TERO` hold) delivers **`fwd = 48, pk = 4, side = 0`** (`+41.2%` vs pure `PHYSIS = 34`, pure `TERO = 0`).
  - `k_min = 16`: **`TERO`** delivers **`fwd = 69, pk = 5, side = 0`** (`2.30×` pure `PHYSIS = 30`, `1.44×` `HYBRID = 48`).

---

## 3. Pareto Recommendations

| Goal | Best Verified Strategy |
|---|---|
| **Stealth zero-scar read** | `W_DIRICHLET_252` flat-top just under `theta_write` (`46.8%`, `0` scars) |
| **Max efficiency (scars ok)** | `W_IMPULSE_1` single spike (`38.1%` carved / `37.3%` living at `d=7`; `89.6%` at `d=4, s_u=8`) |
| **2D waveguide & parallel lanes** | Single-row (`w = 1`) core + `K = 2` cladding (`28.1%` at `d=6`, `0` crosstalk at `sep = 1`) |
| **Long-range 1D (`d = 31`)** | Cold-carve at `r = 6, thr = 1`; once warm, run relays at `r = 3, thr = 2` (`-43.8%` total energy) |
| **High bitrate (`d = 7`)** | `s_u = 6..7` at `T_bit = 32` passive, or `T_bit = 24` with active reset |
| **Self-carving adaptive law** | `HYBRID` (`PHYSIS` ignite → `TERO` hold) when `k_min = 4`; pure `TERO` when `k_min >= 16` |
