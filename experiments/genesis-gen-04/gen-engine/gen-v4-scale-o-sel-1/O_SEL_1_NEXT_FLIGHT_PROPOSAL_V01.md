# O-SEL-1 next-flight proposal (V01)

**Status:** proposal only. Not authorized, not executed. No promotion. Dual-scientist review required.

## Immediate decisions for review

1. **Accept or reject O-SEL-1 on the measured evidence.** Correctness and observation parity pass. Performance is resolved on the two dense regimes, marginal on mixed, and inconclusive or absent on rare and 100K mixed.
2. **Observation policy.** The lazy accessor is correct but costs about 20 to 30 times the historical copy on dense regimes. Options, in order of preference for review:
   - keep the accessor lazy, and document that full-inventory observation is a diagnostic cost;
   - add a workspace-owned, explicitly requested observation buffer, populated by a mutable call, so repeated observations of one query sort once (this changes the workspace API and needs its own contract);
   - restore eager materialization only for observation-enabled arms.
3. **Mixed-regime follow-up.** A replicate of the mixed 10K regime with more process repeats would decide whether the 5.3% median is real, before any claim is made about mixed.

## Candidate next experiments (not authorized)

- **Minimum-df fold.** Maintain the minimum winner document frequency at write time, consuming final group winners rather than transient winners, with recomputation on replacement and a shadow check against `min_df_ratio`. The S1c counts (2.4k to 83k min-df calls per query) motivate it. Its time share must be measured as its own fold experiment.
- **Singleton specialization.** Rank after the minimum-df fold. Expect a small effect; S1c shows no competition on singleton groups, but winner writes and resets remain.
- **Selection cost.** The current selection makes about 2.7 comparator calls per eligible candidate on moderate and about 2.3 on ubiquitous. A pre-filter on the tier or score lower bound could reduce it. This needs a proof and its own parity gate.

## Not in this proposal

Authoritative O1, O2, singleton specialization, min-df fold, acquisition pruning, windowing, block index, compression, capacity 128, Phase II, production integration, canonical changes, or automatic promotion.
