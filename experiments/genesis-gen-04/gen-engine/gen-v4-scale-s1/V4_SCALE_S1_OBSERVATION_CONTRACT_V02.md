# GEN-V4-SCALE-S1: observation contract v02 (reader ledger correction)

**Status:** proposed contract revision. It corrects the S0 ledger and records what is verified. No runtime contract is changed.

## 1. Correction to the S0 ledger

S0 described structural scoring as a score-only consumer of winner state. That is wrong. Structural scoring and eligibility read winner **identity** (kind and payload), which determines positional correspondence, and they read document frequency through the kind. The verified reader ledger is:

| Reader (function) | Stage | Winner fields read | Notes |
|---|---|---|---|
| `structural_score_one` / structural loop | structural scoring | kind (positional lookup by kind payload), matched count | identity, not score only |
| `competitive_scan` (V4-01B) | competitive scoring | kind via `structural_score_one` | scores not read directly |
| `min_df_ratio` (inside `v3_build_pool`) | eligibility and candidate construction | kind (document frequency through kind) | acquisition-stage reader |
| `entropy_pci_coverage`, `entropy_pci_lexical` (where entropy arm is active) | eligibility and candidate construction | kind, qual, score | diagnostic-capable but on the retrieval path when entropy is enabled |
| `tier2_backfill` | tier-2 backfill (non-V3 path) | kind | not on the V3 path measured here |
| `v3_group_mask`, `v3_set_coverage` | menu selection and V3 delivery | kind, qual | utility and coverage |
| `v3_deliver_into` | packing and V3 delivery | kind, qual | delivery decisions |
| `select_menu_from_scored` | menu selection | score | ordering evidence |
| `pack_direct_into` | packing (non-V3 path) | score | evidence |
| `extract_pool_evidence`, `extract_menu_evidence`, `doc_winners_scores` | diagnostic extraction | score | diagnostic rows |
| `entropy_diagnostics`, `entropy_group_rows` | diagnostic | kind, qual, score | diagnostic only |

S1a verified the shadow decode of score, quality, kind and document frequency at the structural, acquisition, menu, pack and diagnostic checkpoints (all exercised), so the identity readers listed above have been covered by the decode equivalence on the declared populations.

## 2. Requirements (unchanged in substance, restated against the corrected ledger)

**Normal retrieval.** Exact inventory, structural decisions, menu and delivery outputs, and refusals. Winner kind and quality are required by structural scoring, eligibility and V3 delivery, so any compact representation must decode them exactly for every reader above. The S1a result covers this for non-additive groups; additive groups fail closed.

**Certified scalar search.** Exact ranking within the declared inventory scope, with the bound and tie rule (score descending by `total_cmp`, then document index ascending). Its structural path reads kind, not only score.

**Comprehensive observation.** Full touched and eligible inventory, requested winner rows (kind, quality, score, document frequency), and stage attribution. Diagnostic rows must remain available as historically defined. The historical `v3_inventory` is not redefined as a bounded prefix.

## 3. Verified by S1

- Decode equivalence of all four fields at seven checkpoint stages on the declared populations: 696,761,811 slot comparisons, zero mismatches (S1a).
- Output identity with the shadow enabled and disabled, and across the timing builds C0, C1 and C2 on every population: zero mismatched rows of 5,580 (S1b parity).
- Fail-closed behaviour under additive and mixed groups, exercised by genuine additive configurations (S1a engine-level control).

## 4. Open constraints (carried forward)

1. Additive and mixed groups do not occur in any historical population. Their fallback is verified only on synthetic and control configurations.
2. Exceptional values (NaN, infinite, subnormal) are verified at rule level only.
3. Requested winner rows after the query group table is released are not addressed. A compact representation must either retain the table for the diagnostic lifetime or reconstruct without it.
4. The full-inventory requirement for `v3_inventory` and pre-cap candidates remains a constraint on any bounded selector (Q1/Q2) and on windowed execution.
5. Extraction accessors were checked through the diagnostic checkpoint, not by separate instrumentation of their outputs.
