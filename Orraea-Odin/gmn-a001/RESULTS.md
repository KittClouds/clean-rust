# GMN-A001 · Results Receipt
## Fault-Tolerant Autoscaling GOO Mesh Network (2D/3D + Embedded Live CAP Ex-Nihilo)

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `gmn-a001` (standalone under `Orraea-Odin/gmn-a001/`; live-imports unmodified `cap-hildi-ex-nihilo-a001/src` and `tilewires/src`; all prior/frozen labs untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Unit Tests:** `2/2 PASS` (`57.39 ms`, `0` memory leaks; includes full fault-tolerance suite + `PG(2,2)` Fano 7-node DRC)  
**Verification:** `elapsed=11 ms`, `ops=2,540,502`, `max_lerr=0`, `neg_clamps=0`, `total_cap_drifts=0`, `det_exact_match=true`, `origin_root=0x6042746d39c720e4`, `GMN_A001_ORACLE_OK=True` (`9/9` checks)

---

## Complete 7-Benchmark Fault-Tolerance & Autoscaling Scoreboard

| Bench | Scenario | Measured Outcome | Conservation |
|---|---|---|---|
| **`B0`** | Static DRC Enforcement | Valid mesh `true`; rejects unsafe stealth (`amp >= 256`), 2D `CAP_Z_BRIDGE`, port mismatch, and self-loop (`4/4` rejected); `PG(2,2)` Fano 14-wire mesh passes DRC | — |
| **`B1`** | **Wire-Cut Fault Tolerance** (`2D 12×12` stealth `w=1` lane + `K=2` cladding + `sep=2` backup + live CAP) | Pre-cut: `rx = 697`, **`scars = 0`**. Edge `(4,5)` cut (`K → 2`) → autonomous failover (`rx == 0` trigger, zero oracle!) delivers `rx = 357` on standby lane (`used_backup = true`) + live CAP `C=G+E` heals `12` degraded/severed edges → post-heal primary restored bit-exactly to **`rx = 697`**! | `lerr = 0`, `drift = 0` |
| **`B2`** | **31-Hop Adaptive Relay Trunk + Dead-Relay Bypass** | Cold start (`r = 6, thr = 1`): `E = 27,264`, `arr = 271` → auto-promotes to warm (`r = 3, thr = 2`): **`E = 8,064` (`-70.4%`), `arr = 36` (`7.5×` faster!)** → kill relay `12` at `r = 6` → autonomous stall detection tightens `r: 6 → 3` (`failovers = 1, autoscales = 2`), bypassing dead relay in `arr = 143`! | `lerr = 0` |
| **`B3`** | **2,000-Tick Total Sleep Amnesia Rehydration** (2D & 3D) | **2D:** `743 → 0` (total amnesia, `K = 2`) → **`743`** (`100.0%` via CAP `C=G+E`). **3D `4×4×4` staircase:** `332 → 0` (`K = 2`) → **`332`** (`100.0%` via pure `G3` Toeplitz crystal!) | `lerr = 0`, `drift = 0` |
| **`B4`** | **Byzantine Security & White-Noise Immunity** | Good packets: **`16/16` delivered**; tampered CRC: **`16/16` refused**; Belnap `CONTESTED`: **`16/16` quarantined**; CAP Ex-Nihilo white-noise flood: **`0` false births** | `drift = 0` |
| **`B5`** | **Pool Autoscaling (`8×8 → 12×12 → 3D 4×4×4`) + Conserved `CAP_Z_BRIDGE`** | Node at `(10, 9)` auto-expands `2D 8×8 → 12×12` losslessly; promotion converts pool to `3D 4×4×4` (`autoscales = 2`); conserved `CAP_Z_BRIDGE` jumps `z=0 → z=3` with **`rx = 1,344 / 2,048` (`65.6%`), `arr = 4`** | `lerr = 0` |
| **`B6`** | **`90°` Regime Flip (`H → V → H`) With Mandatory CAP Lifecycle** | `ph0_H = 697` → `ph1_V = 450` (`reversals = 2`) → `ph2_H = 697` (`wakes = 1`) — zero lock-in, zero drift | `lerr = 0`, `drift = 0` |
