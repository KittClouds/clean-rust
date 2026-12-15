# FPI binding follow-up

**December 2, 2026 · Design only · Owner-directed development**

**Question:** Can a frozen-feature reader locate and orient both observation operands on unfamiliar syntax while a separate consumer prevents wrong-address updates at useful coverage?

The owner is moving this follow-up out of Scientist 1’s FPI scope. The engineering follow-up has its own identity and can hand evidence to Kestrel at an agreed boundary. Kestrel Phase I retains its frozen UltraBERT contract. FPI v04 remains closed at `BOUNDED_NEGATIVE_CONFIRMATION_HOLD`, and Stage 0A.3-T remains a separate design for adaptive computation over typed inputs. This plan authorizes no fits, fresh confirmation contact, mutable updates, or checkpoint transfer.

## The failures to climb

| FPI v04 confirmation measure | Native R4 | What the follow-up must resolve |
| --- | ---: | --- |
| Exact observed address | 59.89% | Locate both observation operands, including multiword mentions and distractors |
| Exact queried address | 95.55% | Preserve this path as a control |
| SWAP recall | 60/120, 50.00% | Distinguish a real role reversal from a change in surface order |
| Stream observed-address exactness | 38.46% on observation-bearing steps in a 144-step, three-world stream slice | Carry exact observed addresses through sequential input |
| Wrong-query commitments | 13 simulated events | Audit eligibility and actual destinations over all relevant steps |

Presence, literal value and query relation are retention measures. The rescue reported 100% observed-value and relation scores on its contract. The full public grammar parser is a ceiling for that specified grammar. The train-only parser and frozen R4 are useful controls for transfer. R4’s 71.67% three-class balanced accuracy trailed the pooled linear control’s 72.22% while emitting a structured record that made the failure inspectable. [Confirmation report](../fpi-00-frozen-plastic-interface-v04/FRESH-CONFIRMATION-REPORT.md)

Gold observation spans raised three-class balanced accuracy from 71.67% to 88.33% and SWAP recall from 50.00% to 75.83%. Gold query spans alone left both scores unchanged. Gold roles took the tested record assembly to 100%. The gold-observation arm nevertheless raised simulated wrong-query commitments from 13 to 28. Until commitment counts and paired transitions are reconstructed, the rise could reflect changed coverage, changed error rate among commits, or both. [Oracle ladder](../fpi-00-frozen-plastic-interface-v04/BINDING-ORACLE-LOCALIZATION.md) · [Record consistency report](../fpi-00-frozen-plastic-interface-v04/SEMANTIC-RECORD-CONSISTENCY-REPORT.md)

## 0. Reconstruct the failure on opened evidence

**First ticket, once dispatched:** write a read-only replay and a paired per-row ledger for native R4, gold observation spans, and gold roles. Reuse the pinned public cache and original scorer where available. Preserve the original metrics and compare the added audit columns separately. If checkpoint, feature or exposure receipts are incomplete, name the gap and label any recomputation as a development reconstruction.

For every eligible row, record the legal candidate span pool, whether each reference operand occurs in it, pair rank, predicted spans and source offsets, predicted observation and query roles, correspondence, write eligibility and simulated destination. Keep the reference roles and keys in scoring only. Partition the first failure into absent from the candidate pool, present but outranked, incomplete or overlapping boundary, wrong role with correct unordered spans, wrong identity after orientation, or unsafe commitment. Log later failures as well where a controlled injection makes them observable.

Reconstruct the `13 → 28` change with a paired transition table. Report attempted, correct and wrong commits, eligible observations, query-MATCH coverage, non-MATCH false-commit rate, and wrong / attempted. Break it out by MATCH, SWAP, MISMATCH, ambiguity and NO_OBS, plus construction family and stream world. Keep a zero-attempt rate undefined and show coverage beside it. The legacy stream wrong-commit counter covers NO_OBS steps. Add a destination audit for observed steps and distinguish the observed key from the query key. The legacy stream exact-observed-address check compares context and entity, while the compiler fills the relation using the query relation prediction. Preserve the historical score and separately test observation-owned relation provenance, or an explicit public grammar guarantee that licenses the binding. [Worker](../fpi-00-frozen-plastic-interface-v04/scripts/fpi_v04_risc_worker.py)

## 1. Recover observation operands

Take one intervention from the replay, at the earliest failing seam.

| Replay finding | Smallest matched development test |
| --- | --- |
| Correct spans absent from the legal pool | Compare the existing enumerator with one bounded change to observation span eligibility, such as a larger valid mention length if the trace shows truncation. Report both-operand candidate recall and pool size before fitting. |
| Correct spans in the pool and outranked | Keep the pool and R4 readout fixed. Compare existing span teaching with matched observation-side hard negatives drawn from near-boundaries, repeated surfaces and bystanders. Keep the query pointer, orientation head and auxiliary heads fixed for localization attribution. |

Use the same frozen LFM3 feature ABI, training rows, labels, seeds, update budget and scorer for paired trained arms. Both get the same auxiliary span labels. Preserve the v04 weak-supervision result as evidence that three-class accuracy can conceal a broken pointer. Treat L14 specialization as a later fallback only if the matched localization test and residual trace warrant it. The single-depth advantage was measured for R3 on TUNE, so its transfer to the selected R4 is untested. [Auxiliary teaching](../fpi-00-frozen-plastic-interface-v04/AUXILIARY-TEACHING-ABLATION.md) · [Negative controls](../fpi-00-frozen-plastic-interface-v04/BINDING-NEGATIVE-CONTROLS.md)

