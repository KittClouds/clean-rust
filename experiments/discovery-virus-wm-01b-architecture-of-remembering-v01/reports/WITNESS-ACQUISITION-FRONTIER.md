# Witness Acquisition Frontier (`AQ0–AQ7` Cumulative Ablation)

- **Population:** `DA-REG` (`326` docs = `226 GUM + 100 LitBank`, `200,783` P6 candidates, `15,478` gold typed entities)
- **Register & Policy:** `DR_UNRESTRICTED_REF` (Offline, `R=all`, `k_read=all`) + `SP7_SELECTIVE_PRESERVATION`
- **Baseline Frozen `DVRVGEN2` (`DR0/SP0`):** Joint Typed F1 = `28.89%` (`TP=3,932`, `FP=7,809`, `P=33.49%`, `R=25.40%`)

## Cumulative Acquisition Frontier on `DA-REG`

| Frontier Step | Active Rules | Joint F1 | `Delta Joint F1 (95% CI)` vs Frozen | `GUM (226)` Delta | `LitBank (100)` Delta | `vs DR1_W3` Delta | `r` | `l` | `a` | `f` | Peak Mem (B) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DR0_SP0` | None | 28.89% | `+0.00 pp` | `+0.00 pp` | `+0.00 pp` | — | 0 | 0 | 0 | 0 | 264 |
| `AQ0` | Exact surface | 29.92% | `+1.03 pp [+0.79, +1.27]` | `+0.74 pp` | `+1.47 pp` | `+0.72 pp` | 177 | 33 | 57 | 174 | 545,411 |
| `AQ0..1` | + Case-normalized | 29.92% | `+1.03 pp [+0.79, +1.27]` | `+0.74 pp` | `+1.47 pp` | `+0.72 pp` | 177 | 33 | 57 | 174 | 567,035 |
| `AQ0..2` | + Explicit alias (parens, acronyms, surnames) | 30.00% | `+1.11 pp [+0.87, +1.35]` | `+0.82 pp` | `+1.54 pp` | `+0.80 pp` | 188 | 32 | 67 | 189 | 946,167 |
| `AQ0..3` | + Intro/appositive | 29.99% | `+1.10 pp [+0.87, +1.34]` | `+0.81 pp` | `+1.54 pp` | `+0.80 pp` | 187 | 32 | 66 | 188 | 990,359 |
| `AQ0..5` | + Containment guard & super-entity | 30.01% | `+1.11 pp [+0.88, +1.36]` | `+0.83 pp` | `+1.56 pp` | `+0.81 pp` | 188 | 32 | 68 | 195 | 1,049,031 |
| `AQ0..6` | + Contextual compat | 30.00% | `+1.11 pp [+0.88, +1.35]` | `+0.84 pp` | `+1.54 pp` | `+0.81 pp` | 187 | 31 | 69 | 195 | 1,084,855 |
| `AQ0..7` | + Competing conflict detector | 30.00% | `+1.11 pp [+0.88, +1.35]` | `+0.84 pp` | `+1.54 pp` | `+0.81 pp` | 187 | 31 | 69 | 195 | 1,090,999 |

## Key Findings

1. **Exact surface repetition (`AQ0`) supplies the bulk (`+1.03 pp` of `+1.12 pp`)** of deterministic exact-register recovery (`177` rescued typed mentions, `174` mistyped FPs corrected).
2. **Deterministic aliases (`AQ2`, surname-to-full-name + acronyms + parenthetical definitions) add a clean `+0.08 pp`** across both GUM (`+0.74 -> +0.82 pp`) and LitBank (`+1.47 -> +1.54 pp`), increasing rescues from `177` to `188` and FP fixes from `174` to `189`.
3. **Balanced `AQ7` conflict detection preserves gains** (`+1.12 pp` with `AQ0..7` vs `+1.12 pp` with `AQ0..5`) once weighted consensus balance replaces naive binary conflict aborts.
4. **Associative Ceiling:** Deterministic `AQ0..AQ7` surface/alias/intro rules saturate at `+1.12 pp` (`~1.0–1.4 pp`), leaving the remaining gap toward `WM-01A` oracle bounds (`>= 2.0 pp`) to non-surface associative/contextual memory (`Stage B4`).
