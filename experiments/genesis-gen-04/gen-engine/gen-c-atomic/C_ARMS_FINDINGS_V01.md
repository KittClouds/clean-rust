# GENESIS V4-04C-01 — Atomic closure isolation: findings (V01)

**Status:** exploratory measurement on the frozen GEN-00 G-E v02 diagnostic packet (exposed; GEN-03 replay input). AI-only analysis, single reviewer; no human adjudication. Not a qualification, not promotion, not production authority. No canonical source changed. No obligation operator. No gold-informed runtime reservation. No G0-T2 or unopened evaluation access.

## 1. Question

Does atomic reservation of a witness object (text plus required attachment) before admission solve the historical attachment starvation, or does it only change where the failure appears?

## 2. Inputs and provenance

| Item | Source |
|---|---|
| Packet | `experiments/genesis-gen-00/data/gen00-t1-diagnostic-ge-v02.json` (472 passages, 144 queries, items 24, bytes 32768, tokens 1500, multi_field true) |
| Historical baseline | `experiments/genesis-gen-03/results/gen03_scientific_reconciliation_v01.json`, block `r1_exp3d_attachment_starvation_reconciliation` (9 cases) |
| Isolated tree | `experiments/genesis-gen-04/gen-engine-c-instr/` (copy of canonical `src`; canonical `gen-engine/src` unchanged) |
| Export | `gen-engine-c-instr/src/bin/c_arms.rs` → `gen-c-atomic/raw/C_ARMS_RAW.json` |
| Analysis | `gen-c-atomic/C_ARMS_ANALYZE.py` → `gen-c-atomic/C_ARMS_ANALYSIS.json` |

Settings: profile `FrozenProfile::Gen`; pool `ExactLimit(150)`; menu depth 24; delivery items 24, bytes 32768, tokens 1500. Witness alternatives and foil lists are **not** passed to the packer in the arm runs (empty slices).

## 3. Arms

- **C0 (historical, text-first).** `atomic_objects = false`. Text is admitted against the remaining byte and token budget. Attachments are packed in a second phase from what remains.
- **C1 (conservative atomic).** `atomic_objects = true`. Each candidate is admitted only when its text plus full attachment fits the remaining bytes, in frozen menu order. No second phase. Inventory, menu order, scores and budgets are unchanged.
- **C2 (runtime dependency closure).** Not run. No legitimate dependency metadata exists independently of gold. `requires_attachment` is a gold-only field in this packet, and no runtime source for it was identified.
- **O1 (feasibility oracle, diagnostic only).** Exists within the menu and budgets: some gold alternative whose text plus required attachments fits the byte, token and item budgets. It is not supplied to C0 or C1.

## 4. Boundary gate (information boundary)

- **Structural.** `acquire_score`, `select_menu` and the density admission path take no witness argument. Witnesses reach only `pack`, through the completion accounting. In the export, neither arm receives witnesses.
- **Empirical mutation test.** For all 144 queries, each arm was run once with gold removed, once with the gold alternatives and foils present, and once with gold flags flipped (`requires_attachment` inverted, span bounds zeroed, passage ids kept valid).
  - Result: **all equality checks true** for both C0 and C1 (menu, delivered order and attachment ids).
  - Gold-only fields do not influence selection or packed evidence.

## 5. Replay fidelity (historical baseline, GEN-03)

- C0 reproduces the **full GEN-03 failing set of 9 queries**: 8 attachment-starvation cases (`fam_v2_ge_comp_1_q7`, `fam_v2_ge_comp_2_q0`…`q6`) and 1 menu eviction (`fam_v2_ge_comp_2_q7`).
- For the 8 attachment cases, every recorded field matches exactly: the first failing boundary, witness #2 menu rank (17–24), attachments packed (15), attachment bytes (30720), tokens (245), and the oracle budget feasibility (True).
- For the 9th case, the only difference is the **label**: GEN-03 records `MENU_SELECTION_EVICTION_K24`, the analysis records `MENU_EVICTION`. Witness #2 is absent from the menu in both. The oracle budget-only feasibility also agrees (True).

Documentary attribution is therefore **established**, and executable reproduction is **established** for the 9-case set.

## 6. Results (144 queries, 24 attachment-bearing, 120 attachment-free)

| Measure | C0 | C1 |
|---|---|---|
| Complete witness-set delivery (any gold alternative fully delivered) | 135 / 144 | 135 / 144 |
| Historical completions preserved / lost / gained | — | **135 / 0 / 0** |
| Stranded text (witness text delivered, required attachment missing) | 8 cases | **0** |
| Complete evidence objects omitted (minimum over alternatives, summed) | 9 | 9 |
| Gold witness in menu but not delivered | 0 | **8** |
| Items delivered (total) | 1632 | 1440 |
| Bytes delivered (text plus attachment, total) | 1,065,179 | 1,053,083 |
| Tokens delivered (total) | 38,021 | 36,101 |
| Attachments packed (total) | 360 | 360 |
| Attachment bytes (total) | 737,280 | 737,280 |
| Attachment bytes for objects not in any gold alternative | 706,560 | 706,560 |
| Attachment-starvation cases | 8 | 0 |
| Attachment-free controls with identical output | — | 120 / 120 |

