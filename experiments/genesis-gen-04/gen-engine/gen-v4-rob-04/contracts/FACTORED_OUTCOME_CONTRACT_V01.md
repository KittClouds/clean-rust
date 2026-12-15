# Factored Outcome Contract V01 · ROB-04

Status: ratified by owner directive (Decision 2). Applies to new evaluations only. Historical labels (V01, V02 receipts) are preserved and are not reinterpreted.

## 1. Principle

ALREADY_SUFFICIENT is not an evidence status. It is a relation between an intervention and a reference arm. It is therefore not a primary outcome. The contract separates five responsibilities, each recorded in its own field.

## 2. Fields

**E · Evidence sufficiency** (from admissible evidence under the intervention arm)
SUPPORTED · PARTIAL · UNRESOLVED · UNSUPPORTED · CONTRADICTORY · INSUFFICIENT · ABSENT

**B · Baseline sufficiency** (same decision contract, reference arm only, no overlay)
SUFFICIENT · NOT_SUFFICIENT · NOT_EVALUATED

**A · Acquisition contribution relative to the reference arm**
- RECOVERED: intervention supports the need and the reference arm did not.
- LOST: reference arm supported the need and the intervention does not.
- CHANGED_WITNESS: both support, with different witness sets. Not incremental recovery by itself.
- NONE: both support with the same witness set, or both do not support.
- NOT_APPLICABLE: no reference arm was run.

**X · Execution completeness**
COMPLETE · BUDGET_EXHAUSTED · TRUNCATED (declared in the feasible view)

**G · Admissibility and governance exclusions**
A list of excluded passages, each with a reason code. Exclusions are recorded, not summarised into a headline outcome.

Costs and redundancy are recorded separately:
- cost: acquisition units spent;
- redundancy: admissible passages not needed by the witness set;
- alternative admissible bundles: count of distinct admissible witness sets that would also satisfy E (flag ALTERNATIVE_BUNDLE_PRESENT when more than one exists).

## 3. Interpretation rules (ratified)

1. An exhausted search does not establish sufficient evidence. X = BUDGET_EXHAUSTED never raises E.
2. An incomplete search does not necessarily prevent a correctly supported result. X ≠ COMPLETE with E = SUPPORTED is valid and is reported as such.
3. An inadmissible passage does not establish that the information need is false or unsupported by every other source. A governance exclusion changes E only through the remaining admissible evidence. It does not by itself produce UNSUPPORTED as a claim about the world.
4. A changed witness set does not automatically establish incremental recovery. Use CHANGED_WITNESS unless the reference arm failed to support the need (RECOVERED).
5. An alternative admissible justification may be valuable even when the reference arm already satisfies the need. Record it as ALTERNATIVE_BUNDLE_PRESENT, not as a success or a surplus condition.
6. No surplus condition is introduced for any label.

## 4. Legacy mapping (for comparability only)

| Legacy label | E | B | A | X | Note |
|---|---|---|---|---|---|
| SUPPORTED | SUPPORTED | as computed | as computed | COMPLETE | unchanged meaning |
| ALREADY_SUFFICIENT | SUPPORTED | SUFFICIENT | NONE or CHANGED_WITNESS | COMPLETE | historical; not a primary outcome |
| PARTIAL | PARTIAL | as computed | as computed | COMPLETE | unchanged |
| UNRESOLVED | UNRESOLVED | as computed | as computed | COMPLETE | unchanged |
| UNSUPPORTED | UNSUPPORTED | as computed | as computed | COMPLETE | governance-driven; see §3.3 |
| CONTRADICTORY | CONTRADICTORY | as computed | as computed | COMPLETE | unchanged |
| INSUFFICIENT | INSUFFICIENT | as computed | as computed | COMPLETE or TRUNCATED | unchanged |
| ABSENT | ABSENT | as computed | as computed | COMPLETE (declared completeness) | unchanged |
| RESOURCE_LIMITED | as underlying | as computed | as computed | BUDGET_EXHAUSTED | unchanged |

Historical mismatch counts (V02: 14 ALREADY_SUFFICIENT-related mismatches) are reported as historical and are not converted to successes under this contract.

## 5. Reporting

Every new evaluation reports E, B, A, X and G per case, and the aggregates listed in the amended B1 contract (P1, P2, P3). Legacy labels are shown only in an explicit historical column.
