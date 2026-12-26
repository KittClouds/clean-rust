# PANTHEON-ALKAHEST-a008 · METABOLE — Results

- **Campaign:** `PANTHEON-ALKAHEST-a008` (`alkahest-metabole-a008`)
- **Subtitle:** Dynamic computational chemistry and catalytic reaction networks
- **Scientist:** `Luz` · **Engineer:** `Maeris`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-metabole-a008\metabole_a008.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Headline Verification Summary

| Suite | Metric | Result |
|---|---|---:|
| Python integer crucible | Full exact `2^n` verifications (`n=5, 6`) | `64` (`0` errors) |
| Python integer crucible | Exact `s_min` exterior-strength checks (`n=5, 6`) | `44` (`0` violations) |
| Python integer crucible | Inexpensive invariant events (`n=8..256`) | `1,020,000` (`0` errors) |
| Python integer crucible | Total mutation events | **`1,020,064`** |
| Native Odin crucible | Cumulative mutation events (`n=8..1024` + 1M stream) | **`11,400,000`** |
| Native Odin crucible | Cumulative non-DCE'd evaluations (`sink=4`) | **`104,000,000`** |
| Native Odin crucible | Full blind repair attempts (`8 × 15,000`) | **`120,000`** |
| Native Odin crucible | Classification / evaluation mismatches | **`0` / `0`** |

## 2. Long-Duration Catalytic Debt (`1,000,000` mutations, `n=64`)

From `CATALYTIC-DEBT.csv`:
- Unbounded `C03` delta buffer grows linearly to **`1,000,000`**.
- Bounded `M07` (`MAX_SEP=12`, `MAX_DELTA=32`) keeps live debt strictly **`≤ 32`** (`16` at step `1,000,000`, `10,416` recrystallizations, `249,989` exact fallbacks).

## 3. Multi-Dimension Classification & Repair (`n = 8..1024`)

From `REACTION-ATLAS.csv` and `LOCAL-REPAIR-LEDGER.csv` (`1,300,000` mutations and `15,000` blind repairs per dimension):

| `n` | Classify (`ms`) | Preserving | Extending | Degenerate | Lower-deg | `M07` repair (`ms`) | `C01` rebuild (`ms`) |
|---:|---:|---:|---:|---:|---:|---:|---:|
| `8` | `171` | `518,471` | `440,990` | `178,039` | `162,500` | `4` | `2` |
| `16` | `181` | `487,621` | `487,331` | `162,548` | `162,500` | `6` | `2` |
| `32` | `177` | `487,500` | `487,500` | `162,500` | `162,500` | `5` | `2` |
| `64` | `172` | `487,500` | `487,500` | `162,500` | `162,500` | `5` | `2` |
| `128` | `202` | `487,500` | `487,500` | `162,500` | `162,500` | `8` | `3` |
| `256` | `236` | `487,500` | `487,500` | `162,500` | `162,500` | `9` | `3` |
| `512` | `291` | `487,500` | `487,500` | `162,500` | `162,500` | `11` | `4` |
| `1024` | `327` | `487,500` | `487,500` | `162,500` | `162,500` | `8` | `4` |

## 4. Gate Status (G01–G16)

All 16 gates evaluated honestly; economic failure of `M06` vs `C00` on small active-blade streams is preserved first-class in `NEGATIVE-RESULTS.md` and `DISPATCH-REGRET.csv`.

- **G01** Custody unchanged: verified in `CUSTODY-RECEIPT.json` (`0/0/0`).
- **G02** Integer-only hygiene: `float=0`, `do=0`, zero hardware division in kernels.
- **G03** Contraction-rank perturbation (`|Δrank| ≤ 3`, batch `≤ 3b`): **`0` violations**.
- **G04** Exact small-space exterior-strength perturbation (`|Δs_min| ≤ 1`): **`0` violations**.
- **G05** Separator-survival classification: **`0` errors** (Python + Odin).
- **G06** Coefficient reconstruction: **`0` failures**.
- **G07** Independent point evaluations: **`0` mismatches**.
- **G08** Lower-degree residual maintenance: **`0` errors**.
- **G09** Bounded persistent state + exact fallback: live debt `≤ 32` across `1,000,000` mutations.
- **G10** Blind adaptation: zero future mutation/eval information used by `M01–M07`.
- **G11–G16** Controls, long-duration debt, honest accounting, negative results, and manifests recorded.

## 5. Stop Boundary

Degree-at-most-three Boolean functions only. Zero donor edits, zero creature integration, zero higher-degree promotion, zero production authorization. Qualification remains **`HOLD`**.