Per-case first-failure boundaries (the 9 failing cases):

| Query | C0 | C1 |
|---|---|---|
| `fam_v2_ge_comp_1_q7` | PACKING_BUDGET_STARVATION | ADMISSION_OMISSION_IN_MENU |
| `fam_v2_ge_comp_2_q0` … `q6` (7 cases) | PACKING_BUDGET_STARVATION | ADMISSION_OMISSION_IN_MENU |
| `fam_v2_ge_comp_2_q7` | MENU_EVICTION | MENU_EVICTION |

`ADMISSION_OMISSION_IN_MENU` means the witness passage is in the menu but its whole object was not admitted. The label is new in this analysis.

Oracle O1 (diagnostic): a gold alternative is feasible within the menu and budgets for **143 / 144** queries. It is feasible for **all 8** cases that C0 fails at packing and for **all 8** that C1 fails at admission. The one query it rejects is the menu-eviction case, where the witness is not in the menu at all.

## 7. Answers to the research questions

1. **Does atomic reservation eliminate partial objects?** Yes. Stranded text falls from 8 to 0. No text is delivered without its required attachment.
2. **Does it improve complete witness delivery?** No. Complete delivery is 135 / 144 in both arms. C1 gains no historical case.
3. **Does it merely convert starvation into whole-object omission?** Yes, for the 8 cases. The same 8 witnesses are absent under C1, and the omitted-object count is 9 in both arms. The partial object becomes a whole omission.
4. **Does it consume resources on irrelevant attachments?** The same attachment set is consumed in both arms (360 attachments, 706,560 bytes on objects outside every gold alternative). Atomic reservation does not reduce irrelevant attachment consumption. It moves that consumption earlier, before text-only candidates are admitted.

## 8. Mechanism of the conservative-closure resource regression

In C1, the attachment-bearing candidates reserve 2048 bytes each as they are admitted, in menu order. Roughly 30,720 of the 32,768 bytes are consumed before the later text-only candidates. C0 admits text first, so it fills 24 slots (1,510 text bytes), and attachments take what remains in phase 2.

Result: 24 queries deliver fewer items under C1 (1,632 → 1,440, a loss of 192 items). The attachment count is unchanged. The loss is pure text-only throughput. It is the regression named in the dispositions.

## 9. Dispositions

| Disposition | Status | Evidence |
|---|---|---|
| ATOMIC_INTEGRITY_GAIN | **Earned** | Stranded text 8 → 0. No partial witness objects under C1. |
| COMPLETE_WITNESS_RECOVERY | **Not earned** | 135 → 135. Zero recovered cases. |
| ATOMIC_OMISSION_TRADEOFF | **Observed** | 8 partial objects become whole-object omissions. |
| CONSERVATIVE_CLOSURE_RESOURCE_REGRESSION | **Observed** | 192 fewer items across 24 queries; attachment bytes unchanged. |
| SELECTION_LIMITATION_IDENTIFIED | **Earned** | 8 gold alternatives are oracle-feasible under the same menu and budgets but fail under C1. The admission is order-based, not feasibility-aware. |
| BLOCKED_BY_HISTORICAL_REPLAY_INPUT | **Not triggered** | The 9-case failing set and the 8 attachment-case fields reproduce from the GEN-03 receipt. The 9th differs only in label. |

## 10. Timing and allocation (warm, 11 timed sweeps, 144 queries each)

- C0: p50 6.9–7.0 µs; median sweep p95 39.4–39.6 µs; 5,429 allocation calls and 185,260 bytes per sweep.
- C1: p50 7.0–7.1 µs; median sweep p95 39.4–39.6 µs; 5,429 allocation calls and 185,260 bytes per sweep.
- The three repeated timing runs agree within about 0.2 µs. The arms are indistinguishable on latency and allocation. This is single-process, single-host timing and was not replicated on other hardware.

## 11. Implication and what is not established

- **Atomic reservation alone is not a composition candidate.** It eliminates partial objects but does not recover any historical failure. It trades 8 partial witnesses for 8 whole omissions and costs 192 text-only items.
- The remaining 8 failures are a **selection limitation**, not a closure limitation: the gold alternative is feasible, but the admission order spends the budget on earlier attachment candidates first.
- Any next step needs a feasibility-aware admission that uses only runtime-legitimate information. Such information must not come from `requires_attachment` or `witness_alternatives`. A separate OWNER:GO is required before any such step.
- C2 is not run. No independent dependency source exists, so this disposition is not tested.
- Scope: one 144-query packet, exposed. These results are not generalizable beyond it, and they are not held-out evidence.

## 12. Files

- `gen-engine-c-instr/src/direct_runtime.rs`, `src/pipeline.rs` (atomic switch and accessors; isolated)
- `gen-engine-c-instr/src/bin/c_arms.rs` (export and mutation test)
- `gen-c-atomic/raw/C_ARMS_RAW.json` (per-query menus, deliveries, attachment ids, cost table, mutation test, timing)
- `gen-c-atomic/C_ARMS_ANALYZE.py` and `gen-c-atomic/C_ARMS_ANALYSIS.json` (measurement, replay, per-case boundaries)
- `gen-c-atomic/C_ARMS_FINDINGS_V01.md` (this file)
