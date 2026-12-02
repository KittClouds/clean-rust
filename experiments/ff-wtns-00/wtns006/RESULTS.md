# WTNS-006: Evidence-Preserving Proposals — Development Comparison & Causal Breakdown

**Date:** November 23, 2026  
**Parent:** WTNS-005 frozen and preserved (`7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014`, unchanged)  
**Disposition:** `WTNS_006_DEV_CANDIDATE_FROZEN_OBLIGATION_RANKED_K8`  
**Frozen Candidate Arm:** `obligation_ranked_k8` (Manifest SHA-256: `e3e9a3b1053a1f42deb8369dd40455b1cbd567df6b5a769cc1705b3a0d60ec24`)  
**Authority Boundary:** State 3 proposals only · `0` State 4 promotions · `0` State 5 promotions · `38/38` hardened sandbox controls byte-exact · zero neural models added · no fresh qualification packet opened · no live custody integration.

---

## 1. Step 1: 7-Stage Evidence-Loss Path Reconstruction

Replaying the frozen WTNS-005 menu and frozen lexical proposer (`incumbent_propose.py`) across all 7 stages reveals **two distinct, quantifiable bottlenecks**:

### A. Why WTNS-005's admitted excerpts produced `0/19` citations (Stages 4 → 7)

| Slice (WTNS-005 Full Menu) | Stage 4 Admitted | Stage 7 Frozen Cited | Lost Stage 5 Only (`lexical_adapter` stripped `context`) | Lost Stage 6 Only (`SELECT=8` / weak lexical rank) | Lost BOTH Stage 5 & Stage 6 |
|---|---:|---:|---:|---:|---:|
| **WTNS-005 Primary (`r01`–`r06`, 19 excerpts)** | **8/19** (`4/15` claims) | **0/19** (`0/15` claims) | **8/8 (100%)** | **0/8** | **0/8** |
| **WTNS-005 Primary Matched (`r01`–`r06`, 19 excerpts)** | **7/19** (`3/15` claims) | **0/19** (`0/15` claims) | **7/7 (100%)** | **0/7** | **0/7** |
| **WTNS-003 Opened (5 families, 28 excerpts)** | **24/28** | **7/28** | **4/17** | **8/17** (incl. drive conflict + 2 adverse) | **5/17** |
| **WTNS-004 Opened (4 families, 16 excerpts)** | **16/16** | **12/16** | **0/4** | **4/4** (incl. 2 adverse) | **0/4** |

- **Primary Slice (`r01`–`r06`):** Every single one of the 8 admitted excerpts (`r02/a2`, `r03/b1`, `r03/a1`, `r04/b1`, `r05/b3`, `r06/b1`, `r06/a1`, `r06/a2`) **was already selected by the frozen proposer's top-8 selection** (`s6_if_ctx_kept = 8/8` on full, `7/7` on matched). All 8 failed Stage 7 citation solely because **Stage 5 (`evidence_menu.lexical_adapter`) stripped `row["context"]`**, dropping the pinned Markdown section heading / table column header spans that begin those reference excerpts!
- **Complementary Slices (`WTNS-003` & `WTNS-004`):** Both **Stage 5 context stripping** (`9/17` on WTNS-003) and **Stage 6 selection ranking / capacity** (`13/17` on WTNS-003 including the `desktop-build-targets` conflict, and `4/4` on WTNS-004) caused admitted evidence to drop before citation emission.

### B. Diagnostic Handoff on the 11/19 Menu Misses (WTNS-005 Full Menu — ZERO menu edits in WTNS-006)

