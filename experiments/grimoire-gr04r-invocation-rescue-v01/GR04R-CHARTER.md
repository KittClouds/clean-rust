# GR-04R: invocation rescue

Campaign `grimoire-gr04r-invocation-rescue-v01`. Parent `grimoire-gr04-abstraction-forge-v01`. Review: AI only.

## Authority

`OWNER_GO__GRIMOIRE__GR04R__RESCUE_DEVELOPMENT_A001`, relayed by the owner on 2026-12-13, with Scientist 1's GR-04R Mathematical Pass I adopted as working research. Development only. **No terminal seed, no terminal run, no qualification, no push, merge or tag.** A terminal contract needs a separate Owner GO.

## What stays fixed

- GR-00 to GR-03 and the K0 kernel are used unchanged.
- GR-04 source, receipts, freeze, frozen binary, exposure ledger and Q001 outputs are read only. This campaign has its own workspace and depends on the GR-04 learner and workload generator as libraries.
- Q001 stays `INCONCLUSIVE`. Nothing here amends or replaces it.

## Question

Can acquired definitions be invoked so that their computational benefit exceeds their complete invocation cost, against a no-library search given the same search improvements?

## Arms

| Arm | Library | Search |
|---|---|---|
| E0 | none | eager (the GR-04 enumeration) |
| E1 | B2 greedy, K=4 | eager |
| D0 | none | demand-directed |
| D1 | B2 greedy, K=4 | demand-directed |

Further arms: gated invocation (compatible, direct, definition-level), best fixed subset, placebo matched to **B2**, privileged oracle, retrospective portfolio oracle.

## Claims that must not be conflated

- **Exact** modes return the same consistent set at the same minimum cost as eager search. This is tested, not assumed.
- **Gated** modes admit fewer applications, so they claim a minimum cost under the gated portfolio only. They are labelled and compared against E1 and E0 program by program.
- Signature agreement is agreement on the supplied worlds, not equivalence. Minimum cost is not identification.

## Exposure ledger

| Workload | Status | Use here |
|---|---|---|
| Dev seeds `0x67040001..3` | exposed in GR-04 development | diagnosis and parity |
| Q001 attempts 1 and 4 | exposed, adjudicated | diagnosis |
| Q001 attempts 2, 3, 5, 6 | exposed as certificates only | diagnosis; their arms were never run in GR-04 |

| `stress-v1` sparse8 / sparse16: tasks `0x67045101`, `0x67045102` | new development | 8 and 16 worlds: incomplete observation, more ambiguity |
| `stress-v1` domain5: tasks `0x67045103` | new development | five fresh entities: more bindings per definition and a larger universe |
| `stress-v1` deep6: tasks `0x67045104` | new development | inline size 6 compositions, where a definition can remove a level |
| `stress-v1` lib-placebo: placebo `0x67045001`, dev tasks | new library on exposed tasks | eight overlapping definitions, half unhelpful |
| `stress-v1` lib-arity3: dev tasks | new library on exposed tasks | definitions of arity 3: more bindings |

All `stress-v1` populations use the library acquired from history seed `0x67040001` and were declared before their first run. None of the workloads in this table is fresh terminal evidence.
