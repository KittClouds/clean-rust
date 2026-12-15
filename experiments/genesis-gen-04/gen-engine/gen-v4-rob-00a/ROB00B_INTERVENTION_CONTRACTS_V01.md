# ROB-00B · Oracle intervention contracts (V01)

Scope: S01 (40 queries, 150 passages, 6,000 pairs; 166 relevant = 78 strong [grades 2–3] + 88 contextual [grade 1]).
Native identity: W1-H V3-AB (continuous admission γ = 0.25, K_A = ExactLimit 150, K_R = 24, Original delivery) on the
`FrozenProfile::Gen` base (menu λ = 0.25, pack α = 0.10, β = 0.25, compound/alias quality 0.85, passive window 6).
Budgets: 24 items, 32,768 bytes, 1,500 tokens.

Status legend: **feasible** (uses no gold), **oracle** (uses evaluator-only gold; a ceiling, not a method),
**control** (must not help; a failure here indicts the harness), **null** (no headroom by construction on S01).

## 0. Common rules (all arms)

1. Gold grades are read only by the flight harness (`rob00b_flight.rs`) to build overlays. The native path never reads
   them: a run with no overlay, or an empty overlay (`N`, `N_EMPTY`), is bit-identical to ROB-00A (0 / 6,000 mismatches
   for menu, delivered, scored and inventory; `raw/rob00b/arm_results.json`).
2. Overlays are installed per query with `QueryWorkspace::set_diag_overlay` and cleared afterwards.
3. Every arm keeps the native scoring function, the native admission score, K_R = 24, the menu, and the native packer.
   An arm changes only the named boundary. Nothing else is tuned.
4. Identity credit: no arm credits a candidate that the native pipeline does not score and deliver. Delivery is
   the only success criterion. Relevance is counted by grade (strong ≥ 2, contextual = 1).
5. Reporting: relevant delivered (strong / contextual), recovered and lost pairs, native scored pairs displaced,
   structural evaluations, items / bytes / tokens. Descriptive only; no threshold is applied.

## 1. Arm A · accessibility (touch)

| Item | Contract |
|---|---|
| Boundary | Lexical touch: a pair is reachable only if some query group matches a posting of the passage. |
| Population | 15 untouched relevant pairs (3 strong, 12 contextual). |
| Split | (i) candidate discovery (text only), (ii) native scoring replay, (iii) evaluator-only membership ceiling. |
| (i) Discovery | Text-only descriptors: shared content tokens, compact query-span match, partial span match (`raw/rob00b/a_boundary_discovery.json`). Relevance joined for reporting only. |
| (ii) Native replay | **Not executed.** The scoring path visits touched documents only (`pool_cands` is built from `scratch.touched`). An untouched document has no winner groups, coverage or score. Replay would need new winner state, which is a new operator and out of ROB-00B scope. |
| (iii) Ceiling | 15 pairs (3 strong, 12 contextual) would be the upper bound if every untouched pair could enter scoring. This is arithmetic, not a measured arm. |
| Status | Discovery: descriptive. Replay: infeasible in scope. Ceiling: arithmetic only. |

## 2. Arm E · eligibility (tier gates)

Native tier rule (`v3_build_pool`): tier 0 if coverage ≥ floor (0.2); otherwise tier 1 requires coverage > 0, min-df ratio ≤ θ_df,
and visible coverage ≥ the tier-2 minimum. Touched documents failing these gates are not in the eligible inventory.

| Arm | Overlay | Gold | Purpose |
|---|---|---|---|
| `EO_OPEN` | admit all touched, tier-ineligible documents with coverage > 0 (native admission score) | none | Feasible relaxation. |
| `EO_ORACLE` | admit touched, ineligible documents with grade ≥ 1 | oracle | Ceiling for E. |
| `EO_ORACLE_STRONG` | admit touched, ineligible documents with grade ≥ 2 | oracle | Sensitivity. |
| `EO_ANTI` | admit touched, ineligible documents with grade 0 | oracle | Control: must not recover relevant pairs. |

