# CONSTELLATION · PARTIAL FACTORS, MISSINGNESS & QUERY ANCHORS (`C05`, `C15`)

## Missing-Factor Ranking Reversal (`CP-08`)
With `w = (0.5, 0.5)` on Candidate `A = (0.80, 0.20)` and Candidate `B = (0.70, None)`:
- `S(A) = 0.50`
- `S(B | zero-fill) = 0.35` (A > B)
- `S(B | per-cand renorm) = 0.70` (B > A — rewards missingness!)
- Conservative propagation keeps `S(B) in [0.35, 0.85]`, explicitly overlapping `0.50` to flag uncertainty rather than silently reordering.

## Leak-Free Structural Anchor Recruitment on `H0-SCALE` (`C05`)
Queries possess no native structural coordinate; Top-1 lexical BM25 lands in the gold document `18/24` (`75.0%`), while Top-3 covers `22/24` (`91.7%`).
| Anchor Policy | `R@5` | `R@10` | `MRR@10` | `nDCG@10` |
|---|---:|---:|---:|---:|
| `semantic_only` | 0.4722 | 0.5833 | 0.5747 | 0.4776 |
| `anchor_lex_top1` | 0.4653 | 0.5694 | 0.5880 | 0.4785 |
| `anchor_lex_top3_separate_max` | 0.5417 | 0.6736 | 0.6889 | 0.5756 |
| `anchor_lex_top3_weighted` | 0.5764 | 0.6736 | 0.6628 | 0.5688 |
| `diagnostic_oracle_anchor` (non-deployable bound) | 0.6250 | 0.7639 | 0.8472 | 0.6939 |

**Key lesson:** Single-best anchor errors drop `R@10` below semantic-only (`0.5694` vs `0.5833`), whereas maintaining **3 separate lexical anchor hypotheses (`max`)** raises `nDCG@10` by **+9.8 points** (`0.5756`) with zero target leakage.
