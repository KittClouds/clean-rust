# Complete Scientific & Mathematical Study of **TUBULINA** (`v1` · `v2` · Cross-Lab Integration & Scaling Laws)

- **Scope:** Classical whole-number computation and discrete models across frozen [tubulina](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina) (`a001`), [tubulina-v2](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina-v2) (`v2`), `tilewires`/`tilewires-a002`/`tilewires-a003`, `gmn-aerosmith-a001`/`a002`, `perfect-cell-a001`, `tsugi-gauntlet-a001`, `fano-autopoiesis-a001`, `symbio-fano-tsugi-a001`, `chrono-vault-a001`, `heph-fano-mind-a001`, `heph-m3-credit-a001`, `morphogeometria-a004`, and `pantheon-reactions-a001`.
- **Standing:** `proposed` · `HOLD` · `ai_only_self_audit`. Zero consciousness/biology/quantum-hardware claims.

---

## 1. Core Architecture & Resource Metrics (`tubulina-a001` vs. `tubulina-v2`)

### 1.1 Structural Dimensions & Binary Footprint
| Parameter / Metric | `tubulina-a001` (`tb`) | `tubulina-v2` (`tb2`) | Source |
|---|---:|---:|---|
| Lattice Geometry | `13` protofilaments × `64` dimers = `832` cells (`[13]u64`, **`104 B`**) | Same `104 B` `tb.Lattice` | [lattice.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/src/lattice.odin#L8-L10) |
| Helical Seam Shift | `SEAM_SHIFT = 3` (`p: 12 → 0` raises `z` by `+3 mod 64`) | Same `SEAM_SHIFT = 3` | [lattice.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/src/lattice.odin#L10) |
| Receipt Struct | `Tubulin_Receipt_64` (`64 B`, 64-byte aligned, SplitMix64 chained) | Reuses `tb.Tubulin_Receipt_64` (`SEED = 0x5455_4255_5632_0001`) | [types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/src/types.odin#L31-L45) |
| Tip Height / GTP Cap Range | `tip_len ∈ [2, 63]`, `gtp_cap ∈ [0, 15]`, `gtp_islands : u64` | Extended via exhaustive island search & rear-shielding | [instability.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/src/instability.odin#L8-L25) |
| Motor Track Limits | `MAX_MOTORS = 32`, `tip_len ∈ [1, 64]` | Adds `Policy{kinesin_look, dynein_look}` (`POLICY_BEST = {2, 1}`) | [motors.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/src/motors.odin#L7) |
| Waveguide Ring Arithmetic | `Ring`: `26` `Octava` (`[4]i64`), `SAFE_M_I128 = 1,276,901,416`, `SAFE_MAX_SDE = 61` | `LONG_MAX = 2^60`, `LONG_MAX_SDE = 124`, 256-bit `mul_wide` compare | [waveguide.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/src/waveguide.odin#L9-L15), [longwalk.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina-v2/src/longwalk.odin#L8-L9) |
| Rewind Log (`tb2.Log`) | None (`13/13` detection requires undamaged copy) | **`2 B/tick`** (`[257]u16` notes + `u64` start digest = `584 B` struct for `MAX_LOG = 256` ticks) | [repair.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina-v2/src/repair.odin#L10-L16) |
| Compiled Binary Size | `573,952 B` | `566,272 B` | [TUBULINA-A001-RECEIPT.json](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina/TUBULINA-A001-RECEIPT.json#L12) |
| Gate Run Peak RSS / Wall | `4,440,064 B` (`~4.23 MiB`) / `119 ms` (`78 ms` CPU) | `4,415,488 B` (`~4.21 MiB`) / `426 ms` (`390 ms` CPU) | [TUBULINA-V2-A001-RECEIPT.json](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina-v2/TUBULINA-V2-A001-RECEIPT.json#L15) |
| Snapshot (`cold`) File | `13,792 B` (`214` receipts, `64 + 214*64 + 32`), SHA-256 tail | `4,640 B` (`71` receipts, `64 + 71*64 + 32`) | [cold.odin](file:///C:/code land/clean-rust/Orraea-Odin/tubulina/cold/cold.odin) |
| Adapter Sizes (`tilewires`) | `Tubulina_Core` inside `7,744 B` monolithic `Tw_Adapter_State` | `Tw2_Tubulina_Ep`: **`2,176 B`** (`32 B` header + live core) | [tw2_endpoints.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a002/src/tw2_endpoints.odin#L623) |

### 1.2 Measured Microbenchmarks & Static Hygiene
From [FINAL-TIMING.json](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina-v2/receipts/FINAL-TIMING.json) (quiet host: `[13%, 12%, 14%]` background load; V1 timing was `QUIET_HOST_BLOCKED` at `33%` load):
- `CA_STEP_A001` (batch 256): **`p50 = 32.812 ns`**, `p95 = 40.625 ns` per tick
- `CA_STEP_BEST_RULE` (`RULE_BEST = 0x9666`, word handoff): **`p50 = 15.234 ns`**, `p95 = 21.093 ns` (**`2.15×` faster than `A001`** despite `V2` initially taking `2×` slower before register handoff optimization in [rules.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tubulina-v2/src/rules.odin#L50-L63))
- `CA_STEP_WITH_NOTE` (`best_rule` + `note_of`): **`p50 = 28.515 ns`**, `p95 = 45.703 ns` (`~13.3 ns` syndrome note overhead per 832-cell tick)
- `REPAIR_64_TICKS` (incl. receipt): **`p50 = 3.475 ms`**, `p95 = 5.400 ms`
- `TRAFFIC_32_MOTORS` (incl. receipt): **`p50 = 27.450 ms`**, `p95 = 41.150 ms`
- `LONG_WALK_120` (incl. receipt): **`p50 = 11.600 ms`**, `p95 = 16.600 ms`

**Hygiene & Audit Gates (`TB-G0`, `V2-G0`, `TB-G7`, `V2-G7`):**
- Source static scan: `0` floats, `0` `do`, `0` `/` or `%` across `src/*.odin` in both V1 (`13` files) and V2 (`12` files).
- Unit tests: V1 `8/8` (`2.6984 ms`), V2 `6/6` (`2.7394 ms`), `10,000` hot calls → **`0` heap allocations, `0` leaks, `0` bad frees**.
- Tamper resistance (`cold`): V1 `124,128` single-byte mutations (`9` changes × `13,792` bytes), `123,840` digest-recomputed mutations, `13,792` truncations → **`0` missed**; V2 `41,760` + `41,472` + `4,640` → **`0` missed**.
- Planted faults: V1 **`31/31`** caught; V2 **`24/24`** caught. Pure-Python oracle mismatches: **`0/1,055`** (V1), **`0/833`** (V2).

---

## 2. All Organ Measurements (`TB-G1..TB-G6` & `V2-G1..V2-G6`)

### 2.1 Helical Reversible Lattice CA (`LATTICE_CA`)
- **Rule Evolution:**
  - V1 `RULE_A001` (`0x0AC6`): `(up & lt) ^ (dn | rt) ^ (up ^ rt)`.
  - V2 `RULE_BEST` (`0x9666`, selected across all `65,536` rules via two-stage `trials/best_rule` sweep): `up ^ dn ^ (lt & rt)` (shortest ANF among top-8 tied spreading rules).
- **Spreading Measurements:**
  - V1 on cherry-picked `STATE`: single flip at `(6, 32)` reaches `315 / 832` dimers at tick `16` (`37.86%`). Tick `1` cones for read-first dimers `p=0..12`: `[5, 5, 5, 5, 5, 5, 7, 5, 5, 5, 5, 5, 5]` (range `[5, 7]`); read-second dimers are **always `[3, 3]`**. Tick `8` cones: `[109, 99, 109, 115, 123, 105, 123, 109, 109, 101, 103, 113, 99]` (`p=0: 109`, `p=6: 123`, `p=12: 99`).
  - V1 across `1,000` random states: mean at tick `8` = `100.928` (min `57`, max `141`, `59/1000 ≥ 123`); mean at tick `16` = **`232.338`** (min `173`, max `313`, **`0/1000` reached `315`**).
  - V2 across `1,000` held-out random states (`16` ticks): `RULE_A001` sum = `237,188` (**`237.19`** mean, min `183`) vs `RULE_BEST` sum = `376,713` (**`376.71`** mean, **`+58.8%`**, min `334`, **`1,000/1,000` wins**; asymptotic uniform mixing = `416` dimers).
- **Reversible Syndrome Repair (`tb2.note_of`, `2 B/tick` vs `104 B/tick` = `52×` compression):**
  - Stores `bits 0..9`: XOR of set indices `p*64 + z`; `bit 10`: total population parity; `bit 11`: presence flag `1`. Max note range observed across 65 notes: `[2108, 4071]`.
  - **V2-G1 Results:** **`3,328 / 3,328`** single unknown-time flips repaired exact (`0` misses); **`500 / 500`** multi-flip runs (`2..16` flips across distinct ticks, `4,521` flips total) repaired exact; **`1,000 / 1,000`** same-tick double flips + **`1,000 / 1,000`** same-tick triple flips refused cleanly (`0` silent wrong). Confirmed independently in `CHRONO-VAULT-A001` (`64/64` exact for `1..16` flips, `64/64` double-flip refused, `32/32` note tamper caught) and `symbio-fano-tsugi-a001` (`128/128` exact, `32/32` refused).

### 2.2 Dynamic Instability & GTP Islands (`INSTABILITY`)
- **Dynamics:** Initial `{tip_len=2, gtp_cap=6, mode=.GROWING}`. Each `credit = +1` increments `tip_len += 2` (clamped to `63`), `gtp_cap += 3` (clamped to `15`); if `plant_island`, sets bit `tip_len` in `gtp_islands`. Without positive credit, `gtp_cap` decays by `1` (`credit=0`) or `3` (`credit=-1` `CONTESTED`). At `gtp_cap == 0`, enters `.CATASTROPHE`; subsequent steps without credit drop `tip_len` by `6` down to `TIP_MIN = 2`, unless `gtp_islands` intersects `(tip_len - 6, tip_len]` (selecting the **highest** set bit via `63 - count_leading_zeros(hit)` and clearing that island!).
- **V1 Benchmarks (`TB-G2`):**
  - `60`-tick trace (`GROW_60`): `t=20` ends at `42` (`cap=15`); after `20`-tick storm (`t=40`), tip is **`16`** with islands vs **`2`** without; regrowing to `50` takes **`17`** vs **`24`** growth ticks (`+1` wasted re-cap tick when credit hits `.CATASTROPHE`).
  - `200`-tick trace (`GROW_200`): regime endpoints `[42, 16, 63, 2, 63]` with `10` island rescues; `50` ticks of hunger consume all islands back down to `2`.
- **V2 Exhaustive Island Layout Search (`V2-G2`):**
  - Tested all $\binom{40}{5} = \mathbf{15,504}$ 5-island bitmasks below full tip `42` over storm durations `1..50`:
    - `score_none` (no islands): `414` (`8.28` mean tip)
    - `score_every_8`: `710` (`14.20` mean tip)
    - **`score_best` (`5858335391744`, bits `[34, 36, 38, 40, 42]`, clustered spacing `2` near tip):** **`910`** (**`18.20` mean tip**); `4,376 / 15,504` layouts beat `every_8`.

### 2.3 Steric TASEP Motors (`MOTORS_TASEP`)
- **V1 (`TB-G3`):** `traffic_4` (`tip=48`, cut to `28` at tick `10`): `3` delivered, `1` detached, `1` sidestep, `28` ticks, `0` collisions; `traffic_26` (`16` Kinesin, `10` Dynein, cut `52→24` at tick `18`): `16` delivered, `10` detached, `0` stranded, `23` sidesteps, `42` ticks; `300` random tracks (`9,274` motors): `0` collisions, `0` stranded after `200` ticks.
- **V2 Lookahead & Helical Seam (`V2-G3`, `1,000` dense rush tracks, `32,000` motors, `272` `(kin_look, dyn_look)` pairs searched on `400` training tracks):**
  - `POLICY_A001 (1, 0)`: `18,450` waiting ticks, **`15` stuck motors**, `1,535,771` total motor-ticks.
  - `(1, 1)` (1-step look + Dynein sidestepping): `828` waiting ticks (**`-95.5%`**), **`0` stuck**, `1,522,741` total ticks.
  - `POLICY_BEST (2, 1)`: **`646` waiting ticks** (`-96.5%` vs V1), **`0` stuck**, `1,522,377` total ticks (looking 2 ahead trims only `0.9%` of travel time vs `1,1` because motors rarely stall once Dynein can sidestep).

### 2.4 Exact `ℤ[ζ₈, 1/√2]` Quantum Waveguide (`WAVEGUIDE_13`)
- **Walk Range & Precision:**
  - Starting `ring_even(6)` (`1/√2 (|L⟩ + |R⟩)` on site `6`), `16` steps reach `sde = 15`, `max_coeff = 100`.
  - **V1 limit (`SAFE_MAX_SDE = 61`, `SAFE_M_I128 = 1,276,901,416`):** hits last safe state at step **`61`** (`sde = 60`, `max_coeff = 498,744,571`); step `62` cleanly refused (`REFUSED_OVERFLOW`, state preserved).
  - **V2 extended (`LONG_MAX_SDE = 124`, `LONG_MAX = 2^60`):**
    - `seam ∈ {0, 2}`: **`123` steps** (`sde = 122`, max coeff `1,123,924,074,556,802,602` for `seam=0`, `961,604,260,662,329,246` for `seam=2`).
    - `seam ∈ {1, 3}`: **`124` steps** (`sde = 123`, max coeff `1,067,836,957,136,175,954`).
  - `208` single-coefficient `±1` perturbations + √2-odd-part corruption (`{1,1,0,0}`) → **`208/208` rejected** as `REFUSED_NON_UNITARY`.
- **Tau Cavity & Seam Switch:**
  - Reflector walls at sites `{2, 6}` hold **`0.00%` exterior probability** (`ring_cavity`: `sde = 6`, `0` leakage, exact 16-step reversal) vs **`74.04%` exterior / `25.96%` interior** without reflectors (`sde = 15`).
  - **Routing (`op_route`):**
    - V1 single-readout outputs `(4,0)→SYNAPSE_A_Z16` (unloads `z=15`), `(0,4)→SYNAPSE_B_Z32` (unloads `z=31`), `(2,2)→NONE_DECOHERED` (unloads `z=48` at `ROUTE_TIP=49`). Leaves odd seam phases `1, 3` **indistinguishable from decoherence**.
    - V2 dual-readout `(plain, quarter_turn)` maps `seam_r mod 4 ∈ {0, 1, 2, 3}` bijectively to `z ∈ {15, 23, 31, 39}` (`((4,0),(2,2))`, `((2,2),(0,4))`, `((0,4),(2,2))`, `((2,2),(4,0))`) and separates lost-phase decoherence (`((2,2),(2,2))` → `z=48`) in `16/16` tests (`seam_r ∈ 0..7 × recorded ∈ {F,T}`).

### 2.5 Five Published Microtubule Models (`TB-G5`, `TB-G6`, `V2-G5`, `V2-G6`)
1. **CaMKII Hexamer (`CAMKII_HEX`):**
   - `4` disjoint hexamers centered at `HEX_CENTRES = [1, 4, 7, 10]`, `zc = 32` → `24` dimers, protofilament `12` untouched.
   - At `15%` dephosphorylation: V1 (`1,000` trials) raw **`63.1%`**, 2-of-3 vote **`82.7%`** (theoretical: `62.6%`, `83.1%`). V2 (`10,000` trials) raw **`61.55%`**, 2-of-3 vote **`83.07%`**, **`any_of_3 = 98.90%`**, **`any_of_4 = 99.83%`**!
   - `bit_error_3` sweep (`loss = 15%`, `gain = 0..15%` out of `2,000,000`): at `gain = 0%`: `any = 3,375` vs `vote = 60,750` (`18×` better); `gain = 1%`: `33,076` vs `61,048`; **`gain = 2%` crossover**: `vote = 61,934 < any = 62,183`; `gain = 15%`: `vote = 121,500 < any = 389,250`.
2. **Domain-Wall Kink (`kink_step`):** Deterministic speed **`1` dimer/tick** (`z: 5 → 45` in `40` ticks); kink (`0..5`) + antikink (`58..63`) collide and mutually annihilate in **`26` ticks** (`w = all-1s`, borders `2 → 0`).
3. **Fröhlich Condensate (8 modes, initial `16`, `γ₀ = 1/8`, `γ_{k>0} = 1/4`, `120` ticks):**
   - V1 raw shares (`%`): `21.05` (`pump=4`), `80.53` (`8`), `98.68` (`16`), `100.00` (`32`), `100.00` (`64`).
   - V2 20-bit fixed point (`FINE=20`, `%`): `25.00` (`pump=0`), `30.47` (`1`), `37.81` (`2`), **`57.56` (`4`)**, `74.80` (`6`), `84.97` (`8`), `94.71` (`12`), `99.18` (`16`), `100.00` (`32, 64`).
4. **Tryptophan Superradiance (`16` dipoles, `WHT16`):**
   - Eigenvalues of all-ones coupling matrix: **1 bright mode (rate `16`, constant vector)** + **15 dark modes (rate `0`)**.
   - Single-excitation survival with `h` dephased sites: exact `((16 - h)² + h) / 256` (`1 hit = 88.28%`, `4 hits = 57.81%`). GHZ state coherence drops `1 → 0` on `h ≥ 1`, GHZ overlap `(1 + δ_{h,0})/2` (`50%` when `h ≥ 1`), warm bath survival `2^-18` (`GHZ_BATH_SHIFT = 18`).
5. **SSH Seam Zero Mode (`SSH_SEAM_ZERO`):**
   - `N = 13`, alternating `(2, 1)` bonds, pure-imaginary seam `(0, -1)` → `det = 0`, explicit zero mode `PSI_SEAM` with squared norm `6,826`, **`60.01%`** weight on site `12` (`4,096`), **`90.04%`** on corridor `{0,1,10,11,12}` (`6,146`), and non-zero minor `4,096`. Removing site `12` (`N = 12`) or switching seam to real `(1, 0)` gaps the spectrum: `det(12, i) = 4,097`, `det(13, 1) = 128`, `det(12, 1) = 3,969`.
   - V2 `seam_mode`: **`1,000 / 1,000`** random bond sequences (`|b_j| ≤ 256`, nonzero) yield exact zero modes with imaginary seam `(0, -s)`, whereas **`1,000 / 1,000`** non-quarter-turn seam phases are gapped (`det ≠ 0`).

---

## 3. Signal Propagation Across Living Fabrics & Multi-Organ Crucibles

1. **Physical Wire Signaling vs. GOO (`GMN-AEROSMITH-A001` & `-A002`):**
   - Across distances `d = 4, 8, 16, 31`: unclad GOO (`0, 0, 0, 0`, `12` scars, famine `0`) and `K=2` cladded GOO (`1000, 0, 0, 0`, famine `0`) suffer exponential/Yukawa attenuation without relays; **`TUBULINA_ONLY` delivers `1000 pm` at `d = 4, 8, 16, 31`**, `960 pm` stealth (`0` scars via 3-start `RULE_BEST` rewind), `1000 pm` crosstalk isolation, `750 pm` PRBS-24, and **`900 pm` famine survival** (`2,000` ticks, vs `0 pm` for GOO). Only `ONE_OF_EACH_ZOO` (GOO + Tubulina + Chiralia + Holonomia `Q_8` + Elitzur Zeno) reaches `1000 pm` on PRBS-24 and crater storms + `Q_8` order (`930 pm` mean across 64 wild topologies vs `RAND_MIX 878`, `TUB_ONLY 817`, `TUB_IN_MYC 793`, `CHI_ONLY 776`, `GOO_MYC 690`).
   - Random draw **`W29` (`TUB_ONLY + DORSAL_PERP + 2_DORSAL + QUORUM_SYMBIO`)** ranked **`#4 / 64` overall (`946 pm`, `eff=311`)**; **`W01` (`TUB_ONLY + SPARSE_1W + NO_CAP`)** won Best Storm (`R1 = 812`) & Best Famine (`R4 = 1000`); in `-A002`, **`E6` Rear-Anchored GTP-Shield** lifted `TUB_ONLY` storm survival from **`333 → 1000 pm`**, propelling Submarine-CAP Tubulina (`C07`) and Dorsal-Perp Tubulina (`C05`) to tied **`#2/#3 / 64` (`984 pm`)**!
2. **Circulatory Backbone vs. Event Chords (`TSUGI-GAUNTLET-A001` Part B, `786,432` eps/pass RTX 3080, `0/4096` mismatches):**
   - **`K10_PERP_TUB_X_AXON`** (Tubulina ring carrying weight updates ⊥ Axon chords carrying lag/partition metadata): **`#1` overall at `88.28%` (`90.49%` Clean-7, `86.07%` Noisy-20, `H7n = 87.5%`, `+0.96 pp` above frozen `a002` Serpent `87.32%`)**.
   - **`K06_TUBULINA_ONLY_RING`** (`87.71%`) beats **`K07_AXON_ONLY_CHORDS`** (`83.79%`, **`-3.92 pp` collapse**, `H7n` `85.3% → 73.8%`): removing Tubulina severs non-chord specialists from the memory twins, proving **Tubulina ring transport is the mandatory circulatory backbone**.
   - Vertical gating asymmetry: **`K08_TUB_ON_AXON` (`87.61%`, `1,472` hops, `H6c = 93.0%`) > `K09_AXON_ON_TUB` (`87.14%`, `1,920` hops, `H6c = 90.4%`)**.
3. **Orthogonal Bitplane Memory Armor (`TSUGI-GAUNTLET-A001` Part A & `SYMBIO-FANO-TSUGI` & `CHRONO-VAULT`):**
   - Transposing a `7,168 B` Fano sheet across **`112` orthogonal `tb2.Log` cylinders (`Tub_Perp_Bank`)** rather than `69` serial cylinders **doubles total armor score (`32/64` vs `16/64`)** and **recovers `8/8` 5-member `[7,3,5]` legal codeword forgeries (`R6`)** that standalone `QUANTSUGI-A003` can only detect (`8/8` refused). Inside `3D_HYPERCUBE` (`C16`: `0° ⟂ 90° ⟂ Tubulina ⟂ LK3`), reaches **`61/64`** (`8/8` on `23×23` wipeout, `8/8` on weight-5 forgery, `32/32` live edits welded, `0` silent bad).
   - **Plasticity Stacking Rule:** Any static armor (Tubulina, QK3, PAL) placed *above* `LIQUITSUGI-A003` reverts real edits; in Part A, `C08/C09` (`TUB ↕ LK3`) tied `32/64` (`0` edits claimed in `R7` because Tubulina wasn't LK3-masked? Wait: observed in [tg1 results](file:///C:/code%20land/clean-rust/Orraea-Odin/tsugi-gauntlet-a001/RESULTS.md#L33): `C08/C09 = 32/64`, `R7=0/8`), whereas `C11_LK3_ON_QK3` hit `45/64` (`32/32` edits).
4. **Fano `PG(2,2)` & Living Tissue Integration (`FANO-AUTOPOIESIS`, `SYMBIO-FANO-TSUGI`, `HEPH-FANO-MIND`, `MORPHOGEOMETRIA`, `PANTHEON-REACTIONS`):**
   - **`HEPH-FANO-MIND-A001` (`139.64M` episodes):** Across all 4 wire kinds in Stage 4, **`TUBULINA_REWIND` (`49.55%`)** ranked **`#1`** ahead of `AXON_CRC` (`47.32%`), `AXON_3VC` (`47.28%`), and `DENDRITE_CREDIT` (`41.81%`), AND was the **only** fabric preserving `L4_QUANT_PHASE_VEIL` (`65.58%` mean, **`82.42%` peak on `FANO_BIDIR_28`**, vs `0.00%` honest decoherence on classical wires).
   - **`FANO-AUTOPOIESIS-a001`:** Live `tb2_syndrome` (`32,097` calls, `1,485` flips repaired) pushed `F4_ANASTASIS` (`25%` memory flips) from `73.4% → 100.0%` (`128/128`) at **`1.86×` less work** (`10,112` vs `18,846`).
   - **`SYMBIO-FANO-TSUGI` (`T_H4_WSTM`):** Live `G5_PLAS_TUB` (`Axon_Live_Bus` + CRC32 + `Tubulina-v2`) executed `165` microtubule repairs on the fly (`31.21%` vs `K7` `25.59%`, at `5.4×` lower wire bytes).
   - **`PANTHEON-REACTIONS-A001` R3 (`Tubulina × Theseus`):** Under simultaneous `75%` correlated data poison + `25%` replicating mutable rule cancer, synchronous consensus + Tubulina XOR rollback achieved **`1000/1000` rule heal, bad clear, good edit retention, and Task A**, vs `Tubulina-only` (`750/1000`) and `Theseus-only` (`0/1000` good retained).
   - **`MORPHOGEOMETRIA-a004` Contrast:** Under explicit analytical `mean_deg/diameter/n_edges` edge penalties (`mg4_eval_faculty`), `TUBULINA_AXON` favored sparse **`G02_STAR` (`304 pm`, `u=268`)** over `G00_FANO` (`200 pm`, **`-104 pm`**) because ring propagation latency is penalized heavily on 1-tick modeled star hops.

---

## 4. Every Weird & Subtle Quirk Found in Code, Receipts & Integration

1. **Motors Ignored the Helical Seam in V1 (`±3` Shift Missing):** `tubulina/src/motors.odin` stepped left/right across protofilament `12 ↔ 0` at **equal `z`**, contradicting `lattice.odin`'s `SEAM_SHIFT = 3`. Fixing it in `tubulina-v2/src/traffic.odin` introduced an unexpected edge-case bug caught during inspection: a Kinesin at `p=0, z=0` (or near `tip_len`) sidestepping across the seam could land on **`z < 0` ("below ground") or `z ≥ tip_len`**, previously stalling forever or counting nonexistent cells as free (`free_run` fix: `closed(...)` treats out-of-bounds as closed and unloads).
2. **`find_state` Non-Typical Lattice Seed (`0/1,000` Natural Frequency):** `STATE` in V1 `cli/gates.odin` was found via simulated annealing (`trials/find_state`) to hit the spec's exact cone numbers `(109, 123, 99)` at `t=8` and `315` at `t=16`. On `1,000` random states, **`0/1,000` reached `315`** (max `313`, mean `232.3`).
3. **Half-Step Parity Cone Split (`[5..7]` vs `[3..3]`):** At `t=1`, only dimers read during the first half-step (`(p + z) & 1 == 0`) fan out to `5..7` changed neighbors; the other half stays **strictly `3`** (`fresh_ranges_read_first_and_other = [5, 7, 3, 3]`).
4. **Conserved Sum Across `seam_weights_15` (`site 0 + site 11 = 294`, `site 12 = 800` invariant):** In V1 `ring13` launched from `site 0`, after `15` steps all weights on sites `1..10` and `12` (`800`) are **completely invariant** to `seam ∈ {0, 1, 2}`, while `(site 0, site 11)` shift linearly as `(169, 125) → (171, 123) → (173, 121)` — conserving `weight(0) + weight(11) = 294` across all seams!
5. **`long_walk` Parity Step Limit (`123` vs `124`):** In V2, `seam ∈ {0, 2}` hits `LONG_MAX = 2^60` at step **`123`** (`sde = 122`), whereas `seam ∈ {1, 3}` reaches **`124`** (`sde = 123`) because quarter-turn interference lowers peak integer growth by one √2 scaling!
6. **Fröhlich Low-Pump Integer Truncation Phantom:** V1's `21.05%` condensation at `pump = 4` involves **zero energy transfer** (`e[0]*e[k] >> 10` truncates to `0` for `e=16+4=20`); V1 README initially misattributed `100%` to rounding before V2 `FINE=20` proved `pump=4` transfers `57.56%` while the true `100%` snap occurs once `e[0] ≥ 1,024` (`xfer ≥ e[k]` drains all higher modes in one tick).
7. **CaMKII Flat-Read Seam Spoilage & Pure-Loss `OR` Dominance:** Reading `p = 12` without `SEAM_SHIFT = 3` (`helical=false`) corrupts **`48/64` (75%)** of 6-bit hexamer values (`0b101101 → 41`). Furthermore, when decay only clears bits (`gain < 2%`), `majority3` actually hurts compared to `recall_any` (`OR`): `83.07%` vs `98.90%` (`99.83%` at 4 rings); `majority3` only overtakes `OR` at **`gain ≥ 2%`**!
8. **V1 Seam-Switch Phase-`π/2` Alias & V2 Dual-Port Fix:** V1 `seam_switch(r)` outputs `{4,0}` for `r ≡ 0 (mod 2)` (`2r ≡ 0, 4 mod 8`), `{0,4}` when `2r ≡ 4`, and **`{2,2}` for BOTH `r ∈ {1, 3}` AND `decohered`** — failing to distinguish a coherent `π/4` (`ζ^1`) rotation from lost phase (`z=48` either way). Adding a `turn = 2` quarter-turn port in V2 cleanly splits all 4 phases from decoherence.
9. **Re-cap Wasted Tick (`recap = 1`):** When `credit = +1` rescues a `.CATASTROPHE` tip, `dynamic_instability_step` returns immediately after restoring `.GROWING, cap=6` **without increasing `tip_len`**, costing `1` extra tick before regrowth begins.
10. **Downstream Seam Bugs Exposed by `TileWires V1 / V2`:**
    - Frozen `tubulina/src/instability.odin` defines `deploy_tau_quiesce` and `axon_event_to_tubulin_cmd` mapping `.QUIESCE/.FENCE`, yet **`dynamic_instability_step` never uses `c.deploy_tau_quiesce`** (`tw_tub_step` had to wire live Tau tracks externally).
    - `Tip` shrinkage doesn't auto-detach `Track` motors unless callers synchronize `tb.track_set_tip`.
    - `Tw2_Tubulina_Ep` in `tilewires-a002` originally let `core.epoch` increment on catastrophe without syncing `head.epoch`, causing **`11` false stale-packet fences** on `QUANT_MEASURE_R4` until synced (`11 → 0`).
11. **Tip-Clustered Dynein Vulnerability (`333 pm` → `1000 pm`):** Launching Dyneins near the `+`-tip in `GMN-AEROSMITH-A001` leaves **`0/2` Dyneins alive** (`666 pm` / `333 pm`) during a `20`-tick storm because the `+`-tip erodes underneath them before they walk inward; shifting Dynein nucleation **`6` dimers behind** a 7-island GTP shield (`z = tip_len - 7` in `-A002` `E6`) restores **`4/4` Kin + `2/2` Dyn = `1000 pm`**.
12. **Cancer Percolation & Invariant-Preserving Mimic Escape (`PANTHEON-REACTIONS R3`):** On a 1D 5-neighbor ring, `Tubulina × Theseus` maintains `1000/1000` rule heal + data rewind below **`31.25%` (`5/16`)** cancer, hits percolation at `31.25%`, and is **100% blind (`fired = 0`) to mimic poison** that matches an accepted codeword's syndrome note.

---

## 5. Theoretical Scaling Laws (with Lean 4 Formalization)

All formal theorem statements & proofs live in [TubulinaFormal.lean](file:///C:/code%20land/clean-rust/Orraea-Odin/studies/tubulina-study/TubulinaFormal.lean) (`Pure Lean 4.37.1`, zero Mathlib imports, zero `sorry`).
*(Honest Lean Room Status: `orraenix_lean` rejected execution with `BUSY: this computer is short of memory right now. Try again later.` after our final proof fixes; an earlier pass ran in `2.685 s`, `0.539 GiB` peak RSS and reported syntax/proof fixes needed for 4 helper steps before all edits were applied. Therefore Lean verification of the final file remains **unverified / pending host RAM**.)*

1. **Helical Bipartite Law (`general_helix_bipartite_iff`):**
   On an $N$-protofilament cylinder of even length $H = 2m$ with seam shift $s$, checkerboard 2-colorability $(p + z) \bmod 2$ holds **iff**
   $$N \equiv s \pmod 2.$$
   For $N = 13$ (odd), zero seam shift ($s = 0$) creates length-13 odd cycles and destroys Feistel substep reversibility; any odd $s$ ($s = 3$) restores bipartiteness globally.
2. **Universal `2^16`-Rule Reversibility Law (`checkerboard_substep_involution`, `ca_run_unrun_exact`):**
   Every checkerboard-masked XOR update depending solely on opposite-color neighbors is an exact involution ($F_\phi^2 = \mathrm{id}$), making forward/backward CA trajectories exact bijections over $\mathbb{F}_2^{832}$ for all $65,536$ local rules at $O(N \cdot H)$ bit-ops/tick.
3. **`O(log(NH))` Temporal Syndrome vs. `O(NH)` Spatial Checkpointing (`syndrome_single_flip_exact`, `syndrome_double_flip_parity_blocked`):**
   Log cost per tick scales logarithmically in total lattice size:
   $$B_{\text{note}} = \lceil \log_2(N \cdot H) \rceil + 2 \text{ bits/tick} \quad (\text{at } 832 \text{ cells: } 10 + 1 + 1 = 12 \text{ bits} \le 2\text{ B} \implies \mathbf{52\times}\text{ savings vs }104\text{ B}),$$
   uniquely decoding any single-flip error per tick across $T \le 256$ ticks, while any 2-flip same-tick collision preserves population parity and fails closed with $0$ silent corruptions.
4. **Universal Odd-Ring Chiral SSH Zero Mode (`ssh13_zero_mode_all_sites`):**
   On odd ring $N = 13$ with any nonzero integer bonds $b_0, \dots, b_{11} \in \mathbb{Z}$ and pure-imaginary seam $i s$ ($s \neq 0$), clearing denominators constructs an exact integer null-vector $\psi \in (\mathbb{Z}[i])^{13}$ identically annihilated on all 13 sites (`(b_{j-1}\psi_{j-1} + \overline{b_j}\psi_{j+1}) = 0`).
5. **Waveguide `ℤ[ζ₈, 1/√2]` Unitary Scaling Law (`oct_mul_zeta1_norm_invariant`, `oct_coin_norm_conservation`):**
   Every step multiplies amplitudes by $\zeta^k$ (norm invariant) and applies Hadamard mixing $(a, b) \mapsto (a + b, a - b)$ obeying $|a+b|^2 + |a-b|^2 = 2(|a|^2 + |b|^2)$ in both components of $\mathbb{Z}[\sqrt{2}]$, conserving $\sum |x|^2 = 2^{\text{sde}}$. Unreduced $\text{sde}(t) \le t$, bounding maximum exact walk horizon cleanly by coefficient bit-width $B$: $t_{\max} \approx B$ for `64`-bit (`sde < 61`, $61$ steps) vs $2B$ (`sde ≤ 124`, $123..124$ steps) using `i128` sums + `u256` irrationals comparison.
6. **CaMKII Asymmetric Erasure Crossover (`camkii_pure_loss_closed_form`, `camkii_gain_two_crossover`):**
   Under $c = 3$ copies, loss rate $l$, and false-gain rate $g$ (per `100`):
   - At $g = 0$: $E_{\text{any}} = l^3 < l^2(300 - 2l) = E_{\text{vote}}$ for all $0 < l < 100$ (ratio $(300 - 2l)/l = 18\times$ at $l=15$).
   - Exact crossover occurs where $3g(100-g)^2 > 3(100-l)l^2$; for $l = 15$, $3\cdot 85 \cdot 225 = 57,375$, crossed cleanly at **$g = 2\%$** ($3\cdot 2\cdot 98^2 = 57,624$).
7. **GTP-Island Catastrophe Envelope & `k ≤ Δ - 1` Clustering Law:**
   Because collapse retreats at velocity $\Delta = 6$ dimers/tick, uniformly spaced islands at period $> 6$ allow multi-step overshoots down to the next lower island (`every_8` loses up to `6` extra dimers on first hit), whereas clustering all $K = 5$ islands immediately below the tip with spacing $2 < \Delta$ maximizes expected storm retention (`18.2` vs `14.2`) over uniform storm lengths $[1, 50]$.
8. **Bitplane-Perpendicular Syndrome Capacity Law (`Tub_Perp_Bank`):**
   Decomposing an $N_{\text{cell}} \times M$-byte array (where each member has $W$ bits) into $B = \lceil N_{\text{cell}}/832 \rceil \cdot M \cdot W$ orthogonal `tb2.Log` cylinders guarantees that ANY single-cell localized wipeout (all $M \cdot W$ bits) AND ANY single-bitplane weight-$k$ attack causes at most $1$ flip per cylinder, converting undetectable spatial MDS code-word forgeries (weight $d_{\min} = 5$) into $100\%$ recoverable temporal syndrome trajectories.
9. **TRP Superradiant Overlap Law (`trp16_survival_all_hits`):**
   For $K$ uniformly coupled sites with $h \le K$ dephased sites, exact single-excitation fidelity scales quadratically as $\frac{(K - h)^2 + h}{K^2}$, whereas $K$-partite GHZ coherence drops discontinuously to $0$ for any $h \ge 1$.
