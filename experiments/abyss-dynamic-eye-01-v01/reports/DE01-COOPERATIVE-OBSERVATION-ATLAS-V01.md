# DE-01 Cooperative Observation Atlas

The native interval bus checks source, generation, scope, arithmetic, query, candidate, and `k` bindings before intersecting bounds.

| Fixture | Result | Disposition |
|---|---|---|
| `coop-complementary-intervals-v1` | Intersected; ordered top-k `[0,1]` certified | PASS within exact interval contract |
| `coop-incompatible-generation-v1` | Refused | PASS fail-closed generation/binding control |
| `coop-empty-intersection-v1` | Refused for invalid/incomplete coverage | PASS fail-closed control |

In the integrated numeric runner, three consumers share a query-level exact scoring pass over the union of permitted typed candidate IDs, then receive private scope-filtered ordered results and witnesses. All 672 tasks match their exact references. No decoy/out-of-scope candidate is ranked for a consumer.

**Economic limitation:** integrated B1 measures conservative shared exact; the B5 private delivery trace is present, but there is no separate complete native cost attribution proving a cooperative advantage over B1. The historical complementary family (neither individual eye certifies, but 57/128 combined fixtures do) was not recovered from the missing archive and was not replayed. Trusted evaluator, secure multiparty computation and production disclosure remain outside scope.
