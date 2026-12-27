# CHIRALIA-A001 — Confirmation Results

**Campaign:** `chiralia-v01` · **Attempt:** `chiralia-a001`  
**Disposition:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Deterministic Artifact:** `C:\orraea-odin-target\chiralia-a001\chiralia_a001_run1.json` == `run2.json`  
**Dual-Run SHA-256:** `176ded53dd2a6f613a7524f91a8950d193a7d2b2c9d8b6d57e1f7c741071fda7` (`0.127–0.133 s/run`)  
**Odin Unit Tests:** `8/8 PASS` (`42.52 ms`, `0` memory leaks)  
**Source Hygiene (`src/*.odin`):** `files=4`, `float_hits=0`, `do_hits=0`, `alloc_hits=0`  
**Independent `cmath` 10-Regime Wave Cross-Check:** **`max_diff = 0 ppm`** · **Max Norm Drift:** **`0 ppm`**

---

## 1. Multi-Crater `32×32` 64-Bit Packet Wire vs Reciprocal Control (`Crucible 1`)

16-word (`1,024`-bit) FIFO packet train from `(0, 29) → (0, 3)`:

| Crater Geometry (`32×32`) | Chiral (`E→N→W→S`) Delivered | FIFO Exact | Latency (Cycles) | Backscatter | Reciprocal (`E→W→N→S`) Delivered |
| --- | ---: | :---: | ---: | ---: | ---: |
| `clean_32x32` | **`16 / 16`** | `true` | `13` | `0` | `0 / 16` |
| `single_6x6_crater` | **`16 / 16`** | `true` | `19` (`+6`) | `0` | `0 / 16` |
| `deep_12x6_canyon` | **`16 / 16`** | `true` | `25` (`+12`) | `0` | `0 / 16` |
| `triple_craters` (3 separate holes: `d=5, 7, 4`) | **`16 / 16`** | `true` | `29` (`+16`) | `0` | `0 / 16` |

---

## 2. Bulk Insulator Shield, Dual-Crater Full Duplex & 1,000-Cycle Time-Reversal (`Crucible 2`)

| Check | Measured Result |
| --- | --- |
| Bulk-to-wire crosstalk (`784` bulk noise words injected, `100` cycles) | **`0` edge leaks**, exact 1-cycle bulk return (`true`) |
| Dual-crater full duplex (Top `6×6` crater Westbound + Bottom `6×6` crater Eastbound simultaneously) | Top **`16 / 16`**, Bottom **`16 / 16`**, FIFO exact (`true`) |
| 1,000-cycle exact time-reversal (`rev(fwd(grid, 1000), 1000) == grid` on cratered dual-domain `32×32`) | **`true` (100% bit-exact)** |

---

## 3. Programmable Interior Domain-Wall Superhighways (`Crucible 3`)

16-word FIFO packet trains routed purely by painting a 1-bit `+1 / -1` domain mask (zero routing code):

| Interior Wire Geometry | Lane `+1` Delivered (`lat`) | Lane `-1` Delivered (`lat`) |
| --- | ---: | ---: |
| Straight interior domain wall (`split = 16`, clean) | **`16 / 16`** (`13` cyc) | — |
| `6×6` interior crater (`r=13..18, c=12..17`) straddling BOTH lanes | **`16 / 16`** (`16` cyc, `+3`) | **`16 / 16`** (`16` cyc, `+3`) |
| Programmable S-bend curve (`r=10 → r=18 → r=12`) | **`16 / 16`** (`20` cyc) | **`16 / 16`** (`20` cyc) |

---

## 4. Exact Percolation Cutoff & Detour Latency Law (`Crucible 4`, `H = 16`, `8` packets)

| Crater Depth `d / 16` | Remaining Bridge | Delivered | FIFO Exact | Latency (Cycles) | U-Turn Backscatter |
| ---: | ---: | ---: | :---: | ---: | ---: |
| `0 / 16` | `16` rows | **`8 / 8`** | `true` | `9` | `0 / 8` |
| `2 / 16` | `14` rows | **`8 / 8`** | `true` | `11` (`+2`) | `0 / 8` |
| `6 / 16` | `10` rows | **`8 / 8`** | `true` | `15` (`+6`) | `0 / 8` |
| `10 / 16` | `6` rows | **`8 / 8`** | `true` | `19` (`+10`) | `0 / 8` |
| `14 / 16` | `2` rows | **`8 / 8`** | `true` | `23` (`+14`) | `0 / 8` |
| **`15 / 16` (`93.75%` cut)** | **`1`-cell bridge** | **`8 / 8`** | **`true`** | **`24` (`+15`)** | **`0 / 8`** |
| **`16 / 16` (guillotine)** | **`0` rows** | **`0 / 8`** | `false` | `—` | **`8 / 8` (100% U-turn)** |

---

## 5. Zero-Float Pythagorean Waves (`Q28`, `20` Cycles) — Chiral vs Reciprocal (`Crucible 5`)

`16×24` slab with `5×6` crater (`r=0..4, c=9..14`); all 10 values verified to **`0 ppm`** vs independent `cmath`:

| Pythagorean Bond `(p, q, s)` | Angle $\theta$ | Chiral `past_crater` (`ppm`) | Reciprocal `past_crater` (`ppm`) | Chiral Advantage (`delta ppm`) | Norm (`ppm`) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `(0, 1, 1)` ($q > p$) | `90.0°` | **`1,000,000`** | `0` | **`+1,000,000`** | `1,000,000` |
| `(5, 12, 13)` ($q > p$) | `67.4°` | **`673,645`** | `285,421` | **`+388,224`** | `1,000,000` |
| `(3, 4, 5)` ($q > p$) | `53.1°` | **`551,717`** | `373,646` | **`+178,071`** | `1,000,000` |
| `(4, 3, 5)` ($q < p$) | `36.9°` | `406,708` | **`499,415`** | **`-92,707`** (crossover!) | `1,000,000` |
| `(12, 5, 13)` ($q < p$) | `22.6°` | `152,888` | **`181,820`** | **`-28,932`** | `1,000,000` |

---

## 6. Random $\mathbb{Z}_4$ Anderson On-Site Phase Disorder (`Crucible 6`, `32` Maps, `20` Cycles)

| Bond `(p, q, s)` | Chiral Mean `past_crater` (`ppm`) | Chiral Min (`ppm`) | Reciprocal Mean (`ppm`) | Chiral / Recip Ratio | Max Norm Error |
| --- | ---: | ---: | ---: | ---: | ---: |
| `(0, 1, 1)` | **`1,000,000`** | **`1,000,000`** | `0` | `∞` (exact immunity) | **`0 ppm`** |
| `(5, 12, 13)` | **`384,824`** | `266,461` | `146,285` | **`2.63×`** | **`0 ppm`** |
| `(3, 4, 5)` | **`96,139`** | `49,140` | `27,951` | **`3.44×`** | **`0 ppm`** |
