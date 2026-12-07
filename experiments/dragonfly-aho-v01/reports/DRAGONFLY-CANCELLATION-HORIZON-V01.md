# DRAGONFLY-CANCELLATION-HORIZON-V01

Status: DA-05 report. AI-only engineering review; no human review. Contract: `contracts/DRAGONFLY-RECOGNITION-REVISION-CONTRACT-V01.md`. Economics: `reports/DRAGONFLY-RENEWAL-ECONOMICS-V01.md`.

This report answers directive section 46: whether batch-oriented lexical changes that cancel before publication can leave the compiled automaton in use. It also separates the four things the directive asks us to keep apart.

## 1. The four things

- Committed dictionary mutations. Each committed change set advances the store revision and is visible to the next snapshot at once.
- Recognition publication boundaries. The consumer chooses when to build and publish. The store never defers a publication, and it does not hold a change back to report fewer rebuilds.
- Net effective recognition changes. The difference, in the recognition contract, between the serving generation and the snapshot. It is decided by the fingerprint and both digests.
- Consumer freshness requirements. The serving generation may lag the store by `Publisher::status(...).behind_by()` revisions. The lag is reported. A lagging generation is never reported as current.

Cancellation concerns the third item. Changes that cancel in the second item can still be different in the third, or can be the same. This report establishes which.

## 2. Cases and results

Each case is a sequence of committed mutations between two publications. The table reports what the consumer observes.

| Case | Committed mutations | Revision advance | Net recognition change | Automaton | Publication | Test |
| --- | --- | ---: | --- | --- | --- | --- |
| Add a new surface, then remove it, in separate calls | 2 | +2 | none | reused | Redundant | `a_batch_that_cancels_before_publication_publishes_nothing_and_reuses_the_automaton` |
| Add an alias, then remove it, in separate calls, returning to the published inventory | 2 | +2 | none | reused | Redundant | `returning_to_the_published_effective_inventory_is_recognised` |
| Remove a published surface and re-admit it in one change set (`replace`) | 1 | +1 | none; identifier kept | reused | Redundant | `removing_and_readmitting_within_one_change_set_keeps_the_identifier` |
| Remove a published surface, then re-admit it in a later call, before publication | 2 | +2 | identifier changes | rebuilt | Published | `a_changed_surface_identifier_requires_renewal` |
| Relabel an entry's casing, then leave it | 1 | +1 | none | reused | Redundant | `a_metadata_only_change_reuses_the_generation_without_compilation` |
| Same entry upserted twice with the same content | 1 | 0 (redundant mutation) | none | reused | Redundant | `redundant_insertion_and_absent_removal_compile_nothing` |

The benchmark (DA-05 run, 200,000 live surfaces) reports the cancellation case as: two committed mutations at 883.5 ms in total, a reuse decision of 0.0008 ms, and a redundant publication of 0.0005 ms. The build that would otherwise have been run costs 866 ms at that size.

## 3. Where cancellation holds, and where it does not

Cancellation holds across any number of change sets when no published identifier is involved. The recognition fingerprint is a function of the current state, not of the history of the state. So a surface that was never published can be added and removed in any number of separate calls before publication, and the publication is redundant. The first row shows this with two separate calls.

Cancellation does not hold across separate change sets when a published surface is removed and re-admitted. Within one change set the store keeps the surface's identifier: a surface is collected only at the end of a change set, when no entry references it. Across two change sets the surface is collected, and the re-admission gets a new identifier. The automaton reports identifiers, so the recognition contract really differs, and renewal is required. This is the case the fourth row covers. It is the one place in the horizon where a net lexical no-op renews recognition.

The cost of that case is one rebuild: 866 ms at 200,000 surfaces, plus about 0.1 s of publication validation, against 0.0008 ms for a cancellation that holds. Whether that cost matters depends on how often published surfaces are removed and re-admitted before publication. That is a property of the consumer's workload, which this report does not measure.

## 4. Why the store does not defer publication

Directive section 46 says not to defer required visibility merely to report fewer rebuilds. The store therefore publishes nothing on its own. Its job is to let the consumer decide without rebuilding when nothing recognition-relevant has changed. Holding a publication back to collect more cancellations would trade freshness for fewer rebuilds, which the directive forbids.

## 5. Owner decision: retain retired identifiers until publication

The only open horizon limit is the identifier rule. A removed surface's identifier is not kept. Two designs can remove that limit.

- Option A, as built. Identifiers are collected with their surfaces. Re-admission renews recognition. Simplest; no extra state; the cost is one rebuild for a removed and re-admitted published surface.
- Option B. The store keeps each retired surface's identifier until the next publication, and re-admission reuses it. It costs one small map entry per surface removed since the last publication, and the consumer's publication call clears it. With Option B, the fourth row becomes a redundant publication, and the horizon is bounded by the publication boundary instead of by the change set.

Option B needs a clear publication-boundary signal from the consumer, and it must be cleared on every successful publication, so that a retired identifier is never reused in a recognition contract that the serving generation does not share. It is a bounded change, and it is not implemented here. I recommend Option B only if the consumer's workload removes and re-admits published surfaces often. Otherwise Option A is the cheaper and simpler contract. The choice is the owner's.

## 6. What is and is not claimed

Claimed and tested:

- Cancellation of never-published surfaces holds across separate calls and any number of them, with no compile and a redundant publication.
- Return to the published inventory, by any sequence that nets to it, holds with no compile.
- Within one change set, removal and re-admission of a published surface holds.

Not claimed:

- That removal and re-admission across change sets holds. It renews recognition (Option A).
- Any bound on the number of mutations between publications. The store has no such bound, and none is needed for correctness. Each mutation costs an O(n) catalog copy, which is DA-04's residual R-DA04-01, so long horizons increase mutation cost, not publication cost.

## 7. Residual

- R-DA05-01: identifier retention across change sets. Removal and re-admission of a published surface renews recognition. Owner decision, section 5.
