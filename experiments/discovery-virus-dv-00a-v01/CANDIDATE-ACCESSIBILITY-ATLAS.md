# DV-00A · Candidate Accessibility Atlas

**Campaign:** `discovery-virus-dv-00a-v01` (V02 Closeout)  
**Receipts:** `artifacts/receipts/EXACT-SPAN-SCORE.json`, `artifacts/receipts/R05-ALEX-BEHAVIORAL-DIFF.json`, `artifacts/receipts/bench-summary.json`, `artifacts/receipts/REFERENCE-INTEGRITY-RECEIPT.json`  

## 1. Scope & Honesty Boundary

- **Authored Engineering Fixtures (`F01–F12`, `72` docs, `186` gold spans, `45` entries, `35` patterns):** Verify mechanical contract behavior (`OC01–OC10` + `F01–F12`). `A1` `F1 = 1.000` is an instrument-contract consistency check, **not** an independent generalization claim.
- **Planned Scientific Evaluation Population (`note_c398bac394784934`, `3,840` docs, `FM01–FM12`):** Deferred beyond `DV-00A.1` (`OUT_OF_SCOPE` / `NOT_RUN` in this phase).
- **Shortrun (`docs/shortrun.md`):** Unlabeled performance workload (`26,182` whitespace words, `86` R05 entities). Metrics measure emitted candidate hypotheses, filter attrition, and overlap preservation — not semantic accuracy.

## 2. Exact Hit-by-Hit Behavioral Parity Against R05 `phoenix-alex`

Using external read-only verifier `tools/r05-verifier` compiled against `C:/code land/phoenix-library-shell-integrated-20261203/crates/phoenix-alex` (`R05-ALEX-BEHAVIORAL-DIFF.json`):
- **Shortrun (`docs/shortrun.md`):** `100` surfaces, `1,364` vs. `1,364` hits, **`0` hit-by-hit mismatches** (`start`, `end`, `source`, and `resolution` verified on every hit).
- **72 Fixtures:** `45` surfaces, `174` vs. `174` hits, **`0` hit-by-hit mismatches**.

This establishes exact behavioral equivalence (not merely aggregate count agreement) between `dv00a::alex` and the pinned R05 reference crate.

## 3. Authored Fixture Accessibility (`72` Docs, `186` Gold Spans)

`EXACT-SPAN-SCORE.json` reports four contracts on identical fixture documents:
1. **`A0` pre-filter (`raw_boundary_spans`):** whole-word automaton matches before leftmost-longest overlap suppression and proper-name capitalization gating.
2. **`A0` post-filter (`lexicon.scan`):** exact R05 Alex output after leftmost-longest selection and capitalization gating.
3. **`A0` R05-strict (`explicit_capitalized_unique`):** Phoenix R05 scene-authority admission filter (explicit label/alias + capitalized + unique entity ID).
4. **`A1` (`matcher_a1`):** compiled variable-slot recognition with no capitalization gate and full overlap preservation.

| Family | Gold | A0 Pre-Filter (P / R / F1) | A0 Post-Filter (P / R / F1) | A0 R05-Strict (P / R / F1) | A1 (P / R / F1) |
|---|---:|---:|---:|---:|---:|
| `F01_unicode_decoding` | 18 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 0.67 / 0.80 | 1.00 / 1.00 / 1.00 |
| `F02_source_byte_offsets` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 |
| `F03_normalization_collisions` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 |
| `F04_sentence_boundaries` | 6 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 |
| `F05_multiword_spans` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 |
| `F06_overlapping_candidates` | 12 | **1.00 / 1.00 / 1.00** | **1.00 / 0.50 / 0.67** | 1.00 / 0.50 / 0.67 | **1.00 / 1.00 / 1.00** |
| `F07_lowercase_surfaces` | 18 | **1.00 / 1.00 / 1.00** | **1.00 / 0.67 / 0.80** | **1.00 / 0.33 / 0.50** | **1.00 / 1.00 / 1.00** |
| `F08_ambiguous_aliases` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | **1.00 / 0.50 / 0.67** | 1.00 / 1.00 / 1.00 |
| `F09_deterministic_ordering` | 48 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 |
| `F10_concentrated_anchor` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 0.00 / 0.00 / 0.00 | 1.00 / 1.00 / 1.00 |
| `F11_common_anchor` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 0.00 / 0.00 / 0.00 | 1.00 / 1.00 / 1.00 |
| `F12_rare_anchor` | 12 | 1.00 / 1.00 / 1.00 | 1.00 / 1.00 / 1.00 | 0.00 / 0.00 / 0.00 | 1.00 / 1.00 / 1.00 |
| **Total (`12` families)** | **186** | **1.00 / 1.00 / 1.00 (186/186)** | **1.00 / 0.9355 / 0.9667 (174/186)** | **1.00 / 0.6452 / 0.7843 (120/186)** | **1.00 / 1.00 / 1.00 (186/186)** |

## 4. Shortrun Candidate Multiplicity & Reconciled Output (`V02`)

### `A0` Pre-Filter → Post-Filter Funnel (`REG`, `86` Entities, `100` Surfaces)
- Raw automaton occurrences: **2,117** → Leftmost-longest selected: **1,956** (`-161` overlaps) → Boundary-rejected: **550** → Capitalization-rejected: **42** → `A0` hits: **1,364** (`1,228` unique + `136` ambiguous) → R05-strict (`explicit_capitalized_unique`): **1,158** across **55** distinct entities.

### `A1` (`A1_SLOT_ONLY`) & `A1_COMBINED` Emitted Work (`2,204` Sentences)
Note: `unique_candidates` are `(start, end, sentence, pattern_id)` pattern hypotheses (not entities); `reconciled_spans` merge `A0` lexical hits and `A1` slot candidates by `(start_byte, end_byte)` while preserving multiplicity counts.

| Inventory | Raw Slot Cands | Sentence Rejected | Unique Slot Cands | Unique Slot Spans | `A1_COMBINED` Reconciled Spans (`A0` + `A1`) |
|---|---:|---:|---:|---:|---:|
| `P16` | 730 | 126 | 604 | 486 | 1,850 |
| **`P64` (primary)** | **2,174** | **331** | **1,843** | **1,156** | **2,520** |
| `P256` | 5,027 | 774 | 4,253 | 2,337 | 3,701 |
| `FX` (fixtures) | 216 | 0 | 216 | 186 | 186 |