Primary localization endpoint is exact recovery of **both unordered observation spans** on unfamiliar constructions. Score native ordered address and SWAP as downstream checks. Keep separate slices for the C6/C8-style prepositional and cross-syntax failures, C4-style multiword interference, and familiar single-word grammar. Learn on disjoint semantic roots and construction families. Cross syntax exposure, name exposure, and single versus multiword status where support permits. Previously scored confirmation is opened diagnostic material. Compile the exposed patterns into regressions and keep any later prospective comparison distinct, grouped by grammar family and semantic world. Record missing cells instead of extrapolating across them.

## 2. Diagnose and repair role orientation

With the observation candidates pinned, compare the existing antisymmetric router and one matched orientation lesson. Run both with native spans and with the identical unordered oracle spans for diagnosis. On correct spans, score exact context/entity roles, both directions of argument reversal, and complete transformation groups where a meaning-preserving syntax change keeps the ordered key fixed. Antisymmetry under swapping candidate enumeration is an algebraic control. The semantic test is whether changing who acts on whom changes the ordered key while an equivalent rendering preserves it.

Only spend a fit on orientation if the replay shows a persistent orientation deficit after localization. Use the same training exposures and two paired seeds. For example, replace part of the existing direction loss with an equally weighted paired consistency/reversal term on the same labeled examples, keeping capacity and updates fixed. Do not change query supervision, the identity comparison or the feature surface in this comparison. If a gain exists only with gold spans, record a conditional orientation result and keep native acquisition unresolved.

## 3. Audit the write boundary in shadow

Treat this as a separate comparison on each arm’s same native predictions. The legacy commitment flag is one output to score. In the proposed typed consumer, the query is a lookup and the eligible observation supplies its own address. A deterministic validator checks observed presence, pinned span identity, unique role binding, valid address, and applicability before allowing a shadow update. When any required binding is unresolved, abstain. Query agreement alone cannot manufacture observational evidence. Score an incorrect **predicted observation key** as a destination error even if the consumer never routes writes through the query.

Maintain separate fields for parse validity, epistemic status and update eligibility. A well-formed observation can still be noisy or poisoned. Keep receipt-backed shadow simulation over unordered-oracle and native rows, with dedicated NO_OBS, repeated-identity, role-deletion, SWAP and MISMATCH controls. No mutable learner receives updates in this plan.

## Decision and stop

- **Development advancement.** A concrete proposed minimum is **+10 percentage points** on paired exact unordered observation-span recovery for unfamiliar constructions, with improvement in both seeds and visible family-level breadth. Keep native SWAP at or above the historical **60%** floor. Track exact ordered address, full records and held-out-family losses alongside headline scores. Keep observed value, query relation and query binding at the matched control level subject to a tolerance fixed before fitting.
- **Shadow safety.** Require **zero** wrong destinations and zero writes on unresolved or absent observations in the finite evaluated suite. Agree a positive coverage floor before fitting. As a starting point, require correct observed-key shadow updates on at least **90%** of independently designated eligible observation steps, with rates shown separately for eligible MATCH and non-MATCH. A system that refuses everything cannot pass. This floor is proposed for the successor. The v04 stream gate required exact address integrity.
- **Stop after one supported localization change and one supported orientation change.** A win confined to known templates or an oracle surface stays a development finding. A mixed or negative result closes this comparison. A later independent evaluation, adaptation experiment or integration is a separate owner decision.

Use one shard lifecycle at a time. The archived `2,087.66 MiB` pause and `1,697.40 MiB` compliant replay make the resource failure concrete. Set the successor’s compute ceilings prospectively and record peak memory and wall time per arm. Keep original attempts, repairs, and null results under distinct identities. Deliver the paired failure ledger, matched comparison, and shadow risk/coverage receipt as proposed research evidence. [Disposition](../fpi-00-frozen-plastic-interface-v04/V04-SENSOR-DISPOSITION.json)

## Handoff boundary

Scientist 1 can cite the closed result and continue FPI’s adaptive-baseline design. The separate engineering lane owns the replay, teaching comparison and shadow audit after dispatch. Kestrel may inherit the measured failure anatomy and the method for testing it. Transferring an LFM3 checkpoint, changing Kestrel’s active UltraBERT work, or connecting a sensor to FPI remains a separate decision.

Library anchors verified on December 2, 2026. The v04 disposition is `art_a90cdf1c5983e775` under `research:run:fpi-00-v04:stage0a2r-rescue:20261202T0955Z`. The FPI typed-interface design is `art_b83e0b96c7516540` under `research:design:fpi-00-v04:typed-0a3t-proposal:20261202T0955Z`. Both local source hashes match their registered evidence. [Typed-interface proposal](../fpi-00-frozen-plastic-interface-v04/TYPED-INTERFACE-ADAPTIVE-READINESS-PROPOSAL.md) · [Kestrel Phase I](../kestrel-phase-i-perception-slope-v01/README.md)
