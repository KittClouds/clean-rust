# GEN-P1-DIAG-00 — Stage A findings (V01)

**Authority:** Stage A only, read-only, under the owner's Stage A directive. **Stage B is not authorized and was not drafted for execution.** No retrieval was executed, no canonical source was modified, and the original `gate4/` material was not opened.

**Labels.** VERIFIED = re-derived here from frozen records. CORRECTED = the design claim is wrong or narrower than stated. INFERRED = a conclusion from verified facts, not directly measured. UNOBSERVABLE = the record cannot contain the fact. BLOCKED_BY_TELEMETRY = the fact exists in the engine but is not exported.

Population throughout: **R23 unless marked S01.** The R23 engine analysis covers 59 answered questions and 101 strong pairs (grade ≥ 2). Q43 is refused by every engine profile, so its 4 strong pairs are a capacity refusal, not a retrieval loss. The relevance definition in S01 records is grade ≥ 1 (166 pairs); the strong subset (grade ≥ 2) is 78 pairs.

---

## 1. What GEN already knows

- **Per-occurrence positions are stored.** The dense index keeps `(field, pos, seg)` for every literal occurrence (`DensePos`, `src/direct_runtime.rs`). The positional data for the locality features exists inside the engine. **VERIFIED (source), BLOCKED_BY_TELEMETRY (export).**
- **Per-candidate admission features.** Each touched document has coverage under the admission weighting, uniform coverage, visible-IDF coverage, minimum winner df, matched group count, tier and pool key (`TouchedLedgerRow`, added by G0 as an additive accessor). **VERIFIED** against the frozen ledger.
- **Strong-pair ordering in R23.** Every strong pair has a single first loss boundary, or is delivered. **VERIFIED** (§3).

## 2. What GEN fails to exploit, and what the existing features show

- **Admission cap is the binding Tier-2 constraint.** GEN-ACQ v02 loses 6 strong pairs to the slot cap, 2 to the df gate and 1 to the quality gate. **VERIFIED.** The design's count (6/2/1) matches the R23 population, not S01. S01 pair-level counts are UNOBSERVABLE (§6).
- **The lost pairs are dominated by existing features, not confused with them.** For each of the 6 cap-lost pairs, some admitted Tier-2 competitor is at least as good on all four existing features (visible coverage, uniform coverage, matched groups, minimum df). **VERIFIED.** There are no exact feature collisions (0 of 6). **INFERRED:** the current features do not hide the relevant pairs; they rank the competitor first. A locality signal would have to reverse that ordering, and nothing here tests that.
- **Frequency-first admission failed.** The G0 post-hoc negative check was reproduced in the G0 report, not re-derived here. Treat as **VERIFIED only in the G0 report.**
- **Raising the cap is inefficient.** The cap curve on the R23 Tier-2 population costs 82–223 non-relevant admissions per extra strong pair. **VERIFIED in the G0 report; the table and the 6/2/1 counts agree with the ledger.**

## 3. Residual ledger (R23, strong pairs, first failing boundary)

| Profile | Delivered | Undelivered and first boundary |
|---|---:|---|
| GEN | 92 of 101 | S1 coverage floor 7; S2 menu not selected 2 |
| GEN-ACQ v02 | 92 of 101 | S1d slot cap 6; S1b df gate 2; S1c quality gate 1 |
| V3-A | 94 of 101 | Not admitted (eligibility or capacity, not separable) 7 |
| V3-AB | 95 of 101 | Not admitted (eligibility or capacity, not separable) 5; payload failure 1 (Q44 / DOC-139) |

Per-pair identities are in `GEN_P1_DIAG_00_RESIDUAL_LEDGER_V01.json`. **VERIFIED.**

**Q51 (the explicit-negative question).** G4V2-DOC-009 is delivered by GEN and lost to the slot cap in GEN-ACQ v02. Not admitted in V3-A or V3-AB. **VERIFIED.** So its loss is specific to the Tier-2 cap in v02, not a universal admission failure.

**Q43.** The four strong pairs (DOC-033 to 036) are a native query-capacity refusal, not posting invisibility. **VERIFIED.**

## 4. Candidate competition

- The six cap-lost pairs (GEN-ACQ v02, R23) each have admitted Tier-2 competitors in the same query. **VERIFIED.** The dominance pattern in §2 is the complete competition summary available. Contextual candidates and non-relevant competitors are counted in the G0 report, not re-derived here.
- **V3 arms:** no per-candidate tier ledger exists, so the competitor sets for V3-A and V3-AB cannot be recovered. **BLOCKED_BY_TELEMETRY** (see §6).

## 5. Locality

- **C1–C4 (maximum local coverage, concentration, minimum covering span, anchor configuration):** **BLOCKED_BY_TELEMETRY.** The positions exist in the index but are not exported. Computing windows needs an additive read-only accessor, which is Stage B.
- **Sufficiency test:** not performed. The only available evidence is §2, which is consistent with locality being useful and equally consistent with it being redundant.
- **Null hypothesis:** not tested.

## 6. What cannot be observed, and the smallest instrumentation

