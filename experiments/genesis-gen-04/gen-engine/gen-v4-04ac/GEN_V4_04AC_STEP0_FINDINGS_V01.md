# GEN-V4-04A/C — Step 0 findings (V01)

**Scope:** Step 0 audits only, on exposed artifacts. No retrieval executed, no operator implemented, no canonical source modified, G0-T2 and the original Gate 4 population not touched.

## 0. Terminal dispositions

- **OBLIGATION_SIGNAL_IDENTIFIED (foil level).** Directed query-group adjacency across the two query halves is present in every designed foil (9 or 15 cross-half directed edges per foil, 144 of 144) and absent from both witnesses. It is runtime-observable from passage tokens and query order.
- **OBLIGATION_REPRESENTATION_INSUFFICIENT (witness necessity).** The second witness adds 3 new query groups over the first in 144 of 144 queries, so witness-level coverage does not saturate. But the designed foil contains every query group and every within-half directed edge of both witnesses (144 of 144). No containment-based signature separates the second witness from the competitor, so none exposes that the second witness is necessary.
- **ATOMIC_CLOSURE_OPPORTUNITY_IDENTIFIED (conditional, untested).** All historical packing paths reserve no attachment capacity before text admission. Stranding is structurally possible. Whether it occurred on the eight historical failures cannot be checked (§4).
- **EXISTING_CLOSURE_CAPABILITY_IDENTIFIED.** The completion check (`finalize_pack`, `v3 deliver`) already requires required attachments for completeness, and `minimum_feasible_alt` already computes joint text and attachment feasibility with shared passages counted once. Neither reserves capacity during packing.
- **BLOCKED_BY_TELEMETRY.** The eight historical attachment-starvation failures (artifact `art_debcbd9035c2f550`) cannot be read here. Their attribution is unresolved.
- **PACKING_FEASIBILITY_LIMIT:** not identified. All 24 attachment-requiring alternatives in the exposed GEN-00 packet are exactly feasible within 24 items and 32,768 bytes.

## 1. Track A: obligation signature audit (144 multi-witness queries, 72 families)

Population: the V02 developmental bundle's 144 multi-witness queries (72 families × 2 queries). Each query has one alternative with two spans (W1, W2) and one designed foil passage. The gold partition (which span covers which query half) defines the audit reference. Runtime signatures do not use it.

| Question (per query) | Result | Reading |
|---|---:|---|
| W2 adds query groups not in W1 | 144 / 144 | No witness-level saturation |
| W2 groups already covered by W1 | 0 / 144 | — |
| Foil contains all W2 query groups | 144 / 144 | Competitor dominates on membership |
| W2 directed edges all present in foil | 144 / 144 | Competitor dominates on directed edges |
| Foil has cross-half directed edges absent from both witnesses | 144 / 144 (9 or 15 each) | Foil-only signal |
| Full query phrase contiguous in the foil | 72 / 144 | Ordered phrase is a partial foil marker |
| Full query phrase contiguous in a witness passage | 0 / 144 | — |
| Revision or stale metadata present | 0 / 144 | Contradiction and revision suppression not testable in this population |

**Representations.**
1. Query-group membership: witness-level contribution is complete, but the foil dominates.
2. Unordered query-group edges: witnesses add edges, but the foil contains them.
3. Directed edges: the foil-only cross-half edges separate the foil from both witnesses. They do not separate the second witness from the first.
4. Attributed relationships: the bundle has no typed relations. The only attribute available is the segment, which carries no independent signal here. **Not measurable as specified.**
5. Provenance: passage identity only. No independent provenance exists in the bundle. **Not measurable as specified.**
6. Sub-obligation correspondence: gold-only (which span covers which half). **Excluded from runtime signatures by construction.**

**Answers to the four measurements.**
1. The second witness contributes new information (new groups and new directed edges) in every query.
2. That information does not distinguish it from the competitor on membership or unordered edges. Directed cross-half edges distinguish the foil, not the witness.
3. Contradiction and revision suppression: the population has no stale or revision metadata (0 of 144), so this is not testable here. **Not measured.**
4. Availability: group membership, positions and directed edges derive from existing deterministic observations (DensePos positions, winner groups). Attributes and provenance do not exist in the observations.

**Answer to the primary question.** Coverage saturation does not persist at witness level. At higher representational order the second witness's necessity is still not exposed: the competitor contains everything the witnesses contain. The one new separating signal is foil detection, and it does not identify the required witness. This is a bundle property, not a general claim about GEN.

## 2. Track C: closure audit

**Which paths reserve attachment capacity?** None. All of the following admit text first, then attach if bytes remain:
- `pack_greedy` (historical two-stage): text admitted by order against item, byte and token budgets; attachments added after text for packed passages only.
- `pack_cost_normalized_density` (M01.2): text cost only in the selection objective; attachments after text.
- `pack_direct` and V3 Original delivery: text bytes and tokens in selection; `doc_att_bytes` used only in the attachment pass.

**Which permit text delivery without required attachments?** All of the above. Completeness is checked afterwards (`finalize_pack`, the direct-path `complete` check), so text-only delivery is reported as incomplete, not as complete. That is correct, but it is post hoc.

**Is mandatory dependency metadata available before selection?** Yes. `attachment_bytes` and `requires_attachment` are known before packing, and `doc_att_bytes` is in the index.

**Can shared dependencies be identified without ambiguity?** Yes, by passage identity. `minimum_feasible_alt` counts shared passages once.

**Were the eight historical failures recoverable under their original budgets?** Unresolved. The artifact cannot be read here, and no local record of eight such failures was found. The exposed GEN-00 packet has 24 attachment-requiring alternatives, all exactly feasible under 24 items and 32,768 bytes (2,048 attachment bytes each). So in that packet, any failure is an allocation or ordering decision, not infeasibility. The GEN-00 calibration reports 6 of 6 P5 sentinel cases passing their expected status; that is reported, not re-run.

**Ninth failure.** Preserved as a menu-selection failure. No menu-level evidence was available to re-check it.

## 3. Budget decoupling seam

The controls are already independent in source:
- Structural depth K_R: `V3Config.structural_depth`, applied once at `truncate(structural_depth)` in direct_runtime.
- Delivery item cap: `QueryPlan.budget.items`, enforced in the pack loops.
- Menu depth: `QueryPlan.menu_depth`.

**Coupling.** `menu_depth` also sets the Tier-2 target (`k_target = min(limit, max(menu_depth, k_target_min))`). So a depth-24 examination arm with a 10-item delivery cap also changes admission, not only examination. Holding `menu_depth` fixed separately would decouple it. This is the only seam needed, and it is a configuration change, not new machinery.

## 4. Limits

1. The eight historical failures and the artifact `art_debcbd9035c2f550` are unresolved (§2).
2. The obligation audit uses one bundle (144 queries, 72 families, one foil each). Contradiction, revision and provenance representations are not testable there.
3. Tokenisation uses the canonical `tokenize_qps_exact` for offline analysis only. No retrieval was run.
4. Edge window = 8 canonical token positions, declared before measurement.
5. Attributes and provenance are reported as not measurable, not as absent.

## 5. Gold versus runtime

The gold partition (which span covers which half) was used only to define the reference. Every runtime signature in §1 was computed without it. No rule in this audit depends on a required-witness label.
