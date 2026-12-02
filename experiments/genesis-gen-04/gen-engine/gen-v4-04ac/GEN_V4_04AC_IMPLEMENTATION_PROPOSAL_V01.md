# GEN-V4-04A/C — implementation proposal (V01, for separate authorization)

**Status:** proposal only. Nothing here is authorized for implementation or execution. Each part needs its own OWNER:GO.

## Part C — atomic closure packing (smallest supported step)

**Evidence it addresses.** All historical packers admit text before attachments and reserve no attachment capacity (Step 0, closure audit). Completion is checked only afterwards. Feasibility is already computable (`minimum_feasible_alt`), so the missing capability is reservation, not feasibility.

**Smallest change.**
1. Build closure units: each alternative whose required spans carry attachments becomes one unit (text plus required attachments, shared passages counted once by `passage_id`).
2. Admit units whole, in the frozen menu order, when the unit's full text and attachment bytes and tokens fit the remaining budget. Units that do not fit are skipped, not partially packed.
3. Reuse the existing `finalize_pack` completion check and `minimum_feasible_alt` for the feasibility test. No new scoring. The historical packers are left unchanged and selected by a flag.

**Arms for the measurement.** Frozen historical packer; atomic closure packer with identical candidate inventory and menu order; diagnostic exact-feasibility oracle (bounded search over alternatives within the same menu).

**Required measurements.** Complete-evidence delivery; stranded text (text delivered without mandatory attachments, under historical packing); items, bytes and tokens; warm allocation and latency; regressions against historical completions.

**Gate before any run.** The eight historical failures must be attributed first. Without that attribution there is no baseline to show recovery, and the proposal should not proceed past measurement design.

## Part A — obligation operator

**Not proposed.** The Step 0 audit did not show a witness-necessity signal. It showed a foil-level signal (directed cross-half edges, 144 of 144) that does not identify the required witness. A witness-selection operator built on that signal would be a foil detector, not an evidence-assembly mechanism. The audit should be extended to the contradiction, revision and provenance representations on a population that contains them before any Part A operator is considered.

## Shared — budget decoupling

**No new machinery needed.** Structural depth (`V3Config.structural_depth`), delivery items (`QueryPlan.budget.items`) and menu depth (`QueryPlan.menu_depth`) are already separate controls.

**One configuration seam.** `menu_depth` also sets the Tier-2 target (`k_target`). A depth-24 examination arm with a 10-item delivery cap changes admission as well as examination. The proposed seam is to hold the Tier-2 target at its compact-reference value while varying structural depth and delivery items. This is one configuration field, flag-gated, leaving historical profiles unchanged.

**Arms, as specified.** Compact reference (depth 10, deliver 10); broad examination, compact delivery (depth 24, deliver 10, Tier-2 target held); expanded reference (depth 24, deliver 24). The second arm is the one that tests whether examination without payload expansion helps.

## Instrumentation required before Part C measurement

- The eight historical failures, identified by an artifact that can be read, with the packer state at each failure (witness spans, attachment costs, packed order).
- A per-alternative record in the packer: text bytes packed before the attachment pass, and the remaining bytes at that point. Without this, stranding cannot be attributed to packing versus ordering.

## Not in this proposal

- No salience truncation, no scoring change, no new retrieval operator.
- No canonical source change; any implementation is in an isolated tree.
- No neural component.
