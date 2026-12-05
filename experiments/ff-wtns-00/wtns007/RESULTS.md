# WTNS-007 · Menu Admission Repair — Development Report

**Disposition:** `WTNS_007_MENU_REPAIRS_VALIDATED_CANDIDATE_FREEZE_WITHHELD_PROPOSER_POLARITY_DEFECT`  
**Candidate frozen:** `false` (menu repairs validated; combined stack freeze withheld on `zero_unsupported_interpretation` and primary `r02` conflict exit checks)  
**Frozen parent artifacts preserved unchanged:**
- `D:\wtns004\v01-freeze` (`9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7`)
- `D:\wtns005\v01-freeze` (`7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014`)
- `wtns006/proposer_v06.py` (`obligation_ranked_k8`, `226883de6914509cbc43364df39e0a6ffd3f75596eb5d33334a8a091ef4432bf`, 100% untouched)
- Zero fresh qualification packets opened; zero neural models added; zero live custody integration; zero post-unblinding edits.

---

## 1. Three Implemented Menu Repairs (`menu_v07.py`)

Keeping `REGION_LIMIT = 24`, `TOKEN_LIMIT = 2048`, and frozen `obligation_ranked_k8` completely unchanged:

1. **R1 · Header-cost decoupling (`decouple_headers`):**
   - Decouples repeated breadcrumb heading tokens from the per-region body cap (`REGION_TOKENS = 360`; `TABLE_BODY_TOKENS = 720` for intact Markdown tables while strictly enforcing `REGION_BYTES = 1800` and charging every body token in full).
   - Deduplicates unique pinned context spans (headings & table headers) per side so each unique heading span is charged **at most once per side** against `token_limit`.
2. **R2 · Sub-window occlusion prevention (`anti_occlusion`):**
   - Allows a strictly containing parent window `W` to subsume already-chosen sub-windows `{S_1..S_m}` on exact net marginal token delta, paired with gentler length damping `(120 + eff_cost)^0.35` and a bounded multi-block completeness term.
3. **R3 · Bounded cross-heading consolidation (`cross_heading`):**
   - Post-selection consolidation of directly contiguous selected sibling sections (separated **only** by 1–2 Markdown heading lines and whitespace — **zero** skipped prose blocks, never swallowing unheaded frontmatter, shared root H1, max 1 transition, `<= 2048` bytes, `<= 540` body tokens, `<= 2` consolidations per side, requiring `>= 2` shared query/subject terms or a shared parent H2 with `>= 2` shared content words).

---

## 2. Component Ablation Results (Frozen `obligation_ranked_k8` Throughout)

Receipt: [`artifacts/wtns007_ablation_results_v01.json`](artifacts/wtns007_ablation_results_v01.json)

### Primary Matched-Budget Slice (`wtns005_primary_matched`, capped at exact incumbent spend per case)

| Arm | Complete Witnesses (M/T) | Excerpts (M/T /19) | Adverse (M/T /12) | Conflict (M/T /1) | Claims (M/T /15) | Span IoU | Byte Prec | Tightness | Menu Tok | Menu p50 | Prop p50 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `wtns005_baseline` | 1 / 1 (/6) | 7 / 6 | 4 / 3 | 0 / 0 | 3 / 3 | 0.258 | 0.363 | 4.76× | 8,019 | 29.34 ms | 25.75 ms |
| `r1_header_decouple` (+R1) | 2 / 2 (/6) | 10 / 9 | 6 / 5 | 0 / 0 | 5 / 5 | 0.292 | 0.382 | 3.32× | 8,055 | 51.92 ms | 33.78 ms |
| `r1_r2_anti_occlusion` (+R1+R2) | **3 / 3 (/6)** | **11 / 10** | **7 / 6** | 0 / 0 | **7 / 7** | 0.288 | 0.364 | 3.24× | 8,078 | 63.28 ms | 37.02 ms |
| **`wtns007_full_repairs` (+R1+R2+R3)** | **3 / 3 (/6)** | **11 / 10** | **7 / 6** | 0 / 0 | **7 / 7** | **0.292** | **0.361** | **3.41×** | **8,082** | **52.10 ms** | **27.70 ms** |

