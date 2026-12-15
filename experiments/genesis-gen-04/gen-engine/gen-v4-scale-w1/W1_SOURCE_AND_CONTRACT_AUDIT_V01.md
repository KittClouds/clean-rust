# W1 source and observation-contract audit (V01)

**Scope:** the O1 source that W1 builds on (`gen-engine-scale-o1`, accepted parent) and every public observation that reads winner state. Read-only audit performed before any W1 edit.

## 1. Where winner state lives and how it is addressed

Winner state is three per-slot arrays plus the descriptor, all indexed by `slot = doc * width + group`:

| Array | Type | Role | O1 addressing |
|---|---|---|---|
| `winners_score` | `f32` | running impact per (doc, group) | `doc * MAX_GROUPS` (32) |
| `winners_ord` | `u8` | compact ordinal, 0 = unmatched, k+1 = expansion k | `doc * MAX_GROUPS` |
| `winners_kind`, `winners_qual` | `WinnerKind`, `f32` | historical storage (fallback only) | `doc * MAX_GROUPS` |
| `desc_kind`, `desc_qual` | `[[_; 10]; 32]` | per-query descriptor, row = group | row from `slot % 32` in O1 |

Winner-state addressing sites in the O1 source: 20 sites in the scoring, eligibility, selection and accessor code read or write `doc * MAX_GROUPS` for winner state (the remaining uses of `MAX_GROUPS` are fixed-capacity arrays and allocation sizes). They cover the first-touch reset (scoring loop), the eligibility and structural evaluation (`v3_group_mask`, `ordered_frac`, entropy and coverage helpers), the menu and pack selection (`pack_cur_g`, `menu_cur_g`), group-strength extraction (`group_strengths`), and the public borrowed-score accessor.

The O1 accessors `kind_at(slot)` and `qual_at(slot)` recover the group from the slot with a remainder (`slot % MAX_GROUPS`) to find the descriptor row. This is the only place a remainder is used for group coordinates.

## 2. Public observation contracts that read winner state

| Public item | Reads | Contract in O1 | W1 handling |
|---|---|---|---|
| `DenseIndex::doc_winners_scores(scratch, internal, group_count)` | `winners_score` row of `internal` | returns `group_count.min(32)` scores of the last query | row base uses the query stride; length clamped to `min(group_count, 32, stride)` (identical for every valid call, see §4) |
| `ScoredCandidates::pool_features_into` | the above, per pool document | per pool document: external id, score, group strengths | unchanged signature; digest-tested per query |
| `ScoredCandidates::candidate_snapshot_into`, `select_menu`, `pack` | candidate tuples, menu scratch | unchanged | digest-tested per query |
| `v3_inventory_into`, `v3_selected_into` | eligible tuples, selection | unchanged | inventory digest per query |
| `v3_group_mask`, `v3_score_hat` | group masks, winner kinds and quality | internal | parity by digest (score and mask feed the pool) |

No public signature changes in W1. The only semantic clarification is the stride clamp in `doc_winners_scores`, which can only differ from O1 for a caller that passes a width larger than the query's own, a case the pipeline never produces (`self.group_count`).

## 3. Historical and compact paths

- Compact queries (no additive groups) use compact ordinal storage. Under W1 the compact stride is the prepared group count `gc`.
- Fallback queries (any additive group) keep the historical arrays and full width (stride 32). The owner's requirement that historical additive fallback remains full-width is met by construction: `w1_begin` selects stride 32 for every non-compact query.
- Shadow hooks (`shadow_visit`, `shadow_group_check`) are compiled out of W1 authoritative builds (`w1_active` forbids `o1_shadow`).

## 4. Digest coverage of observations

Per-query digests in the parity harness (`w1_schedule`) cover: candidate count, candidate snapshot (id and score bits), packed identities, menu length, the public borrowed group strengths for every pool document (`pool_features`), and the eligible inventory. They do not cover `v3_score_hat` or `v3_selected_into` directly; those read the same winner state and the same masks, and are not separately digested in this flight.

## 5. Lock status

The W1 execution lock (`W1_EXECUTION_LOCK_V01_1.md`) named in the directive is not present on disk. This flight follows the directive text (objective, arms, investigations, implementation requirements, execution sequence and boundaries). Decision thresholds reuse the O1 and DFG rules; each is stated where used.