Admission uses the native score `lex × (γ + (1−γ)·cov²)`. The structural and menu path is unchanged, so admitted
documents still compete for the 24 structural slots (K_R). The E ceiling is therefore capped by K_R.

## 3. Arm C · acquisition capacity (K_A)

| Item | Contract |
|---|---|
| Boundary | Exact acquisition prefix of size K_A = 150. |
| Finding | Maximum eligible inventory on S01 is 61 (mean 29.0). K_A never binds (0 queries). |
| Status | **Null.** An oracle selection within K_A would have nothing to displace. Not run. |

## 4. Arm D · structural depth (K_R)

Native rule: the admitted prefix is truncated to K_R = 24 before structural scoring. Eligible documents at rank ≥ 24
are never scored.

| Arm | Overlay | Gold | Purpose |
|---|---|---|---|
| `DO` | priority class 0 for grade ≥ 2, class 1 for grade 1, class 3 otherwise; stable within class | oracle | Ceiling for D (scoring). |
| `DO_STRONG` | class 0 for grade ≥ 2 only | oracle | Sensitivity. |
| `DO_ANTI` | class 0 for eligible grade-0 documents | oracle | Control: must lose relevant pairs. |

Priority reorders the admitted prefix before truncation. Admission scores and the scoring function are unchanged.
Structural evaluations never exceed K_R; the arm adds no evaluations beyond the native cap (the scored set is
min(eligible, 24), mean 22.0 on S01).

## 5. Arm P · menu and packing

Native packer: the M01 cost-normalised density greedy (`pack_direct_into`, α = 0.10, β = 0.25). It scores each fitting
candidate by marginal coverage, relevance and cost, and skips candidates that exceed the byte or token budget.

| Arm | Overlay | Gold | Purpose |
|---|---|---|---|
| `P_ORACLE` | class as primary key of the density packer (class ascending, then native objective) | oracle | Headroom probe on the native selected set. |

Native relevant loss at packing is zero (no relevant pair is scored and then not delivered in the native arm), so
`P_ORACLE` alone has no headroom. Packing headroom appears only after depth is opened (`DO` → `DO_P`).

## 6. Joint arms

| Arm | Components |
|---|---|
| `EO_ORACLE_DO` | E oracle + D oracle |
| `EO_OPEN_DO` | E open + D oracle |
| `DO_P` | D oracle + P oracle |
| `EO_ORACLE_DO_P` | E oracle + D oracle + P oracle |
| `EO_OPEN_DO_P` | E open + D oracle + P oracle |

Interaction term: I(i, j) = V(i, j) − V(i) − V(j) + V(native), with V = relevant pairs delivered.

## 7. Controls and integrity checks

| Check | Result |
|---|---|
| Plumbing: `N_EMPTY` (empty overlay installed) vs `N` | 0 mismatches |
| Native parity vs ROB-00A census rows (menu, delivered, scored, inventory), 6,000 pairs | 0 mismatches |
| Historical golden digests on the isolated ROB-00B build (`gen-golden verify`) | 7,120 checked, 0 mismatches |
| Budget assertions over all arms and queries | max items 24, max bytes 11,588 (of 32,768), max tokens 1,499 (of 1,500); no violation |
| Wrong-direction depth control (`DO_ANTI`) | −93 relevant (43 strong, 50 contextual). The metric responds to ordering. |
| Wrong-direction eligibility control (`EO_ANTI`) | 0 recovered, 0 lost, 33 native pairs displaced |
| Label non-contamination | Gold read only by the harness into overlays; no native arm reads it. The engine change is inert with no overlay (see the patch). |

## 8. Files

- Patch against the W1 source: `ROB00B_ENGINE_PATCH_V01.diff` (336 added lines, 2 replaced; `direct_runtime.rs`, `pipeline.rs`, `Cargo.toml`, new bin).
- Isolated tree: `gen-engine-rob-00b/` (copy of `gen-engine-scale-w1` with the overlay). The canonical W1 source is unchanged.
- Harness: `gen-engine-rob-00b/src/bin/rob00b_flight.rs`.
- Evaluator-only gold map: `raw/rob00b/oracle_gold_EVALUATOR_ONLY.json`. It is an overlay input, not a census input, and is not registered.
