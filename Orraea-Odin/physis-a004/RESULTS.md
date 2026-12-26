# PHYSIS-A004 · COLLISIO · Results Receipt
## The Collision of Histories (Composition of Experience Through a Silent Medium)

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `physis-a004` (standalone under `Orraea-Odin/physis-a004/`; `071-physis`, `physis-a002`, and `physis-a003` untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `det_ok=true`, `origin_root=0x674cc3e9de745699`, `neg_clamps=0`, `mirror_exact_ok=true`, `elapsed=4.54 ms`, `PHYSIS_A004_ORACLE_OK=True`

---

## 1. Experimental Protocol (Zero Active Wave at Every Handoff)

On a strictly transpose-equivariant, CFL-safe **`12×12` isotropic integer gel** (`k_min = 4`, `k_max = 112`, `s_k = 9` → `4 × 112 / 512 = 0.875 <= 1`, `s_u = 4`, slow-clock relaxation every 4th tick with `s_relax = 6`, `theta_flux = 16`, `delta_open = 12`):
- **History A (Horizontal Wavefront):** `24` pulses along `rows 1..4, col 1`.
- **History B (Vertical Wavefront, Exact Transpose $P(A)$):** `24` pulses along `cols 1..4, row 1`.
- **Exact Silence Guarantee:** `wave_sum == 0` verified **both** between History 1 and History 2 (`wmid == 0`) **and** before every probe (`wend == 0`). Neither signal ever meets the other in active wave state.
- **Age-Matched Controls:** `A_ONLY_AGED` rests an extra `96 + r2 = 147` ticks so A's scar has the exact same age as inside `A_THEN_B`.

---

## 2. Full 2×2 Factorial + Order-Swap Table

| Arm | `u` (mid/end) | Rest (`r1/r2`) | $\Delta K = K_h - K_v$ | `DIAG` `(2,2)→(4,4)` | `LTURN` `(2,1)→(4,3)` | `STR_H` `(2,2)→(2,5)` | `STR_V` `(2,2)→(5,2)` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `COLD` | `0 / 0` | `0 / 0` | `0` | `6p` (`pk=17`) | `6p` (`pk=17`) | `4p` (`pk=19`) | `4p` (`pk=19`) |
| `A_ONLY_FRESH` | `0 / 0` | `53 / 0` | `+1,075` | `7p` (`pk=10`) | `5p` (`pk=11`) | **`2p`** (`pk=16`) | `4p` (`pk=14`) |
| `A_ONLY_AGED` | `0 / 0` | `53 / 147` | `+674` | `6p` (`pk=15`) | `6p` (`pk=13`) | `3p` (`pk=18`) | `4p` (`pk=17`) |
| `B_ONLY` | `0 / 0` | `53 / 0` | `-1,075` | `7p` (`pk=10`) | `6p` (`pk=12`) | `4p` (`pk=14`) | **`2p`** (`pk=16`) |
| **`A_THEN_B`** | `0 / 0` | `53 / 51` | **`-249`** | **`5p`** (`pk=10`) | **`4p`** (`pk=10`) | `3p` (`pk=13`) | `3p` (`pk=16`) |
| **`B_THEN_A` ($P$)** | `0 / 0` | `53 / 51` | **`+249`** | **`5p`** (`pk=10`) | **`4p`** (`pk=12`) | `3p` (`pk=16`) | `3p` (`pk=13`) |

---

## 3. Four Confirmed Collision Phenomena

1. **Super-Additive Diagonal Arrival Unlock (`I_AB = +2p`):** Neither `A_ONLY_AGED` (`6p`, fresh `7p`) nor `B_ONLY` (`7p`) can beat `COLD` (`6p`) on the diagonal `(2,2) → (4,4)` — in fact, each single history *slows* diagonal arrival by draining flux along its own axis! Only their silent collision (`A_THEN_B` and `B_THEN_A`) unlocks **`5p`** arrival (super-additive latency interaction **`I_AB = +2p`**, `peak_u_12p` interaction `I_AB = +2`).
2. **Ghost-Relay L-Turn (`I_AB = +2p`, `-33.3%` Latency):** From `start(A) = (2,1)` around the 90° intersection to `end(B) = (4,3)`, `COLD = 6p`, `A_ONLY_AGED = 6p`, and `B_ONLY = 6p`, whereas `A_THEN_B` arrives in **`4p`** (**`-33.3%` faster**, super-additive `I_AB = +2p`, `peak_u_12p` `I_AB = +2`).
3. **Order Non-Commutativity & Ghost Refresh (`||K(AB)-K(BA)||_1 = 2,450`, `refract_l1 = 379`, `excess_kh = +44`):** `A → B` leaves `dK = -249` while `B → A` leaves `dK = +249` (`mirror_exact_ok = true`). Beyond mere recency, `||K(A→B) - max(K(A_aged), K(B_only))||_1 = 379` with **`excess_kh = +44`** — as B's active wave traverses A's silent scar, it physically refracts into A's horizontal seams and **re-softens A's dead horizontal memory by `+44`**.
4. **Intersection Power-Splitting Tax Confirmed (`STR_V: 2p → 3p`, `STR_H peak: 18 → 13`):** Opening perpendicular exits at `(2,2)` splits straight-line flux across 4 exits instead of 2, taxing straight-vertical arrival from `2p → 3p` (`B_ONLY → A_THEN_B`) and straight-horizontal 12-pulse peak by `-5` (`18 → 13`).

---

## 4. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/physis-a004/src/ph4_collisio.odin` | `13,409` | `4b9df72fedcc6693bdcd2a49919e953a99a761ebd04477e7b293b32e5aaaadf6` |
| `Orraea-Odin/physis-a004/cli/main.odin` | `3,884` | `b709ea13061e0884dc61078b5e7bca3321c4b9f25242b9d793942b51ffe7e05e` |
| `Orraea-Odin/physis-a004/oracles/verify_ph4.py` | `2,965` | `adfe3556541ef0b85e6f3cf10f2a6f0d0e766aba7eb4af3346566a3e591972d7` |
| `Orraea-Odin/physis-a004/build_and_run.ps1` | `1,792` | `d8f5467bc75d59a1af05925745657b2fe56d5e428a4a7199c3dffa4fe0728c2c` |
| `C:/orraea-odin-target/physis-a004/physis_a004_results.json` | `1,490` | `1898a689664542593d98f34208504baf5a1a5b777065ddac866dc95543bb6dce` |