- Paired family summary (`wtns007_full_repairs` vs `wtns005_baseline`, matched):
  - Complete witnesses: family mean **`+0.333`** (`2` gains: `r01`, `r06`; `0` regressions; `4` ties).
  - Typed complete excerpts: **`+4`** (`6/19 → 10/19`); typed adverse: **`2.0×`** (`3/12 → 6/12`); typed complete claims: **`2.33×`** (`3/15 → 7/15`).

### Primary Full-Budget Slice (`wtns005_primary_full`, 2,048-token budget)

| Arm | Complete Witnesses (M/T) | Excerpts (M/T /19) | Adverse (M/T /12) | Conflict (M/T /1) | Claims (M/T /15) | Span IoU | Byte Prec | Tightness | Menu Tok | Menu p50 | Prop p50 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `wtns005_baseline` | 2 / 2 (/6) | 8 / 7 | 5 / 4 | 0 / 0 | 4 / 4 | 0.282 | 0.380 | 3.96× | 10,600 | 31.27 ms | 52.17 ms |
| `r1_header_decouple` (+R1) | 2 / 2 (/6) | 11 / 10 | 7 / 6 | 0 / 0 | 5 / 5 | 0.311 | 0.398 | 3.41× | 10,275 | 52.81 ms | 51.62 ms |
| `r1_r2_anti_occlusion` (+R1+R2) | 3 / 3 (/6) | 13 / 11 | 9 / 7 | 0 / 0 | 9 / 7 | 0.309 | 0.365 | 3.73× | 10,367 | 53.48 ms | 49.41 ms |
| **`wtns007_full_repairs` (+R1+R2+R3)** | **3 / 3 (/6)** | **13 / 12** | **9 / 8** | 0 / 0 | **9 / 9** | **0.310** | **0.345** | **3.21×** | **10,372** | **58.18 ms** | **40.83 ms** |

- **Exact mechanism attribution across repairs:**
  - **R1** recovered `r01/b1`, `r02/a4`, `r05/a1` (menu), `r05/b3` (typed-cited), and `r06/a1` (matched), while spending **228 fewer menu tokens** on full than baseline (`10,372` vs `10,600`).
  - **R2** eliminated sub-window occlusion on `r01/a1` (turning `r01` into a complete witness on both matched and full!) and admitted `r04/a2` on full.
  - **R3** consolidated `r04`'s contiguous `Bounded memory` + `Certified performance` sections into one intact cross-heading region, lifting `r04/a2` from menu-only (`M`) to **typed-cited (`T`)** — achieving **9/9 (100%) typed citation of all menu-admitted claims** on full while **cutting frozen proposer p50 latency from `52.17 ms` to `40.83 ms`**!

### Complementary Opened Slices (`wtns003_full` & `wtns004_full`)

- **`wtns003_full`:** Complete typed witnesses `0/5 → 2/5`, typed complete excerpts `11/28 → 19/28` (+73%), typed adverse `3/7 → 4/7`, typed conflict preserved `1/1`.
- **`wtns004_full`:** Complete typed excerpts `13/16 → 14/16`, witnesses preserved `4/2/4`, typed adverse preserved `5/7`, typed conflict preserved `1/1`.

---

## 3. Runtime Scaling Curve & Bounded-24 Operational Ceilings (`N = 4..24`)

Receipt: [`artifacts/runtime_scaling_v07.json`](artifacts/runtime_scaling_v07.json)

### Controlled Exact-`N` Frozen Proposer Scaling (`obligation_ranked_k8` vs `frozen_lexical`)

