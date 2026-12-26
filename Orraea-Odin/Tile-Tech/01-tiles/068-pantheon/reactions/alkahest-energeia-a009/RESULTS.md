# PANTHEON-ALKAHEST-a009 · ENERGEIA — Results

- **Campaign:** `PANTHEON-ALKAHEST-a009` (`alkahest-energeia-a009`)
- **Subtitle:** Catalytic activation energy, dormant structures and economic regulation
- **Scientist:** `Luz` · **Engineer:** `Maeris`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-energeia-a009\energeia_a009.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Headline Scale & Safety

| Metric | Result |
|---|---:|
| Native mutation events | **`20,366,000`** (`≥ 20M` target met) |
| Native non-DCE'd evaluations (`sink=0`) | **`208,580,000`** (`≥ 200M` target met) |
| Native activation / reconstruction decisions | **`308,256`** (`≥ 100K` target met) |
| `E02` lazy `O(1)` invalidation throughput | **`20,000,000` muts in `101 ms` (`5 ns/mut`)** |
| Stale-plan escapes (Python + Odin) | **`0` / `0`** (`2,387` stale rejections in Python) |
| Evaluation mismatches (Python + Odin) | **`0` / `0`** |

## 2. Blade-Bank Crossover (`ACTIVATION-ENERGY-ATLAS.csv`)

| Active blades | Groups | `C00` direct (`ms`) | `E07` catalyzed (`ms`) | Speedup | Evals |
|---:|---:|---:|---:|---:|---:|
| `4` | `1` | `181` | `385` | `0.46×` | `28,000,000` |
| `16` | `4` | `501` | `629` | `0.79×` | `28,000,000` |
| `64` | `8` | `1,797` | `1,914` | `0.93×` | `28,000,000` |
| **`256`** | `16` | **`3,128`** | **`2,930`** | **`1.06×`** | `12,000,000` |
| **`1024`** | `32` | **`4,237`** | **`2,821`** | **`1.50×`** | `4,000,000` |
| **`4096`** | `32` | **`6,082`** | **`2,625`** | **`2.31×`** | `1,500,000` |

## 3. METABOLE Regression Recovery (`METABOLE-REGRESSION.csv`, `n=64`, `bank=64`)

Recovered from `METABOLE`'s `0/6` to **`3/6` ecologies beating `C00` direct packed**:
- **Wins (`e07 < c00`):** `separator_preserving` (`12.78 ms` vs `14.93 ms`), `separator_breaking` (`15.25 ms` vs `16.16 ms`), `high_mut_low_eval` (`1.18 ms` vs `1.45 ms`).
- **Near-tie:** `low_mut_high_eval` (`30.52 ms` vs `30.51 ms`, `+0.04%`).
- **Losses:** `stable_low_strength` (`19.38 ms` vs `14.13 ms`), `growth_and_collapse` (`14.27 ms` vs `12.04 ms`).

## 4. `E04` Maintenance Inhibition (`MAINTENANCE-INHIBITION.csv`)

Under `near_threshold_oscillation` (`20,000` cycles):
- Activations reduced **`25,000 → 5,000`** (`5.0×` fewer).
- Wasted activations reduced **`20,000 → 5,000`** (`4.0×` fewer).
- Total time reduced **`44,400 ns → 35,500 ns`** (`-20%`).

## 5. Separate Verdicts (A–J)

- **A. Mathematical correctness:** `PASS` (exact discrete ski-rental `k* = floor(A/s)` buy-before-`k*+1` ratio `1.883 ≤ 2.000`, `0` violations; post-step overshoot `2.500` documented).
- **B. Exact authoritative execution:** `PASS` (`0` eval mismatches across `208.58M` native + `2,433` Python evals).
- **C. Bounded state & stale-plan safety:** `PASS` (`0` stale escapes; `2,387` rejections).
- **D. Recovery of METABOLE regression losses:** `PARTIAL` (`0/6 → 3/6` wins vs `C00` at `bank=64`, `1` near-tie).
- **E. Positive lifecycle economics on genuinely catalytic populations:** `PASS` for `bank ≥ 256` (`1.06×–2.31×`), `FAIL` for `bank ≤ 64` (`0.46×–0.93×`).
- **F. Online regulation under changing demand:** `PASS` (`E04` cut wasted activations `4×`).
- **G. Predictive accuracy of economic models:** `PASS` (stationary break-even predicted bank crossover and oscillation failure cleanly).
- **H. Competitive guarantees under restricted assumptions:** `PASS` under stationary buy-before-`k*+1` (`1.883×`); `FAIL` when assumptions break (4 adversarial counterexamples in `ADVERSARIAL-SCHEDULES.json`).
- **I. Held-out robustness:** `PASS` within tested degree-≤-3 GF(2) families.
- **J. Reproducibility & custody:** `PASS` (zero donor edits, verified manifests and R02 registration).
