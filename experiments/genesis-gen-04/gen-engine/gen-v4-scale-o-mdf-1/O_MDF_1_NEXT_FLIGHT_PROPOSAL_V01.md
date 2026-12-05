# O-MDF-1 next-flight proposal (V01)

**Status:** proposal only. Not authorized, not executed. No promotion. Stop for Scientist 1 and 2 review and a new OWNER:GO.

## Decision for review

1. **MDF-1 as an authoritative optimization: do not promote.** The exact fold is valid (shadow and digest parity), but its physical cost is higher than the historical scan on dense regimes: resolved regression on 10K ubiquitous (-62%) and 10K mixed (-37%), and three repeats slower on 10K moderate.
2. **Retain the fold as a validated research artifact** (feature-gated, not canonical).

## Candidate next isolated experiment (not authorized)

The measurements show the fold's saving is the historical reads of None slots, while document-frequency lookups do not fall. A candidate that targets the lookups directly is:

- **Winner-time frequency cache.** Store the document frequency of each winner kind in the winner slot at the moment the winner is written (a per-slot integer, written where `winners_kind` is written). The historical scan then reads a stored integer per non-None slot, with no posting-list length lookup. Exactness: the frequency of a kind is fixed for the corpus, so the stored value equals `winner_df(kind)`; the final winner is read at query end, as in the historical scan, so the transient-fold hazard does not arise. Cost: one extra integer per slot and one lookup per write, which must be measured as its own fold experiment, with shadow equivalence before authoritative use.

This candidate targets the df-lookup count (16.6M on mixed, 53.7M folds on ubiquitous). It is a hypothesis, not a result.

## Not in this proposal

Authoritative MDF-1 promotion, per-query observation caching, singleton specialization, ordinal encoding, active-width or touched-only transformation, acquisition pruning, windowing, compression, capacity 128, Phase II, canonical integration, automatic promotion.
