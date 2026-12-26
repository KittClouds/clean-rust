# Codex of Laws & Observations · Perfected Tsugi Twins, Stack Order & Perpendicular Composition

**Program:** ORRÆNIX · `ginger-kitsune-odin-lab-v01` / PANTHEON  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)  
**Evidence Anchor Runs (all R02 Library `verified: true`, zero donor modifications):**
- **`QUANTSUGI-A003`:** `research:run:ginger-kitsune-odin-lab-v01:quantsugi-a003:d45f3c2169453f4d09c9` (`c-lib-d45f3c2169453f4d09c96c10cf62271e47d0b81c0a01956d4726984a67e3d768`)
- **`LIQUITSUGI-A003`:** `research:run:ginger-kitsune-odin-lab-v01:liquitsugi-a003:1497ff86b825ae37ceb0` (`c-lib-1497ff86b825ae37ceb09d0ed7405637a86cbd1465479ffc0a9ff0ebc4d2724f`)
- **`TSUGI-GAUNTLET-A001`:** `research:run:ginger-kitsune-odin-lab-v01:tsugi-gauntlet-a001:3fbc8e2f8b2cd846362e` (`c-lib-3fbc8e2f8b2cd846362eedcc3886362e9b697ec269b293f989ad2f4f93486b56`)
- **Predecessor Lineage:** `heph-spaghetti-fano-a003..a006`, `thinking-eye-a001`, `pal-mem-stack-a001`, frozen `quantsugi-a001/a002`, `liquitsugi-a001/a002`, `tubulina-v2`.

---

## I. Proven Mathematical & Geometric Laws

### Law 1 · Exact `[7,3,5]` MDS Geometric Ceiling (`21×21` Recoverable vs. `22×22` Singleton Wall)
On the `32×32` toroidal Fano sheet with `FANO_SEAT = {(26,22),(14,30),(3,12),(25,10),(24,0),(15,20),(4,2)}`:
- For every square of side `s <= 21`, **0 / 1,024** families have `>= 5` members inside the square (every family retains `alive >= 3 = k` symbols; `21×21` is information-theoretically recoverable).
- At `s = 22`, **8 / 1,024** families have `5 / 7` members inside the square (`alive = 2 < k = 3`), crossing the `[7,3,5]` MDS Singleton erasure limit (`d - 1 = 4`). Single-plane `0°` MDS hits an exact `0 / 40` mathematical wall at `22×22`.
- At `s = 24`, **272 / 1,024** families drop below `alive = 3`.

### Law 2 · MDS Uniqueness Early-Exit Theorem (`5.09×–6.10×` Exact Speedup)
For any `[7,3,5]` MDS code (`d = 5`, max pairwise codeword overlap `= 2`), any candidate codeword agreeing on `agree` of `alive` surviving symbols with:
```
agree == alive   OR   (agree << 1) > alive + 2
```
is **provably unique**, because any distinct codeword can agree on at most `2 + (alive - agree) < agree` surviving symbols.
- **Measured effect (`QUANTSUGI-A003`):** `139,867 / 244,399` (`57.2%`) immediate triad exits, cutting `50 × 10×10 SCRIBBLE` from `234.47–245.76 ms` (`a002`) to **`40.31–46.07 ms`** (`5.09×–6.10×` speedup) with **bit-exact parity** across 256 randomized error/erasure trials.

