# GENESIS V4-02G — Experiment proposal (V01)

**Status:** no mechanism is proposed for implementation authorization. This proposal records why, names the only work that is justified next, and specifies the conditions under which a geometry experiment would be reconsidered. Nothing here is authorized for execution.

## 1. Decision

The audit (`V4_02G_FINDINGS_V01.md`) finds no independent admission-geometry headroom above the existing arms:

- Strong-witness ceiling at K = 10 is 98; the best existing arm (V3-A continuous) captures 94. At K = 24 the ceiling is 98 and V3-AB captures 96.
- Among the candidates the eligibility gates remove (7,043 df and quality failures), 3 are strong. The floor remains the strongest discriminator (Tier-1 strong rate 18.6% against 0.29% for Tier-2 eligible).
- The one arm not previously tested (denominator-only exclusion of absent groups, H19) crosses the floor for 2 strong and about 1,100 grade-0 candidates. Its pool precision (about 0.2% strong) is far below the Tier-1 pool (18.6%). It is rejected.

Per the owner's rule, a single primary mechanism is isolated only when one coordinate dominates. No coordinate dominates here: eligibility, ordering and weighting each have small or net-zero headroom. Therefore **zero primary mechanisms are proposed**.

## 2. Work that is justified next (measurement only)

**M1. Admission-geometry telemetry (additive, read-only, isolated tree).** Closes the four BLOCKED_BY_TELEMETRY gaps that prevent the decomposition from being completed:

| Accessor | Purpose | Closes |
|---|---|---|
| Per-group winner quality and per-group weights `r_g` (visible and uniform) for each touched document | Identifies which query groups drive the visible-weight reshuffle (G-W) | §5.2 of findings |
| Frozen exact OOV group count per query (groups with no winner) and group count | Replaces the reconstructed OOV (agreement 32 of 59) with an exact count (G-D) | §5.1 |
| Positional coherence components (prox, ord, phr, seg, `f_cov`) for structurally scored candidates | Tests whether coherence separates relevant from non-relevant among the eligible inventory (G-P) | §5.4 |
| V3 structural final scores for the scored pool | Completes the competitor analysis for K_R | §5.4 |

**Acceptance checks for M1:**

1. Zero behavioural change: menus, deliveries, pool scores and group counts identical with the accessors on and off, on R23, S01 and the synthetic controls.
2. Golden parity retained (`gen-golden verify`: 7,120 digests, 0 mismatches).
3. Measured OOV agrees with the engine's ACQ counter where that counter is defined, and differences are explained by the stem, alias and morph rules.
4. No canonical modification; the instrumented tree is a copy, with a patch receipt.

**M1 does not authorize any retrieval-behaviour change, threshold, exponent, or new mechanism.**

## 3. Conditional re-test of H19 (denominator-only)

H19 is reopened only if M1 shows that the exact frozen OOV counts differ materially from the reconstruction in the direction that matters, namely that the true crossings of the floor are substantially fewer grade-0 candidates than 1,100 while the strong crossings stay at 2 or more. The re-test would then be specified as follows, and would still require separate authorization.

- **Arms (isolated, one change each):** T0 frozen; T1 denominator-only (uniform, OOV excluded from the denominator, everything else frozen); T2 a control that excludes the same rows by random draw matched on floor distance, to separate the denominator effect from the floor relaxation itself.
- **Fixed budgets:** menu 24, delivery 24 items, 32,768 bytes, 1,500 tokens, unchanged. The candidate inventory is held fixed so that any change is attributable to admission, not capacity.
- **Primary measure:** strong witnesses delivered; secondary: grade-0 items delivered per strong gained. A result is positive only if strong gain is at least 2 with grade-0 delivered not increasing by more than the delivery budget allows.
- **Negative controls:** role-swap hard negatives (Q15–Q20, grade 0), exact identifier controls (Q29 and DOC-137), synthetic decimal, partial, incompatible-release and adjacent identifiers, zero-visible queries, and the beta attachment instrument (identical records; no identity credit).
- **Diagnostic oracle:** the relevance-ordered ceiling, used only to bound headroom, never to select.

## 4. Sequencing

The owner's sequence is V4-02G, then V4-01B (attainable bounds), then V4-05 (typed residuals), then neural armor, with G0-T2 independent.

This audit supports the sequence but changes what V4-01B can expect. Headroom above the current arms is about 4 strong witnesses at K = 10 and 2 at K = 24. V4-01B should therefore be scoped to tighter bounds and competitive computation, with the expectation that it changes cost more than it changes strong-witness retention. Improved normalization alone does not establish that a document answers the question, consistent with the owner's note.

## 5. What would not be proposed

- Floor or exponent changes (H11, H12 rejected).
- Tier-2 slot-cap increases (H17 rejected: 82 to 223 non-relevant admissions per extra strong witness).
- Coverage-aware ordering keys beyond the continuous factor (none beats it at K = 10; §5.4 of findings).
- A global lexical or separator equivalence (outside this step's scope and forbidden by the identity-protection rules).
- Any threshold fitted to S01 or R23.

## 6. Files

- `V4_02G_FINDINGS_V01.md`, `V4_02G_STEP0_RECEIPT_V01.json`, and the JSON deliverables in this folder.