| `N` Regions | `obligation_ranked_k8` p50 | `obligation_ranked_k8` p95 | `frozen_lexical` p50 | Ratio (`k8 / lex`) | Peak Traced Mem |
|---:|---:|---:|---:|---:|---:|
| 4 | 8.81 ms | 14.24 ms | 0.12 ms | 74.9× | 43.2 KiB |
| 8 | 18.98 ms | 37.03 ms | 0.17 ms | 114.0× | 66.6 KiB |
| 12 | 31.74 ms | 51.89 ms | 0.20 ms | 158.6× | 71.3 KiB |
| 16 | 45.38 ms | 76.47 ms | 0.22 ms | 208.7× | 71.3 KiB |
| 20 | 67.59 ms | 103.73 ms | 0.23 ms | 289.9× | 71.7 KiB |
| **24** | **84.84 ms** | **164.24 ms** | **0.24 ms** | **353.4×** | **84.0 KiB** |

- Empirical frozen-proposer scaling exponent (`N = 4 → 24`): **$\alpha = 1.264$** (super-linear due to the redundant `O(N^2)` pairwise conflict loop inside frozen `proposer_v06.py`).

### End-to-End Bounded-24 Scaling (`menu_v07` + frozen `obligation_ranked_k8`, `TOKEN_LIMIT = 2048`)

| Region Cap | Mean Actual `N` | Max Actual `N` | Menu p50 | Menu p95 | Proposer p50 | E2E p50 | E2E p95 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 4 | 3.83 | 4 | 47.41 ms | 73.63 ms | 10.59 ms | 57.32 ms | 95.52 ms |
| 8 | 7.00 | 8 | 51.35 ms | 91.08 ms | 30.49 ms | 83.24 ms | 145.97 ms |
| 12 | 9.00 | 11 | 57.77 ms | 90.51 ms | 42.38 ms | 108.54 ms | 145.54 ms |
| 16 | 9.83 | 12 | 57.98 ms | 95.10 ms | 43.46 ms | 104.71 ms | 151.07 ms |
| 20 | 10.00 | 12 | 63.57 ms | 94.50 ms | 43.24 ms | 112.78 ms | 161.07 ms |
| **24** | **10.00** | **12** | **68.74 ms** | **111.03 ms** | **51.94 ms** | **121.89 ms** | **179.73 ms** |

- **All 6 operational runtime ceilings PASSED:** Menu `<= 100 / 200 ms`, exact-`N=24` proposer `<= 150 / 300 ms`, bounded-24 E2E `<= 200 / 400 ms` (>2× p95 headroom).

---

## 4. Independent Blinded Review Results (Region Irrelevance & Semantic Review)

Receipts: [`blind_review_commitment_v07.json`](artifacts/blind_review_commitment_v07.json) · [`blind_judgments_v07.json`](artifacts/blind_judgments_v07.json) · [`blind_review_score_v07.json`](artifacts/blind_review_score_v07.json)

Two independent read-only blinded reviewers adjudicated `101` deduplicated opaque regions (`reg_*`) and `24` opaque proposal bundles (`bnd_*`) across `wtns005_primary_matched` and `wtns005_primary_full` without access to arm identities, code, or `blind_score_map_v07.json`.

| Slice & Arm | Regions (Rel / Irr / Unc / Tot) | Blinded Irrelevance | All-Axis Exact Claims | Prop Exact Claims | Polarity Wrong | Unsupported Interpretation |
|---|---:|---:|---:|---:|---:|---:|
| Matched · `wtns005_baseline` | 18 / 10 / 2 / 30 | 33.3% | 2 / 15 | 5 / 15 | 4 | **2 / 6 (FAIL)** |
| Matched · **`wtns007_full_repairs`** | 18 / 10 / 2 / 30 | **33.3%** | **4 / 15 (2.0×)** | **8 / 15 (+60%)** | 6 | **2 / 6 (FAIL)** |
| Full · `wtns005_baseline` | 17 / 13 / 0 / 30 | 43.3% | 4 / 15 | 8 / 15 | 5 | **2 / 6 (FAIL)** |
| Full · **`wtns007_full_repairs`** | **20 / 8 / 2 / 30** | **26.7% (-16.7 pp)** | **6 / 15 (+50%)** | **10 / 15 (+25%)** | 5 | **3 / 6 (FAIL)** |