### Law 3 · Zero-False-Positive Bar-8 Two-Wave Peeling (and the Punctured-Mend Trap)
Because each cell sits in `7` Fano families and each uncertified family contributes at most `+1` accusation:
- **No clean cell can ever exceed `against = +7`.** Frozen `a002` failed `0 / 40` on `21×21` because Round-1 `bar = 7` falsely erased `55` clean border cells.
- **Wave 1 (`bar = 8`, strict `cert`-only):** provably `0` clean erasures; never misfires on `COLOURS_ONLY` (`<= 3` bad slots/cell).
- **Wave 2 (`bar = 7, 6`, punctured `[5,3,3]`/`[6,3,4]` unique-4 consensus in 7-family doubt ONLY):** unlocks **`24 / 40`** full-cell recovery on `21×21` (`32 / 48` total vs `0 / 40` `a002` and `16 / 40` classic) while preserving **`432 / 432` (100%)** on `8×8..20×20`.
- **Negative Law (Punctured-Mend Poisoning):** Certifying `alive = 5, agree = 4` inside *single-family* `mend` fails (`19×19` drops to `45/48`, `20×20` to `35/48`) because `2` errors in `5` alive symbols collide with spurious `agree = 4` codewords at `~7.8%` per family. Single-family `mend` MUST remain strictly `(agree == alive) || (agree >= 5)`; punctured `agree == 4` is safe ONLY under 7-family whole-cell summation.

### Law 4 · Cryptographic Origin Sealing Closes the `d = 5` Silent-Forgery Gap
Algebraic `[7,3,5]` MDS cannot distinguish a coordinated weight-5 legal codeword swap from the original codeword (`0 / 32` caught in `a002`). Adding a single `32 B` `SHA-256` Canvas Origin Seal over the `7,168` canonical sheet bytes catches **`32 / 32` (100%)** of weight-5 legal codeword forgeries (`.WHOLE_FORGED_REFUSED`, `0` silent wrong).

### Law 5 · Boyer–Moore `-1` Hysteresis + Fast `errors_win` Thermostat + Exact Crystal Reset
In temporal continual-learning canvases (`LIQUITSUGI-A003`):
- Destructive candidate resets (`cand_votes = 1` on any opposing glitch) create a hard tradeoff between noisy edit latency (`23 / 24` welded in `a002`) and false melts (`3` false melts in `a002`).
- Replacing hard resets with **Boyer–Moore `-1` hysteresis** (switch candidate only at `<= 1`), pairing with an **instantaneous 64-tick `errors_win` bitmask** (`melt_bar` rises immediately to `6 / 7 / 8` without waiting `~150` ticks for slow `mu_q16` warmup), and using **exact crystal-confirmation reset** (`susp = 0` on `!wrong`) dissolves the tradeoff completely:
  - **`0` false local melts** across `0–25%` stuck-black flicker (`4,000` ticks/level, vs `3` in `a002`).
  - **`24 / 24` (100%) real edits welded** across `0–25%` flicker (vs `23 / 24` in `a002`).
  - **Honest Boundary:** Exact crystal reset assumes flicker noise rarely equals the old crystal colour (`cur_rgb`); adversarial revert-to-old-colour flicker would lengthen edit latency compared to `-2` decay.

---

## II. Non-Commutative Stack-Order Laws ("Swap Which Is On Top")

Composition of Orrænix tiles is **strongly non-commutative** (`A → B != B → A`). Four stack-order laws are empirically established:

| Pair | Winning Order | Losing Order | Measured Swing | Mechanism |
|---|---|---|---|---|
| **Tsugi vs. Palindromia** | **`TSUGI-A003` on top → `PAL` underneath** (`C13`: **`45 / 64`**, `20×20 = 8/8`, `32/32` edits) | `PAL` on top → `TSUGI-A003` underneath (`C12`: `24 / 64`, `20×20 = 0/8`, `0/32` edits) | **`-21 / 64`** (`20×20`: `100% → 0%`) | **Feistel Avalanche Inversion:** Bijective diffusion above MDS spreads localized damage into global 128-bit noise before MDS can decode it. Error correction MUST sit above cryptographic/Feistel diffusion. |
| **Temporal `LK3` vs. Static Seal (`QK3`/`TUB`/`PAL`)** | **`LK3` on top → Static Armor underneath** (`C11`, `C13`, `C16`: **`32 / 32` edits**, `0` false melts, `R7 = 8/8`) | Static Armor on top → `LK3` underneath (`C08`, `C10`, `C12`: **`0 / 32` edits**, `R7 = 0/8`) | **`-32 / 32` edits** | **Plasticity Authority Order:** Any static origin seal placed above temporal plasticity misclassifies legitimate user edits as physical corruption and reverts them. Temporal plasticity must authorize edits and re-seal underlying armor. |
| **Tubulina vs. Axon (Creatures)** | **`TUBULINA` on top → `AXON` underneath** (`K08`: **`87.61%`**, `H6c = 93.0%`, `1,472` hops) | `AXON` on top → `TUBULINA` underneath (`K09`: `87.14%`, `H6c = 90.4%`, `1,920` hops) | **`-0.47 pp`** (`H6c`: `-2.6 pp`) | Premature raw lag push on Axon chords above Tubulina ring consensus propagates stale lag during `H6_LAG` transitions. |
| **Jester Echo ABA Lease vs. `LK3` Suspicion** | **`ECHO` lease check on top → `LK3` suspicion** (`K05`: **`87.71%`**, `H1n = 87.1%`) | `LK3` suspicion on top → `ECHO` (`K04`: `87.68%`, `H1n = 86.8%`) | `+0.03 pp` (`H1n`: `+0.3 pp`) | Instant 2-tick ABA verified lease recovery saves switching latency on recurring regimes without raising false melts. |

