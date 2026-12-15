# DV-00A.2 Contextual Collision Atlas (`CONTEXTUAL-COLLISION-ATLAS`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipt:** [`artifacts/receipts/CONTEXTUAL-COLLISION-ATLAS.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/CONTEXTUAL-COLLISION-ATLAS.json)  
**Scope Note:** Empirical Bayes ceilings measure in-population ambiguity over `3,120` grounded observations (`Acquisition` + `Eval`) mapping to identical exact 64-bit sparse feature vectors (`0` hash collisions). These are **representational ambiguity bounds**, not held-out accuracy.

---

## 1. Feature-Equivalent Conflict Census Across Representations

| Representation | Total Obs | Distinct Feature Vectors | Conflicting Eq. Classes | Conflicting Obs | Irreducible Error Obs | Empirical Bayes Ceiling |
|---|---:|---:|---:|---:|---:|---:|
| `C0_SHAPE` | 3,120 | 9 | 7 | 2,988 | 1,932 | **0.3808** |
| `C0_SURFACE` | 3,120 | 493 | 54 | 832 | 560 | **0.8205** |
| `C1_WINDOW` | 3,120 | 46 | 0 | 0 | 0 | **1.0000** |
| `C1_WINDOW+C2_FRAME` | 3,120 | 52 | 0 | 0 | 0 | **1.0000** |
| `CONTEXT_ONLY (C1..C4)` | 3,120 | 314 | 0 | 0 | 0 | **1.0000** |
| `NO_RAW_SURFACE (C0_SHAPE+C1..C4)` | 3,120 | 589 | 0 | 0 | 0 | **1.0000** |
| `ALL (C0..C4)` | 3,120 | 2,608 | 0 | 0 | 0 | **1.0000** |

---

## 2. Structural Interpretations

1. **Surface shape alone collapses catastrophically (`0.3808` ceiling):** `1,800` 2-token titlecased mentions (`Person`, `Org`, `Place`, `NamedArtifact`, and capitalized `NonEntity` distractors) share the exact same `C0_SHAPE` vector (`[460, 460, 376, 376, 128]`), proving orthogonally balanced synthetic orthography cannot separate classes without context.
2. **Raw surface identity alone collides on polysemy, homonyms, and OOV mentions (`0.8205` ceiling):** `384` novel/unseen `Eval` mentions collapse onto a single `"OOV"` vector (`[96, 96, 80, 80, 32]`), while homonyms (`Phoenix` `[5,6,6,5,4]`, `Atlas` `[5,5,5,5,5]`, `Vega` `[5,5,5,5,5]`) distribute uniformly across all 5 classes when context is hidden.
3. **Directional window (`C1`) and full `C1..C4` context break every grounded label collision (`1.0000` Bayes ceiling):** Adding immediate directional windows (`46` equivalence classes) suffices to separate all grounded class-context combinations in the synthetic population. However, reaching high **held-out precision on unfamiliar contexts (`US_UC`) and small budgets (`S8`/`S32`)** still depends on discriminator generalization across unseen window tokens — as measured separately in [`MARGINAL-FEATURE-UTILITY-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/MARGINAL-FEATURE-UTILITY-ATLAS.md).
