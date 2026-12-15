# SUBSTRATE-00 · The Economics of Persistence

**Status:** BOUNDED SYNTHETIC DEVELOPMENT PROBE; NOT PRODUCT QUALIFICATION  
**Run:** substrate00-1796375937  
**Workload:** 64 families, 257 exact UTF-8 records, 255 typed edges, 138972 payload bytes.

| Engine | Open ms | Ingest ms | Reingest ms | Lookup p50 / p95 µs | Search p50 µs / hits | Native hybrid search p50 µs / hits | 3-hop p50 µs / nodes | Disk bytes | Exact | Idempotent | Atomic change | Stale write | Rollback | MCP tool p50 µs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---|---:|
| sqlite | 24.97 | 19.23 | 28.67 | 6.60 / 6.80 | 80.70 / 4 | — / — | 107.10 / 4 | 581632 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | — |
| khive | 42.97 | 69.96 | 81.19 | 71.00 / 122.00 | 245.90 / 4 | — / — | 139.10 / 4 | 1619144 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | 99.80 |
| graphqlite | 121.50 | 13.60 | 5170.05 | 233.00 / 344.40 | 162.10 / 4 | — / — | 1082.40 / 4 | 5213832 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | — |
| mentedb | 18.50 | 699.71 | 455.70 | 0.40 / 0.60 | 628.20 / 4 | 10.30 / 1 | 2.80 / 4 | 778309 | 257/257 before close; 257/257 after reopen | true | UNSUPPORTED native multi-record transaction | UNSUPPORTED native conditional revision update | UNSUPPORTED native atomic rollback | — |

## Notes and limitations

- **sqlite:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **khive:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **graphqlite:** Bulk node and bulk edge import are separate transactions; adapter-managed FTS/head updates use a separate transaction.
- **graphqlite:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **mentedb:** MenteDB's native API has no compare-and-swap or transaction spanning node, edge, and current-head state; kept as an explicit limitation.
- **mentedb:** pre-cutover census: records=257, edges=255, search_rows=257, heads=0
- Synthetic fixed-shape workload; one measured run per engine. Latencies are warm in-process observations, not confidence intervals.
- Khive and GraphQLite use SQLite; MenteDB uses its native file/index/graph persistence. SQLite control and custom adapter schemas are benchmark-owned.
- GraphQLite and SQLite/Khive use equivalent FTS5 side indexes; MenteDB uses its native text retrieval index with embeddings and cognitive inference disabled.
- No app/library/production database, credentials, source documents, or existing Phoenix artifacts were read or written.

**Isolation:** all inputs are generated synthetic records. No Phoenix, Kammi Library, live MenteDB, production database, credentials, source documents, or existing artifact trees were used as benchmark targets.
