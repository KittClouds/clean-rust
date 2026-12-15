# DV-00A.2 Context & Sentence Geometry Atlas (`CONTEXT-GEOMETRY-ATLAS`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipt:** [`artifacts/receipts/CONTEXT-GEOMETRY-ATLAS.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/CONTEXT-GEOMETRY-ATLAS.json)  
**Question Investigated:** How V02 ASCII-quote sentence segmentation (`v02_ascii`, `2,204` sentences on `shortrun.md`) compares against UTF-8 closing curly-quote boundary handling (`unicode_closing_quotes`: `”`, `’`, `»`, `›`) and R05 `.structural.pnss` (`2,361`), and whether residual curly-quote/dialogue disagreements change candidate accessibility or Stage C discrimination accuracy.

---

## 1. Sentence Boundary Comparison (`shortrun.md` & Locked `Eval`)

| Policy | `shortrun.md` Sentences | `shortrun.md` Tokens | Delta vs. R05 (`2,361`) | `Eval` Sentences | `F06` Token-Aligned | `F06` Native Accessible | `A3_LOGISTIC` Overall F1 | `A3_LOGISTIC` `F06` Exact / Joint F1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`v02_ascii` (V02 default)** | **2,204** | 26,179 | `-157` | 2,320 | 80 / 80 | 80 / 80 | **0.9287** | 0.9275 / 0.9275 |
| **`unicode_closing_quotes`** | **2,418** | 26,179 | `+57` | 2,360 | 80 / 80 | 80 / 80 | 0.9202 | **0.9343 / 0.9343** |

- **Exact end-offset overlap on `shortrun.md`:** All `2,204` `v02_ascii` boundaries remain intact inside `unicode_closing_quotes` (`shared_end_offsets = 2,204`, `v02_only = 0`), while `unicode_closing_quotes` adds **`214` new sentence breaks** after UTF-8 dialogue closings (e.g., `...I come in peace!”`, `...open it this time.”`, `...payment soon.”`).
- **Remaining delta vs. R05 (`2,418` vs. `2,361`, `+57`):** V02 `v02_ascii` splits `483` blank-line/markdown heading breaks that R05 kept joined while missing `645` curly-quote boundaries (`net -157`), whereas `unicode_closing_quotes` recovers dialogue closings without altering the blank-line policy.

---

## 2. Empirical Tradeoff on Masked `C3` Context & Candidate Reachability

1. **Accessibility & tokenization invariance:** Both policies align **`80/80` (`100%`)** of `F06_boundaries_quotes` gold mentions cleanly to exact tokens and maintain **`80/80` (`100%`)** native `A1` candidate accessibility (`26,179` identical tokens on `shortrun.md`).
2. **Local quote purity vs. dialogue-tag leakage (`C3` vs. `C4`):**
   - On `F06_boundaries_quotes` itself (`40` quoted Eval docs), splitting after `.”` improves `A3_LOGISTIC` Exact & Joint F1 slightly from **`0.9275` → `0.9343` (`+0.0068`)** because the trailing `"she noted."` tag no longer merges into a multi-sentence run as `C3` noise.
   - Across all `960` Eval docs, overall `A3_LOGISTIC` shifts `-0.0085` (`0.9287` → `0.9202`) because breaking attribution clauses (`"she noted."`) alters the calibration/margin distribution slightly under uncalibrated logits. Keeping `v02_ascii` as the primary baseline preserves exact V02 backward compatibility while isolating curly-quote dialogue segmentation as a transparent `C3` boundary tradeoff rather than chasing the `2,361` historical count.