| Gap | Status | Smallest additive change |
|---|---|---|
| S01 pair identities and eligibility outcomes | UNOBSERVABLE | Export per-pair touched, admitted, eligible and delivered flags for the 166 grade ≥ 1 pairs. |
| V3-A and V3-AB tier ledger | BLOCKED_BY_TELEMETRY | Apply the G0 ledger accessor to the V3 engines. |
| Positional summaries (C1–C4) | BLOCKED_BY_TELEMETRY | Read-only accessor over `DensePos` for the candidates in each cap-lost pair and its admitted competitors. |
| Structural scores (near-tie, R2.1 §4.1) | UNOBSERVABLE | Export candidate structural scores from the V3-AB run. |

## 7. Oracle ceilings (diagnostic only; not deployable)

From `GEN_P1_DIAG_00_ORACLE_HEADROOM_V01.json`:

- **Visibility:** no strong pair is invisible on R23. **VERIFIED.**
- **Eligibility:** 8 strong pairs pass the backfill gates (6 lost to cap, 2 admitted). **VERIFIED.**
- **Fixed-cap admission:** the free slots could hold all 8, which would add 6 strong pairs, but only if selection knew relevance. **VERIFIED as arithmetic; not a policy.**
- **Physical delivery:** GEN-ACQ v02 loses no strong pair at menu or packing. V3-AB loses one at payload (Q44 / DOC-139). **VERIFIED.**
- **End-to-end recovery:** **UNVERIFIED.** Oracle admission is not delivery.

## 8. Reconciliation of the design document

| Claim in GEN-P1-DIAG-00 §2 | Status | Basis |
|---|---|---|
| S01 contains 15 untouched relevant pairs | **CORRECTED (scoped).** 15 holds for GEN-ACQ v02 and the V3 family only. Untouched counts differ by profile: GEN 8, FTS5 20, QPS 71. | S01 aggregate, 166 grade ≥ 1 pairs |
| S01 contains 16 ineligible relevant pairs | **UNOBSERVABLE.** No pair-level eligibility output exists. | S01 aggregates only |
| GEN-ACQ v02 loses six strong pairs to Tier-2 slot competition, two to the df gate, one to the quality gate | **VERIFIED on R23** (not S01) | R23 ledger |
| Increasing admission capacity alone is inefficient | **VERIFIED** on R23 (G0 report curve) | G0 report §5 |
| Rarity-first admission failed at the tested capacity | **VERIFIED** in G0 report only | not re-derived |
| Q51's explicit-negative failure originates at admission | **VERIFIED**, but specific to GEN-ACQ v02 (the cap). GEN delivers it. | R23 ledger |
| S01 has 15 untouched and 16 ineligible pairs (also listed under V3-A/V3-AB) | Untouched **VERIFIED** for the V3 family. Ineligible **UNOBSERVABLE**. | §5 above |
| Detailed V3-A and V3-AB admission attribution remains unresolved | **PARTLY RESOLVED.** Boundary classes on R23 are now given (7 and 5 not admitted; 1 payload). The eligibility-versus-capacity split remains BLOCKED_BY_TELEMETRY. | R23 raw run |
| Q43 is a deterministic capacity refusal | **VERIFIED** | `QueryTooLarge`, 33 tokens vs `MAX_QUERY_GROUPS = 32` |
| The mechanism for locality is measurable with existing observations | **CORRECTED.** The positions exist internally but are not exported. | §1, §5 |

## 9. Source identity

- The canonical `direct_runtime.rs` (`51138eb2…`) and `pipeline.rs` (`0e5ffdeb…`) in `gen-engine/src` match the registered entropy flight 04 bytes, with no G0 accessor. **VERIFIED by hash**, consistent with `G0_SOURCE_IDENTITY_FINDINGS_V01.md`. The G0 accessor exists only in the instrumented tree. Stage A changed nothing.
- Library artifacts: the two Gate 4 keys resolve through `graph_get_node`. The nine `art_…` identifiers do **not** resolve in this session (no `library_read_artifact`), so they are UNRESOLVED. Sources were resolved by filename, with SHA-256 digests recorded in the manifest.

## 10. Terminal disposition

- **BLOCKED_BY_TELEMETRY:** locality (C1–C4), the V3 eligibility-versus-capacity split, and the S01 pair-level ledger.
- **RESOURCE_ALLOCATION_OPPORTUNITY_IDENTIFIED (descriptive):** the Tier-2 cap trades about 82–223 non-relevant admissions per strong pair. This is an allocation question, not a locality one.
- **NO_INCREMENTAL_LOCALITY_SIGNAL:** not reached. Locality was not tested.
- **REPRESENTATION_LIMITATION_UNRESOLVED:** not reached, for the same reason.

## 11. Recommended next engineering flight

**Stage B, instrumentation-only, on the S01 exposed DEV population, not R23 alone.**

1. Add one read-only accessor that exports, per candidate: touched, admitted, tier, the four existing features, and a positional summary (C1–C4, windows fixed at 64 tokens in one field) taken from `DensePos`. Leave admission, ranking and delivery untouched.
2. Replay S01 only. R23 has just 6 cap-lost pairs, too few to test a locality ordering.
3. Pre-register the reversal test: within each query, does a witness with a higher local-coverage score than its admitted competitors fall on the other side of the existing ordering? Report the 32, 64 and 128 windows as predeclared sensitivity, not as a choice.

This is the smallest step that can give a positive or negative answer on locality. No new operator, no cap change and no parameter tuning is involved.

**Stage B is not authorized.** This proposal is drafted only; it requires separate review and approval.