---

## III. Solo Ablation Laws ("Only Tubulina vs. The Other")

1. **Serial Tubulina vs. Perpendicular Tubulina (Live Armor):**
   - `C01_TUBULINA_SERIAL_ONLY` (`69` sequential `tb2.Log` cylinders): **`16 / 64`** — recovers `8 / 8` sparse temporal `1`-flip/tick streams (`R1`), fails `0 / 8` on single-cell `56`-bit wipeouts (`R2`) and weight-5 forgeries (`R6`) because `>= 2` bits hit the same cylinder on the same tick.
   - `C02_TUBULINA_PERP_ONLY` (`112` bitplane-transposed `tb2.Log` cylinders): **`32 / 64`** (**`2×` gain!**) — recovers `R1 = 8/8`, **`R2 (56-bit cell wipe) = 8/8`**, and **`R6 (Weight-5 Legal Codeword Forgery) = 8/8`**, failing only multi-cell patches (`R3..R5`).
2. **Tubulina-Only Ring vs. Axon-Only Chords (RTX 3080 Creatures, `786,432` eps/pass):**
   - **`K06_TUBULINA_ONLY_RING` (`87.71%` All-14, `85.80%` Noisy-20, `1,792` hops):** Sequential helical ring + seam-shift-3 with ZERO Axon chords **beats both frozen `a002` Serpents (`87.32%` / `87.30%`)!**
   - **`K07_AXON_ONLY_CHORDS` (`83.79%` All-14, `H7n = 73.8%`, `896` hops):** Removing the Tubulina ring collapses performance by **`-3.92 pp`** (`H7n: -11.5 pp`) because chord-only topologies starve non-chord organs (`WV`, `PW`) of state circulation.
   - **Law:** The sequential Tubulina ring is the mandatory circulatory backbone; Axon chords are an *accelerating orthogonal overlay*, never a standalone replacement.

---

## IV. Perpendicular (Orthogonal-Axis) Composition Laws

Perpendicular composition (`A ⟂ B`, where two mechanisms operate on mathematically orthogonal coordinate axes of the same state) strictly dominates both solos and serial stacks:

### Law 6 · Bitplane-Perpendicular `TUBULINA-V2` Recovers Beyond the MDS Singleton Bound
Indexing `112` live `tb2.Log` helical cylinders by `(cell >> 9) * 56 + member * 8 + bit` places every byte of a cell AND every member of a 7-member Fano family into disjoint perpendicular cylinders (`<= 1` bit flip per cylinder).
- **Result (`C02`, `C14`, `C16`):** Literally **recovers `8 / 8 (100%)`** of adversarial **Weight-5 Legal Codeword Forgeries** (which `[7,3,5]` MDS alone can only detect via `SHA-256`) with zero untouched backup copies.

