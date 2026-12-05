# IG-01 Equivalence Contract V01

The levels below are separate obligations. A higher-level pass does not imply every lower-level property unless that property is explicitly checked.

| Level | Required equality | IG-01 evidence and limit |
|---|---|---|
| E0 | Exact logical records: identities, values, ordering, multiplicity, positional field/segment/position | Existing `pos_store::round_trip` compares ordered spans and occurrences on its declared population. The bounded synthetic clean case passed; seven injected layout defects triggered. No full workload record was persisted. |
| E1 | Exact numerical representation and arithmetic, including impact `f32` bits and downstream score bits | Source stores `DensePosting { doc: u32, impact: f32 }`. The observation harness intended to snapshot candidate score `f64::to_bits`; its result artifact was not emitted. No new E1 runtime parity claim. |
| E2 | Exact acquisition and eligibility observations | Requires matching query/config, dictionaries, postings, df/statistics and channel semantics. Not dynamically compared because the R0 result file failed and protocol forbids reruns. |
| E3 | Exact structural selection, tie handling, ordering and menu | Requires E1/E2 plus structural positional evidence and comparator/tie rules. Not dynamically compared in this attempt. |
| E4 | Exact menu, delivered IDs, refusal and completion behavior | Requires the same candidate/menu results and same budget/packing semantics. Not dynamically compared in this attempt. |
| E5 | Exact applicable source correspondence | Requires document IDs, external IDs, text/source binding and offset/segment mappings. Not revalidated end-to-end by this harness. |

## Fixed geometry versus geometry changes

R0/P0/P1/P2 are physical positional-layout alternatives under a fixed declared computational profile. For any future replacement within that geometry, preserve all declared operations through E0–E5 as applicable. Equal final top-k output alone is insufficient evidence of intermediate parity.

Changing region geometry is a separate treatment. It may legitimately change term/document statistics, local normalization, boundaries, eligibility, candidate competition, and source mapping. Geometry comparisons must name their estimand and separately verify each new view; do not call geometry-induced behavior an exact encoding equivalence.

## Numerical and failure contract

Preserve exact floating-point bit patterns; no quantization or score alteration. Preserve ordering and deterministic tie behavior. Unsupported configurations must retain typed refusal; do not coerce an unsupported compressed/entropy combination into a different supported mode. Error handling must not turn corrupt/missing information into a plausible empty result.

## Proof status

The synthetic fixture verifies detection for selected corruption classes, not universal soundness. Source inspection establishes dependencies, not minimum information. No deletion/reconstruction transformation has been demonstrated as sufficient in this flight. Therefore all proposed reconstruction opportunities remain hypothetical unless explicitly marked otherwise in the opportunity ledger.
