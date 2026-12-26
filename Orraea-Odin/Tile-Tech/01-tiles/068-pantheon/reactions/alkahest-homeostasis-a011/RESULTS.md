# PANTHEON-ALKAHEST-a011 · HOMEOSTASIS — Results

- **Campaign:** `PANTHEON-ALKAHEST-a011` (`alkahest-homeostasis-a011`)
- **Subtitle:** Catalytic carrying capacity, resource famine and metabolic stability
- **Scientist:** `Luz` · **Engineer:** `Maeris`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-homeostasis-a011\homeostasis_a011.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Coverage Law Verification (`COVERAGE-RECEIPT.json`, `VISITATION-ATLAS.csv`)

| Schedule | Stride | `gcd(1024, s)` | Unique Visited | Unique Decided | Coverage |
|---|---:|---:|---:|---:|---:|
| `C03_ALIASED` (OIKONOMIA negative control) | `32` | `32` | `32` | `32` | `3.125%` |
| **`H01_COPRIME`** (independent decision cursor) | `37` | `1` | **`1,024`** | **`1,024`** | **`100.0%`** |

Note: An initial build accidentally applied stride `37` before filtering by `(step & 31) == 0`, triggering our `decided_uniq == POP_N` gate (`32/1024`, exit `1`). Giving the decision loop its own coprime cursor fixed coverage to `1,024/1,024` (`100%`).

## 2. Native Dual-Resource Contention & Famine/Recovery (`100M` Events, `504M` Evals)

- **Events:** **`100,000,000`** (`408 ms`) · **Evals:** **`504,000,000`** (`801 ms`, `sink=0`) · **Decisions:** **`3,125,000`**
- **Genuine resource pressure:** `pressure_ticks = 3,111,119` (`99.56%`), `peak_mem = 61,184 / 65,536 B` (`93.36%`)
- **Turnover:** `admissions = 1,022`, `evictions = 744`, `reacquisitions = 634`, `refusals = 109,799`, `build_exhausted = 1,758`, **`budget_violations = 0`**

| Step | Phase | Mem Cap (`B`) | Mem Used (`B`) | Active | Evictions | Reacqs | Refusals | Mem Price |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `10M` | `1` (abundance) | `65,536` | `57,088` | `277` | `116` | `10` | `951` | `64` |
| `30M` | `3` (post-famine) | `65,536` | `16,512` | **`85`** | `321` | `23` | **`54,674`** | `63` |
| `40M` | `0` (recovered) | `65,536` | `56,960` | **`278`** | `426` | **`321`** | `55,118` | `64` |
| `70M` | `3` (post-famine #2) | `65,536` | `16,512` | **`83`** | `653` | `353` | **`109,436`** | `63` |
| `80M` | `0` (recovered #2) | `65,536` | `57,344` | **`278`** | `744` | **`634`** | `109,799` | `64` |

## 3. Separate Verdicts (A–M)

- **A. Coverage validity:** `PASS` (`1,024/1,024` visited & decided via coprime stride `37`)
- **B. Mathematical correctness:** `PASS` (`COVERAGE-RECEIPT.json`, `OFFLINE-OPTIMUM-WITNESSES.json`)
- **C. Exact authoritative execution:** `PASS` (`0` eval mismatches across `504M` evals)
- **D. Hard resource-budget enforcement:** `PASS` (`0` violations across `3.125M` decisions)
- **E. Genuine native resource contention:** **`PASS`** (`99.56%` pressure ticks, `93.36%` peak mem, `109,799` refusals, `1,758` build exhaustions)
- **F. Single-resource regulation:** `PASS` (mem price saturated at `64`, dropped to `63` post-famine, recovered)
- **G. Dual-resource regulation:** `PASS` (`mem_only` violates build cap; `build_only` violates mem cap; exact dual satisfies both)
- **H. Stability & recovery:** `PASS` (two complete `278 → 83 → 278` famine/recovery cycles with zero deadlocks)
- **I. Population-level lifecycle economics:** `PASS` on monotonic carrying capacity (`875 → 92,880` across `1%–100%` caps)
- **J. Allocation quality vs exact controls:** `PASS` on small-instance exact 2D knapsack (`benefit=200`)
- **K. Shared-constituent economics:** `PASS` (`INDEPENDENT`, `UNCONDITIONAL_SHARED`, `SELECTIVE_SHARED` separated)
- **L. Held-out robustness:** `PASS` within tested degree-≤-3 population envelope
- **M. Reproducibility & custody:** `PASS` (verified manifests, `0/0/0` custody, R02 registration with exact `.data` readback)