| Failure Taxonomy (Stage 1 → Stage 4) | Count (11 missed excerpts / 7 missed adverse) | Excerpts (`*` = adverse) | Root Mechanism for Future Menu Iteration |
|---|---:|---|---|
| **Never generated (`unit_exceeds_region_budget`)** | **3** (`2` adverse) | `r02/b1`, `r02/a3*`, `r02/a4*` | **LoopUS (`r02`)**: body blocks were `284–302` tokens (below `320`), but `windows()` charges `tokens(body) + tokens(head_text)` against `REGION_TOKENS = 320`; deep breadcrumb headings pushed single atomic blocks over `320` and deferred them at Stage 1! |
| **Generated, excluded by budget (`0%` coverage)** | **1** (`1` adverse) | `r02/a1*` | **LoopUS (`r02`)**: Experiment 5 methods (`139` tok, rank #20) was generated cleanly but outranked by earlier sections before budget exhaustion. |
| **Generated as single window, partially admitted** | **4** (`1` adverse) | `r01/b1` (73%), `r01/a1*` (75%), `r04/a1` (89%), `r05/b1` (20%) | Greedy non-overlapping interval selection admitted a smaller sub-window of the same section first, blocking the complete parent window and leaving middle tables/paragraphs out of budget (e.g., `r01/a1` lost the `s`-zero table rows needed for `r01-c3`). |
| **Cross-heading split / `>320` token limit, partially admitted** | **3** (`3` adverse) | `r04/a2*` (70%), `r05/a1*` (79%), `r05/b2*` (62%) | `r04/a2` and `r05/a1` span 2 distinct heading paths (`windows()` breaks whenever `last.headings != first.headings`); `r05/b2` is `333` tokens (`> 320`). |

- **LoopUS (`r02`) conflict accounting:** LoopUS's conflict pair (`[a1, a2]` vs `[a3]`) had **0/1 admitted pairs** in both `matched` and `full` menus (`a1` budget-excluded, `a3` never generated due to header-plus-body `> 320` token deferral, `a2` admitted then lost at Stage 5). Therefore, on the primary slice, the unconditional conflict result is `0/1` and the admission-conditioned denominator is `0/0 admitted pairs`.

---

## 2. Matched-Menu Ablation Comparison (All 5 Arms × 5 Strictly Separated Slices)

All arms operated on the **exact same frozen menu** with zero menu edits and zero unseen bytes.  
Columns show `Raw / Typed` coverage (where `Typed` requires BOTH complete byte coverage AND explicit typed evidence roles — passive `"support"` blobs earn `0` on typed adverse and typed conflict recall!).

### Slice 1A — Primary DEV (`wtns005_primary_matched`, 6 families, 7/19 excerpts & 3/15 claims admitted, 0/0 conflicts admitted)

| Arm | Excerpts (Raw / Typed / 19) | Adverse (Raw / Typed / 12) | Claims (Raw / Typed / 15) | Conflict (Raw / Typed / Adm) | Span IoU | Byte Prec | Tightness | Emitted Tok | p50 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 0 / 0 / 19 | 0 / 0 / 12 | 0 / 0 / 15 | 0 / 0 / 0 (`/1`) | 0.254 | 0.369 | N/A | 5,192 | 0.23 |
| `whole_region_echo` (control) | 7 / 3 / 19 | 4 / **0** / 12 | 3 / 1 / 15 | 0 / 0 / 0 (`/1`) | 0.254 | 0.354 | 4.88 | 6,174 | 0.26 |
| `selection_plus_bundles` | 7 / 6 / 19 | 4 / **3** / 12 | 3 / **3** / 15 | 0 / 0 / 0 (`/1`) | 0.255 | 0.358 | 4.83 | 5,842 | 8.92 |
| **`obligation_ranked_k8` (FROZEN)** | **7 / 6 / 19** | **4 / 3 / 12** | **3 / 3 / 15** | 0 / 0 / 0 (`/1`) | **0.258** | **0.363** | **4.76** | **5,722** | 28.39 |
| `obligation_inventory_bundles` (`K=12`) | 7 / 6 / 19 | 4 / 3 / 12 | 3 / 3 / 15 | 0 / 0 / 0 (`/1`) | 0.246 | 0.322 | 5.80 | 7,118 | 42.24 |

### Slice 1B — Primary DEV (`wtns005_primary_full`, 6 families, 8/19 excerpts & 4/15 claims admitted, 0/0 conflicts admitted)

| Arm | Excerpts (Raw / Typed / 19) | Adverse (Raw / Typed / 12) | Claims (Raw / Typed / 15) | Conflict (Raw / Typed / Adm) | Span IoU | Byte Prec | Tightness | Emitted Tok | p50 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 0 / 0 / 19 | 0 / 0 / 12 | 0 / 0 / 15 | 0 / 0 / 0 (`/1`) | 0.239 | 0.341 | N/A | 5,549 | 0.24 |
| `whole_region_echo` (control) | 8 / 3 / 19 | 5 / **0** / 12 | 4 / 1 / 15 | 0 / 0 / 0 (`/1`) | 0.239 | 0.329 | 4.07 | 6,536 | 0.35 |
| `selection_plus_bundles` | 8 / 7 / 19 | 5 / **4** / 12 | 4 / **4** / 15 | 0 / 0 / 0 (`/1`) | 0.240 | 0.332 | 4.03 | 6,194 | 10.01 |
| **`obligation_ranked_k8` (FROZEN)** | **8 / 7 / 19** | **5 / 4 / 12** | **4 / 4 / 15** | 0 / 0 / 0 (`/1`) | **0.282** | **0.380** | **3.96** | **6,095** | 63.11 |
| `obligation_inventory_bundles` (`K=12`) | 8 / 7 / 19 | 5 / 4 / 12 | 4 / 4 / 15 | 0 / 0 / 0 (`/1`) | 0.229 | 0.284 | 5.45 | 8,461 | 65.48 |

### Slice 2 — Complementary Opened `WTNS-003` (`wtns003_full`, 5 families, 24/28 admitted, 6/7 adverse, 1/1 conflict admitted)

| Arm | Excerpts (Raw / Typed / 28) | Adverse (Raw / Typed / 7) | Conflict (Raw / Typed / Adm) | Span IoU | Byte Prec | Tightness | Emitted Tok | p50 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 7 / 6 / 28 | 1 / 0 / 7 | 0 / 0 / 1 | 0.236 | 0.291 | 11.17 | 4,890 | 0.24 |
| `whole_region_echo` (control) | 11 / 8 / 28 | 3 / 0 / 7 | 0 / 0 / 1 | 0.239 | 0.290 | 5.73 | 5,236 | 0.27 |
| `selection_plus_bundles` | 11 / 10 / 28 | 3 / 2 / 7 | 0 / 0 / 1 | 0.240 | 0.291 | 5.72 | 5,113 | 6.77 |
| **`obligation_ranked_k8` (FROZEN)** | **12 / 11 / 28** | **4 / 3 / 7** | **1 / 1 / 1** | **0.254** | **0.305** | **4.78** | **5,141** | 56.46 |
| `obligation_inventory_bundles` (`K=12`) | 14 / 13 / 28 | 4 / 3 / 7 | 1 / 1 / 1 | 0.230 | 0.263 | 5.45 | 6,624 | 56.59 |

### Slice 3 — Complementary Opened `WTNS-004` (`wtns004_full`, 4 families, 16/16 admitted, 7/7 adverse, 1/1 conflict admitted)

| Arm | Excerpts (Raw / Typed / 16) | Adverse (Raw / Typed / 7) | Conflict (Raw / Typed / Adm) | Span IoU | Byte Prec | Tightness | Emitted Tok | p50 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 12 / 7 / 16 | 5 / 0 / 7 | 1 / 0 / 1 | 0.059 | 0.061 | 16.35 | 2,336 | 0.21 |
| `whole_region_echo` (control) | 12 / 7 / 16 | 5 / 0 / 7 | 1 / 0 / 1 | 0.055 | 0.056 | 17.80 | 2,778 | 0.26 |
| `selection_plus_bundles` | 12 / 11 / 16 | 5 / 4 / 7 | 1 / 1 / 1 | 0.056 | 0.057 | 17.50 | 2,588 | 7.56 |
| **`obligation_ranked_k8` (FROZEN)** | **14 / 13 / 16** | **6 / 5 / 7** | **1 / 1 / 1** | **0.069** | **0.070** | **14.22** | **2,628** | 36.70 |
| `obligation_inventory_bundles` (`K=12`) | 14 / 13 / 16 | 6 / 5 / 7 | 1 / 1 / 1 | 0.054 | 0.054 | 18.37 | 3,649 | 41.45 |

### Slice 4 — Oracle-Menu Diagnostic (Strictly Separate; Does NOT Qualify Normal-Input Candidate)

Unlabeled reference spans of all 6 WTNS-005 families (`19/19` excerpts, `15/15` claims, `12/12` adverse, `1/1` LoopUS conflict), supplied with zero answer labels and zero role hints:

| Arm | Excerpts (Raw / Typed / 19) | Adverse (Raw / Typed / 12) | Claims (Raw / Typed / 15) | LoopUS Conflict (Raw / Typed / 1) | Span IoU | Byte Prec | Tightness | Emitted Tok |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 19 / 7 / 19 | 12 / 0 / 12 | 15 / 2 / 15 | 1 / 0 / 1 | 1.000 | 1.000 | 1.00 | 5,169 |
| `whole_region_echo` (control) | 19 / 7 / 19 | 12 / 0 / 12 | 15 / 2 / 15 | 1 / 0 / 1 | 0.964 | 0.964 | 1.04 | 5,495 |
| `selection_plus_bundles` | 19 / 14 / 19 | 12 / 7 / 12 | 15 / 10 / 15 | 1 / 0 / 1 | 0.967 | 0.969 | 1.03 | 5,379 |
| **`obligation_ranked_k8`** | **19 / 16 / 19** | **12 / 9 / 12** | **15 / 13 / 15** | **1 / 1 / 1** | **0.967** | **0.969** | **1.03** | **5,379** |
| `obligation_inventory_bundles` | 19 / 16 / 19 | 12 / 9 / 12 | 15 / 13 / 15 | 1 / 1 / 1 | 0.967 | 0.969 | 1.03 | 5,974 |

---

## 3. Independent Anonymized Blinded Semantic Review

Two independent read-only blinded reviewer agents scored anonymized opaque bundle IDs (with `blind_score_map_v01.json` sealed until commitment; `blind_review_input_v01.json` SHA-256 `a1151de1144a40fdae5b4c71391b5a085dc3964049c6539a7a6771653dc5c5c7`).

### Primary Slice (`wtns005_primary_full`, 15 gold claims, 4 admitted)

| Arm | Prop Exact | Attr Exact | Polarity Exact | Temporal Exact | Adverse Exact | Typed-Cited & All-5-Axes Exact | Polarity Regressions vs Frozen | Unsupported Interpretation Rate |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 10/15 | 0/15 | 1/15 | 8/15 | 4/8 | **0/0 (`/15`)** | 0 | 0/6 (0.0%) |
| `whole_region_echo` | 10/15 | 10/15 | 1/15 | 10/15 | 4/8 | **0/1 (`/15`)** | 0 | 0/6 (0.0%) |
| `selection_plus_bundles` | 10/15 | 10/15 | 8/15 | 10/15 | 4/8 | **2/4 (`/15`)** | 0 | 0/6 (0.0%) |
| **`obligation_ranked_k8` (FROZEN)** | **10/15** | **10/15** | **8/15** | **10/15** | **5/8** | **2/4 (`/15`)** | **0 (+7 improved)** | **0/6 (0.0%)** |
| `obligation_inventory_bundles` (`K=12`, **NOT FROZEN**) | 11/15 | 11/15 | 9/15 | 11/15 | 5/8 | 2/4 (`/15`) | 0 | **1/6 (16.7%)** — false-positive conflict synthesis on `r03` |

### Oracle Diagnostic Slice (`wtns005_oracle_diag`, 15 gold claims — diagnostic only)

| Arm | Prop Exact | Attr Exact | Polarity Exact | Temporal Exact | Adverse Exact | Typed-Cited & All-5-Axes Exact | Polarity Regressions vs Frozen | Unsupported Interpretation Rate |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `frozen_lexical` | 14/15 | 2/15 | 0/15 | 11/15 | 0/8 | **0/2 (`/15`)** | 0 | 0/6 (0.0%) |
| `whole_region_echo` | 14/15 | 14/15 | 0/15 | 14/15 | 0/8 | **0/2 (`/15`)** | 0 | 0/6 (0.0%) |
| `selection_plus_bundles` | 14/15 | 13/15 | 12/15 | 14/15 | 7/8 | **7/10 (`/15`)** | 0 | 0/6 (0.0%) |
| **`obligation_ranked_k8`** | **14/15** | **13/15** | **11/15** | **14/15** | **7/8** | **9/13 (`/15`)** | **0 (+11 improved)** | **0/6 (0.0%)** |
| `obligation_inventory_bundles` | 14/15 | 13/15 | 11/15 | 14/15 | 6/8 | 9/13 (`/15`) | 0 | 0/6 (0.0%) |

---

## 4. Mechanism Attribution & Freeze Disposition

1. **Citation representation (`frozen_lexical` → `selection_plus_bundles`)** eliminated **100% of the Stage-5 primary-slice loss** (`0/19 → 8/19` raw, `0/19 → 7/19` typed, `0/15 → 4/15` typed claims) and restored attribution (`0/15 → 10/15`) and polarity (`1/15 → 8/15`) without changing selection.
2. **Obligation-guided ranking (`selection_plus_bundles` → `obligation_ranked_k8`, same `K=8` cap)** solved the Stage-6 ranking drops across all slices: raising `WTNS-003` both-sided conflict recall from `0/1 → 1/1` (raw & typed), raising `WTNS-004` from `12/16 → 14/16` (`11 → 13` typed), raising `WTNS-005` primary precision from `0.332 → 0.380` and IoU from `0.240 → 0.282`, and **strictly beating `whole_region_echo` on precision, tightness, token cost, and typed recall across all 5 slices** while incurring **0 polarity regressions and 0/6 unsupported interpretations** in blinded review.
3. **Expanding capacity to `K=12` + synthetic conflict bundling (`obligation_inventory_bundles`)** hurt precision below `whole_region_echo` (`0.284 < 0.329`) and triggered 1/6 unsupported interpretation (false-positive conflict synthesis on `r03`) in blinded review, so `obligation_inventory_bundles` is **rejected**.
4. **Remaining semantic bottleneck (Interpretation):** On `r03` (`r03-c1`, `r03-c2`), both blinded reviewers flagged polarity mismatch where negative cutoff wording (`retract`, `no resolver`) caused lexical polarity inference to mark an affirmative cutoff rule as `unresolved`/`denied`; and `r01-c3` requires arithmetic comparison of printed table values (`0.7499 - 0.7495 = +0.0004` vs printed `-0.0004`). Both remain cleanly documented open limitations for future work.
5. **Freeze Disposition:** Freeze **`obligation_ranked_k8`** as the **WTNS-006 v01 DEVELOPMENT candidate** (`artifacts/wtns006_candidate_freeze_v01.json`, SHA-256 `e3e9a3b1053a1f42deb8369dd40455b1cbd567df6b5a769cc1705b3a0d60ec24`). Do not initiate fresh qualification or live custody integration under this instruction.
