# Feature Dependence Atlas (`C0..C4` vs Generalized `C5` ABI)

**Implementation:** [src/features_m4.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/src/features_m4.rs)  
**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)

## 1. Representation Channels Compared

1. **Parent Frozen ABI (`C0..C4`):** Literal surface hashes, raw cased orthographic bitflags (`SHAPE_UPPER_START`, `SHAPE_ALL_UPPER`), exact context token IDs, and literal frame templates. In `ADMISSION-RANKING-ATLAS.md`, capitalization bias in `C0..C4` pushed lowercase gold mentions (`n = 130` in `AR_FRESH`) down to `median 0.0633` (`max 0.0666`).
2. **Generalized Mechanism ABI (`Lane 6`, `C0..C4 + C5`):**
   - `case_invariant_shape`: lowercased hash & shape summary immune to title-vs-lower surface perturbations.
   - `char_affixes`: lowercased character prefixes/suffixes (`fnv` 24-bit hashed) enabling unknown-surface morphology generalization (e.g., `GM06` novel surfaces & types).
   - `context_backoff`: structural context backoff independent of exact lexical context triggers (`GM04`).
   - `mask_surface_identity` / `mask_orthography`: structured training-time dropout (`INVARIANT_MASKED_SURFACE` / `INVARIANT_MASKED_ORTHO`) preventing over-reliance on capitalization or surface memorization.
   - `boundary_relations_c5`: `LocalCandidateIndex` nesting and sibling overlap features.

## 2. Measured Feature Dependence Delta (`GA_MECHANISM_FRESH`)

| Model / Feature Regime | Exact F1 | Joint F1 | Ident. Type Acc | Lowercase Recall (`36`) | Contrast Invariance (`16`) | Label Contrasts (`8`) |
|---|---:|---:|---:|---:|---:|---:|
| `M0_FROZEN_T11_CAL080` (`C0..C4` frozen) | `0.3953` | `0.2907` | `0.5909` | **`0.0000`** (`0/36`) | — | — |
| `M2_FACTORIZED_PARENT_ABI` (`C0..C4` only) | `0.8854` | `0.6254` | `0.9399` | `0.5000` (`18/36`) | **`0 / 16`** | **`0 / 8`** |
| `M2_FACTORIZED_GEN_ABI` (`C0..C4 + C5`) | `0.8875` | `0.7132` | `0.9442` | **`0.8056`** (`29/36`) | — | — |
| `M4_BALANCED_BC3` (`C0..C4 + C5` + masking) | `0.8813` | `0.6998` | `0.9412` | `0.7500` (`27/36`) | **`16 / 16`** | **`8 / 8`** |
| `M5_SHARED_LOCAL_BC3` (`C0..C4 + C5` + mode res.) | `0.8670` | `0.7271` | `0.9481` | **`1.0000`** (`36/36`) | — | — |

## 3. Critical Sensing Boundary (`GM02_ordinary_word_names`)

On `GM02_ordinary_word_names` (`36` uncapitalized ordinary-word 2-word entities in neutral syntax), **`P6_UNION_B02` exposed `0 / 36` candidates**. Because `P6_B02` was frozen by contract, neither `C0..C4` nor `C5` ever observed those spans — establishing a clean distinction between **admission invariance on lowercase spans (`0.75–1.00` once proposed in `GM01`/`GM08`)** and the **frozen sensing blind spot on uncapitalized ordinary phrases (`GM02`)**.
