# DRAGONFLY-DELTA-DISPOSITION-V01

Status: DA-05 disposition. AI-only engineering review; no human review.

## Disposition

**DELTA_NOT_REQUIRED**

The compiled-generation architecture (one automaton per published generation, rebuilt when recognition changes and reused otherwise) satisfies the freshness and economic requirements measured in DA-05. The base-plus-delta treatment of directive section 48 is therefore not adopted. Directive section 48 makes it conditional, and the condition is not met.

## Basis

Directive section 48 admits a delta treatment only if the simpler architecture cannot satisfy freshness or economics, or if evidence establishes a compelling opportunity. The DA-05 measurements (`benchmarks/DA05-RECOGNITION-REUSE-V01.json`; `reports/DRAGONFLY-RENEWAL-ECONOMICS-V01.md`) show:

1. **A recognition-relevant renewal is affordable.** At 200,000 live surfaces the renewal path costs 866 ms of build and 107 ms of validation, 0.97 s in all. It is within T-BUILD (2.0 s) and T-LIFE (2.0 s, capture to publish), with a margin of about 2 times.
2. **The changes a delta would make cheap are already free.** Redundant, cancelled and metadata-only changes publish in about 0.0013 ms without compilation. A delta would not reduce that further.
3. **The changes that renew recognition are the only ones a delta would help, and it would help them only at the price of global arbitration.** A base-plus-delta treatment must keep enough candidates from both automata to perform global leftmost-longest arbitration, suppress deleted and replaced matches, and reconcile identifiers (directive section 49). That is the complexity the directive forbids building merely to avoid `DELTA_NOT_REQUIRED`. No measurement shows a failure that needs it.
4. **A delta would not address the measured residuals.** The largest measured costs are the 147 MB retained per generation at 200,000 (R-DA04-04), the mutation copy (R-DA04-01) and bulk load growth (R-DA04-02). The first would need a shared base, and the other two are on the mutation path, not the renewal path. A delta treatment would not reduce any of them without the arbitration complexity above.

## Residuals that do not gate this disposition

- **R-DA04-01, mutation copy.** A single upsert takes 518 ms at 200,000, which is the copy of the catalog for each change set. It is a writer-throughput limit, not a recognition-correctness or renewal-cost limit. The remedy is a copy-on-write catalog or a per-change-set overlay (DA-04 report, section 7). That is a mutation-path decision, separate from the delta decision. It is an owner decision.
- **R-DA04-02, bulk load growth.** 17.8 s at 200,000 is incremental loading, paid once. It is not on the renewal path.
- **R-DA04-04, retained bytes per surface.** 735 bytes per surface. Not split between automaton and inventory. A future measurement, not a gate.

## Reopen conditions

Reopen this disposition if a measured requirement fails. Each condition below is observable on the benchmark as it stands.

1. The freshness budget for a recognition-relevant change at 200,000 is tighter than about 1 s. The current capture, compile and publish cost is 0.97 s.
2. Sustained recognition-relevant renewals exceed about one per second at 200,000 on one build core. Each costs about 1 s of build and validation.
3. The memory budget is below about 300 MB at 200,000, which is the measured coexistence peak during a renewal publication (two generations).
4. The live population must exceed the consumer limit of 200,000 keys. The delta question then needs a new limit and a new benchmark.
5. Writer throughput becomes the bottleneck. At 518 ms per upsert, sustained mutation rates above about two per second saturate one writer. That condition points to R-DA04-01, the copy-on-write remedy, rather than to a delta treatment.

## What is not decided here

- The identifier-retention question (DA-05 cancellation horizon, section 5, Option A or B). It is an owner decision and does not affect this disposition.
- The copy-on-write remedy for R-DA04-01. It is an owner decision and is recorded as a candidate for DA-06 handoff.
