# GEN-P1-DIAG-00 — Stage A findings, V02 (supersedes V01 findings for the items listed in §0)

**Status:** Stage A only, read-only. **Stage B not authorized.** No retrieval executed, no canonical source modified, original `gate4/` not opened. V01 deliverables are kept unchanged; this V02 set supersedes them where stated.

**Labels:** VERIFIED (re-derived from frozen records), CORRECTED (design or V01 claim wrong or narrower), INFERRED, UNOBSERVABLE (the record cannot contain the fact), BLOCKED_BY_TELEMETRY (the engine has the fact but does not export it).

Population: R23 unless marked S01. R23 engine analysis covers 59 answered questions and 101 strong pairs (grade ≥ 2). Q43 is refused by every engine profile; its four strong pairs are a capacity refusal, not a loss. S01 "relevant" means grade ≥ 1 (166 pairs); the strong subset is 78.

---

## 0. Changes from V01

1. **V3 boundary order (CORRECTED).** V01 checked "not in candidate pool" before "not in structural inventory". That is wrong. The V3 candidate pool is already capped by structural depth (K_R = 10 for V3-A, 24 for V3-AB and V3-ABC-RN), and the structural inventory (mean 55 candidates) is not a subset of the pool. Undelivered strong pairs are therefore re-classified as follows:
   - not in inventory → B2/B3, acquisition or eligibility (not separable);
   - in inventory but not in pool → **B4 structural-depth eviction**.
   V01 counted V3 losses as "not admitted, unseparated". V02 separates them.
2. **S01 "admitted" (CORRECTED).** The S01 `relevant_admitted` field is the candidate pool. For V3 arms that pool is depth-capped. The S01 records have no separate acquisition-admission or structural-inventory counter, so acquisition and depth **cannot be separated in S01** (UNOBSERVABLE). V01 presented the S01 admitted counts as acquisition admission; that was wrong.
3. **Addendum hash (CORRECTED; see §9).**
4. **Receipt binding (CORRECTED).** V02 receipt binds the complete deliverable set, including this findings file and the builder.

## 1. What GEN already knows

- **Per-occurrence positions are stored** in the dense index (`DensePos`: field, pos, seg). **VERIFIED in source; BLOCKED_BY_TELEMETRY for export.**
- **Per-candidate admission features** (coverage under two weightings, minimum winner df, matched groups, tier, pool key) are exported only in the G0 ledger. **VERIFIED.**

## 2. What GEN fails to exploit

- **Tier-2 slot cap is the binding Tier-2 constraint.** GEN-ACQ v02 loses 6 strong pairs to the slot cap, 2 to the df gate, 1 to the quality gate. **VERIFIED on R23.** S01 pair-level counts are UNOBSERVABLE.
- **The six cap-lost pairs are dominated, not confused.** On each, an admitted Tier-2 competitor is at least as good on all four existing features. **VERIFIED.** Zero exact collisions. **INFERRED:** the features rank the competitor first. A locality signal would have to reverse that ordering, and that is untested (n = 6).
- **Raising the cap is inefficient.** 82–223 non-relevant admissions per extra strong pair (G0 report curve). **VERIFIED in G0 report; consistent with the ledger.**

## 3. Residual ledger (R23, strong pairs, first failing boundary)

| Profile | Delivered | Undelivered: first boundary |
|---|---:|---|
| GEN | 92 of 101 | S1 coverage floor 7; S2 menu not selected 2 |
| GEN-ACQ v02 | 92 of 101 | S1d slot cap 6; S1b df gate 2; S1c quality gate 1 |
| V3-A | 94 of 101 | B2/B3 acquisition or eligibility 3 (unseparated); **B4 structural depth 4** |
| V3-AB | 95 of 101 | B2/B3 3 (unseparated); **B4 structural depth 2**; B7 payload 1 (Q44 / DOC-139) |
| V3-ABC-RN | (not in V01 ledger) | B2/B3 3; **B4 structural depth 2**; B6 adaptive selection 6 |

Per-pair identities: `GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json`. **VERIFIED.** The B4 counts are new in V02 and come from re-classification, not new retrieval.

**Q51.** G4V2-DOC-009 is delivered by GEN, lost to the slot cap in GEN-ACQ v02, and undelivered in V3-A and V3-AB. The V3-A and V3-AB losses are B2/B3 (unseparated), not B4. **VERIFIED.**

**Q43.** DOC-033 to 036 are a capacity refusal, not invisibility. **VERIFIED.**

## 4. Competition

- Competitor sets are recovered for GEN-ACQ v02 cap losses only (§2). **VERIFIED.**
- V3 arms: the tier pool is depth-capped, so pool membership is not an acquisition competition set. Acquisition competitor sets for V3 are **BLOCKED_BY_TELEMETRY** (no acquisition-admission counter).

## 5. Locality