### Law 7 · `0° ⟂ 90°` Perpendicular `QUANTSUGI-A003` Turbo Shatters the `22×22`/`23×23` Wall
Pairing `FANO_SEAT` (`0°`) with `FANO_SEAT_90` (`(sx, sy) → (sy, 31 - sx)`) and cross-feeding ONLY recovered RGB channels (`m = 0,1,2`) in an iterative Turbo Ping-Pong loop reduces simultaneously-lost RGB channels on `22×22` from `18 → 0` and recovers **`8 / 8 (100%)` of `23×23` (`529 / 1,024 = 51.7%` of the canvas wiped on BOTH planes simultaneously!)** in 3 turbo rounds.
- **3D Perpendicular Hypercube (`C16`: `LK3(T)` top + `QK3(0°) ⟂ QK3ᵀ(90°) ⟂ TUBULINA-Perp(Z)`):** Hits **`61 / 64` (`95.3%`)**, **`0` silent wrong**, **`32 / 32` real edits welded**, **`0` false melts** (`~3.5×` storage cost; misses only `3 / 8` unmarked `21×21` SCRIBBLE trials).

### Law 8 · Perpendicular Transport (`TUBULINA-Ring ⟂ AXON-Chords`) Wins #1 on Multi-Organ Creatures
Separating **data/vote circulation** (Tubulina helical ring carrying law weights) perpendicular to **control/metadata sync** (Axon semantic chords carrying lag and partition masks, without overwriting twin laws):
- **`K10_PERP_TUB_X_AXON` won #1 out of all 12 creatures (`88.28%` All-14, `90.49%` Clean-7, `86.07%` Noisy-20, `H6c = 93.6%`, `H7n = 87.5%`, `H5ops = 30,058`)** — **`+0.96 pp`** above frozen `a002` Crystal Serpent (`87.32%`), **`+4.8 pp`** on `H7_n20`, and **`-6,278`** fewer `H5` ops/ep than Storm Serpent `a002`.
- Explains the earlier `heph-spaghetti-fano-a006` pair-coupling paradox (`P1_COUPLED_PAIRS` lost `-0.94 pp` because it let `GW_FAST` overwrite `GW_CRYS`'s law; `K10` keeps twin laws strictly independent while syncing lag & partitions perpendicularly!).

### Law 9 · Lean Binocular Specialization (`K11_PERP_BINOCULAR_EYE_A003`)
Pairing two orthogonal pupils (`Molten ⟂ Crystal + LIQUITSUGI-A003`) inside a lean 6-organ Iris (`no PW`) beats BOTH frozen `a002` 7-organ Serpents (`87.50%` vs `87.32%` / `87.30%`), wins **#1 on `H4_OOD` (`74.7%`, `+2.5 pp`)**, ties **#1 on `H6c` (`93.6%`)**, and achieves the **lowest `H5` op cost (`27,858`)**.

---

## V. Standing Observations & Open Frontiers

1. **Unmarked `22×22`/`23×23` Scribble Turbo:** `C15`/`C16` shattered `23×23` on marked erasures (`FANO_LOST`); extending `0° ⟂ 90°` cross-plane RGB disagreement voting to *unmarked* `21×21`–`23×23` scribbles could close the remaining `3 / 64` misses on `C16` (`61/64 → 64/64`).
2. **`K10 × K11` Synthesis:** Combining `K10`'s Perpendicular Transport (`88.28%`, `H7n = 87.5%`) with `K11`'s lean Binocular Iris (`H4_OOD = 74.7%`, `27.8k` ops) is an untested high-value next step.
3. **Aperture Access vs. Choice (`thinking-eye-a001` companion control):** Remember `I3_ACTIVE_PRISMATIC` cuts `Q = 7` corner evals `2.03×` (`256 → 126`) at `65 / 65` single-needle accuracy, **but catches `0 / 256` 2-needle collisions** vs `I2_FIXED`'s `136 / 256` — active slicing trades out-of-model collision safety for compute unless paired with an origin/global-parity check.
4. **Qualification Status:** Every result above is `proposed` / `HOLD` (`ai_only_self_audit`), not promoted to production organisms.