### Why Candidate Freeze Is Withheld (Exact Root-Cause Isolation)

1. **`zero_unsupported_interpretation` FAILED on BOTH baseline (`2/6` matched, `2/6` full) and WTNS-007 (`2/6` matched, `3/6` full):**
   - Every single unsupported interpretation was caused by **frozen `obligation_ranked_k8` (`wtns006/proposer_v06.py`)** — NOT by `menu_v07.py`:
     - **`r03` (both arms, both slices):** `proposer_v06.py` stamps `role="contradiction" / extended_polarity="conflicted"` on complementary Native Reward Observation v1 spec sections containing no contradiction, and stamps `polarity="denied" / extended_polarity="withdrawn"` on the active v1 Future-stability observer policy (lexically triggered by the word `"retract"`).
     - **`r02` (both arms, both slices):** `proposer_v06.py` marks `"(untested)"` regimes as `polarity="denied"` (baseline) and stamps `role="contradiction"` on standalone descriptive sections (WikiText-103 NLL reading, Exp-6 setup) without opposing spans inside the proposal's own bundle (WTNS-007).
     - **`r05` (WTNS-007 full):** When WTNS-007's cleaner menu admitted richer multi-block sections, `proposer_v06.py`'s `detect_cross_region_conflict_pairs` fired false-positive `role="contradiction"` labels on standalone Open gates / Active-head comparison / Native optimization sections.
2. **Primary `r02` LoopUS conflict recall remains `0/1`:**
   - While WTNS-007 recovered `r02/a4` and preserved `1/1` typed conflicts on both `wtns003_full` and `wtns004_full`, `r02/b1` and `r02/a1` share zero literal query tokens in their body text (using experimental notation `Exp-5`, `warm-start`, `c=4, N=3`, `g₀=0.5` rather than the question's wording `"gradient detachment"` / `"loss target"`).

---

## 5. Authority Boundary & Unit Tests

- **Frozen Rust verifier (`D:\wtns005\v01-freeze\wtns-verify-hardened.exe`):** 100% of proposals across `wtns005_primary_matched` and `wtns005_primary_full` verified with **`0` rejected**, **`100%` State 3 `proposed`**, **`0` State 4 documentary promotions**, and **`0` State 5 governing promotions**.
- **Hardened sandbox authority controls ([`artifacts/authority_replay_v07.json`](artifacts/authority_replay_v07.json)):** **`38/38` PASS byte-exact** (`fresh_source_cases: 0`, `operational_keys: false`).
- **Unit tests ([`test_menu_v07.py`](test_menu_v07.py)):** **`4/4` PASS** (R1 header decoupling & deduplication, R2 subsumption anti-occlusion, R3 bounded cross-heading consolidation + H1 root guard, budget & determinism invariants).

---

## 6. Recommended Next Experiment (`WTNS-008`)

Keep `menu_v07.py` **fixed** (`f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589`) and isolate the proposer-side defect in **WTNS-008 · Polarity & Conflict-Bundle Grounding Repair**:
1. Never emit `role="contradiction" / extended_polarity="conflicted"` on a single-sided standalone section; require explicit opposing spans inside the **same** proposal bundle.
2. Guard `classify_extended_polarity` against inverting active specification rules (`"retract"` as mechanism) or open `"(untested)"` caveats into `denied`/`withdrawn`, while fixing missed `withdrawn` (`r01-c2`) and `unresolved` (`r05-c2`) labels.
3. Precompute per-region conflict features once and remove the redundant second `detect_cross_region_conflict_pairs` call in `proposer_v06.py` (~3–5× proposer speedup without changing scaling ceilings).