- C1–C4 (local coverage, concentration, covering span, anchor configuration): **BLOCKED_BY_TELEMETRY.** Positions exist in the index but are not exported. Computing windows needs an additive read-only accessor, which is Stage B.
- Locality sufficiency: **not tested.**

## 6. Unobservable and blocked

| Gap | Status | Smallest additive change |
|---|---|---|
| S01 acquisition admission vs structural depth | **UNOBSERVABLE / BLOCKED** | Add separate counters: acquisition-admitted, structural-inventory, depth-pool, selected, menu, delivered, per pair. |
| S01 pair identities and eligibility outcomes | UNOBSERVABLE | Per-pair flags for the 166 grade ≥ 1 pairs. |
| V3 acquisition counter | BLOCKED_BY_TELEMETRY | Apply the G0 ledger accessor to V3 engines. |
| Positional summaries (C1–C4) | BLOCKED_BY_TELEMETRY | Read-only accessor over `DensePos`. |
| Structural scores (near-tie) | UNOBSERVABLE | Export candidate structural scores from V3-AB. |

## 7. Oracle ceilings (diagnostic only; not deployable)

From `GEN_P1_DIAG_00_V02_ORACLE_HEADROOM_V01.json`:
- **Visibility:** no strong pair is invisible on R23. **VERIFIED.**
- **Eligibility:** 8 strong pairs pass the backfill gates (6 lost to cap, 2 admitted). **VERIFIED.**
- **Fixed-cap admission:** free slots could hold all 8, adding 6, but only if selection knew relevance. **Arithmetic only.**
- **Physical delivery:** GEN-ACQ v02 loses no strong pair at menu or packing. V3-AB loses one at payload. **VERIFIED.**
- **End-to-end recovery:** **UNVERIFIED.**

## 8. Reconciliation of the design document

| Design claim | Status |
|---|---|
| S01 has 15 untouched relevant pairs | **CORRECTED (scoped):** 15 for GEN-ACQ v02 and the V3 family; GEN 8, FTS5 20, QPS 71. |
| S01 has 16 ineligible relevant pairs | **UNOBSERVABLE** |
| GEN-ACQ v02: six slot-cap, two df, one quality losses | **VERIFIED on R23**, not S01 |
| Capacity alone is inefficient | **VERIFIED** on R23 (G0 curve) |
| Rarity-first admission failed | **VERIFIED** in G0 report only |
| Q51 explicit-negative failure originates at admission | **VERIFIED**, specific to GEN-ACQ v02; GEN delivers it |
| Detailed V3-A and V3-AB admission attribution unresolved | **PARTLY RESOLVED (V02):** depth losses now separated (B4). Acquisition versus eligibility remains BLOCKED. |
| Locality is measurable with existing observations | **CORRECTED:** positions exist internally, not exported. |

## 9. Addendum hash (Gate 4 reconciliation)

- **Registered record:** `research:artifact:gate4-v02:scored-evaluation:20261130T171623Z:06`, `evidence_sha256 = 33f8247b…`. **CORRECTED.** That value is the SHA-256 of `RECONCILE_R23.py`, not of the addendum. It was entered in error.
- **Current addendum file** (`GATE4_V02_RECONCILIATION_ADDENDUM_R23.md`): SHA-256 **`6537b2d2c8579f4732b5d9c62c3bfe19b2952878f378d4bdee4ecd0e121563c1`**.
- **Which bytes were registered:** not recoverable. The addendum was last edited before the registration call, so the current file is probably the registered text, but the record cannot prove it.
- **Action:** a new record `:07` binds the current file as an authoritative version and `supersedes` `:06`. Both are explicitly identified here.

## 10. Source identity

- `direct_runtime.rs` (`51138eb2…`) and `pipeline.rs` (`0e5ffdeb…`) in `gen-engine/src` match the registered entropy flight 04 bytes, with no G0 accessor. **VERIFIED.**
- Nine `art_…` identifiers remain UNRESOLVED in this session. Sources were resolved by filename, with digests in the manifest.

## 11. Terminal disposition

- **BLOCKED_BY_TELEMETRY:** locality (C1–C4), V3 acquisition versus eligibility, S01 acquisition versus depth.
- **RESOURCE_ALLOCATION_OPPORTUNITY_IDENTIFIED (descriptive):** Tier-2 cap cost, §2.
- **Structural-depth losses now observed:** V3-A 4, V3-AB 2, V3-ABC-RN 2 (R23). These are a candidate for a separate depth investigation, not a conclusion.
- NO_INCREMENTAL_LOCALITY_SIGNAL and REPRESENTATION_LIMITATION_UNRESOLVED are not reached.

## 12. Recommended next engineering flight (drafted, not authorized)

Stage B, instrumentation-only, on S01 (78 strong pairs), with separate counters for acquisition admission, structural inventory, depth pool, selection, menu and delivery; plus the positional summary accessor with windows fixed at 64 tokens (32 and 128 predeclared). The reversal test is pre-registered as in V01 §11. **Stage B is not authorized.**
