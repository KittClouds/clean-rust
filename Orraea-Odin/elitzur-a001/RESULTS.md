# ELITZUR-A001 — Confirmation Results

**Campaign:** `elitzur-v01` · **Attempt:** `elitzur-a001`  
**Disposition:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Deterministic Artifact:** `C:\orraea-odin-target\elitzur-a001\elitzur_a001_run1.json` == `run2.json`  
**Dual-Run SHA-256:** `d5e36686bfe80aeb68c630c3042626675e2e3bb5aec6bfd245680214442c7b3b` (`0.011–0.023 s/run`)  
**Odin Unit Tests:** `8/8 PASS` (`142.61 ms`, `0` memory leaks)  
**Source Hygiene (`src/*.odin`):** `files=4`, `float_hits=0`, `do_hits=0`, `alloc_hits=0`  
**Independent Analytical Cross-Check:** `max_zeno_diff = 0 ppm`, `max_slaz_diff = 0 ppm`, `max_opacity_diff = 0 ppm`

---

## 1. Classic EV (1993) & Kwiat (1995) Pythagorean Zeno Ladder (`Crucible 1`)

| Protocol / Rung | Exact Pythagorean Triple `(p, q, s)` | `Empty → Port B` (`ppm`) | `Bomb → IFM Port A` (`ppm`) | `Bomb → Detonation` (`ppm`) | Total (`ppm`) |
| --- | --- | ---: | ---: | ---: | ---: |
| Classic EV 1993 | `(4684659, 4684660, 6625109)` | `1,000,000` | `250,000` (`+250,000` inconcl) | `500,000` | `1,000,000` |
| Kwiat Zeno `N = 4` | `(1590833, 658944, 1721905)` | `1,000,000` | `530,791` | `469,209` | `1,000,000` |
| Kwiat Zeno `N = 8` | `(628904, 125097, 641225)` | `1,000,000` | `733,133` | `266,867` | `1,000,000` |
| Kwiat Zeno `N = 16` | `(837031, 82440, 841081)` | `1,000,000` | `856,878` | `143,122` | `1,000,000` |
| Kwiat Zeno `N = 32` | `(1917069, 94180, 1919381)` | `1,000,000` | `925,762` | `74,238` | `1,000,000` |
| Kwiat Zeno `N = 64` | `(2791464, 68527, 2792305)` | `1,000,000` | `962,176` | `37,824` | `1,000,000` |
| Kwiat Zeno `N = 128` | `(13284, 163, 13285)` | `1,000,000` | `980,914` | `19,086` | `1,000,000` |
| **Kwiat Zeno `N = 256`** | `(106275, 652, 106277)` | **`1,000,000`** | **`990,411` (`99.04%`)** | **`9,589` (`0.96%`)** | `1,000,000` |

---

## 2. 1,024-Cell Minefield Sweep (`512` Live Bombs + `512` Empty, `Crucible 2`)

| Probing Policy | Bombs Detected Interaction-Free | Bombs Detonated | Bombs Missed | Empty Correct |
| --- | ---: | ---: | ---: | ---: |
| Classical Direct Probe | `0 / 512` | **`512 / 512` (`100.0%`)** | `0 / 512` | `512 / 512` |
| Classic EV 1993 | `126 / 512` | `279 / 512` | `107 / 512` | `512 / 512` |
| Kwiat Zeno `N = 16` | `430 / 512` | `82 / 512` | `0 / 512` | `512 / 512` |
| Kwiat Zeno `N = 64` | `492 / 512` | `20 / 512` | `0 / 512` | `512 / 512` |
| **Kwiat Zeno `N = 256`** | **`506 / 512` (`98.8%`)** | **`6 / 512` (`1.17%`)** | **`0 / 512`** | **`512 / 512`** |

---

## 3. SLAZ (2013) Chained Quantum Zeno Counterfactual Communication (`Crucible 3`)

| `(M, N)` | Bit `0` (OPEN): `Port A` | `Port B` (err) | `D3` Abort | Bit `1` (BLOCK): `Port B` | `Port A` (err) | `Bob` Hit Abort |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `(4, 32)` | `530,795` | `0` | `469,205` | `826,399` | `2,008` | `171,593` |
| `(8, 64)` | `733,136` | `0` | `266,864` | `842,686` | `2,176` | `155,138` |
| `(16, 128)` | `856,812` | `0` | `143,188` | `850,945` | `2,218` | `146,837` |
| **`(16, 256)`** | **`856,816`** | **`0`** | `143,184` | **`921,915`** | **`576`** | `77,509` |

- **64-Bit Counterfactual Transfer (`(M=16, N=256)`):**
  - Sent `0xDEADBEEFCAFEBABE` → Received **`0xDEADBEEFCAFEBABE` (`64 / 64` bits exact!)**
  - Accepted zero-channel-particle bits: **`64 / 64`** · Honest aborted/retried trials: **`5`** (`69` total attempts)

---

## 4. Low-Scar Living `PHYSIS` Gel Probing (`256` Cells = `128` Hot + `128` Cold, `Crucible 4`)

| Probing Policy | Classification Accuracy | Hot Cells Preserved Unscarred | Hot Cells Scarred | Mean Memory Scar `ΔK` |
| --- | ---: | ---: | ---: | ---: |
| Classical Direct Probe | `256 / 256` | `0 / 128` (`0.0%`) | `128 / 128` (`100.0%`) | `20.00` |
| Classic EV 1993 | `228 / 256` | `42 / 128` (`32.8%`) | `58 / 128` (`45.3%`) | `9.06` |
| Kwiat Zeno `N = 32` | `256 / 256` | `124 / 128` (`96.9%`) | `4 / 128` (`3.1%`) | `0.62` |
| **Kwiat Zeno `N = 256`** | **`256 / 256`** | **`126 / 128` (`98.4%`)** | **`2 / 128` (`1.6%`)** | **`0.31` (`64×` lower!)** |

---

## 5. Failure Boundaries: Semi-Transparent Bombs (`C5`) & Phase-Jitter Goldilocks (`C6`)

### Crucible 5 · Semi-Transparent Bomb Opacity Sweep (`N = 64`)
| Opacity (`ppm`) | `IFM (Port A)` | `Boom (Absorbed)` | `False Empty (Port B)` |
| ---: | ---: | ---: | ---: |
| `0` (Empty) | `0` | `0` | `1,000,000` |
| `100,000` (`10%`) | **`305,994`** | **`603,123`** (`16×` surge!) | `90,883` |
| `250,000` (`25%`) | `612,098` | `371,527` | `16,375` |
| `500,000` (`50%`) | `805,899` | `191,242` | `2,859` |
| `1,000,000` (`100%`) | **`962,176`** | **`37,824`** | `0` |

### Crucible 6 · Arm Phase Decoherence Wall (`5.72°/cycle` Random Jitter, `32` Seeds)
| Cycles `N` | `Empty → B` Mean (`ppm`) | `Bomb → IFM` (`ppm`) | Joint Goldilocks Score (`ppm`) |
| ---: | ---: | ---: | ---: |
| `4` | `995,024` | `530,791` | `528,149` |
| `8` | `991,946` | `733,133` | `727,228` |
| `16` | `980,244` | `856,878` | `839,949` |
| **`32` (`N*` peak!)** | **`969,191`** | **`925,762`** | **`897,240`** |
| `64` | `909,187` | `962,176` | `874,797` |
| `128` | `907,723` | `980,914` | `890,398` |
| `256` | **`744,114`** (coherence collapse!) | `990,411` | `736,978` |
