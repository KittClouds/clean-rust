# SUBSTRATE-00 · The Economics of Persistence

**Status:** BOUNDED SYNTHETIC DEVELOPMENT PROBE; NOT PRODUCT QUALIFICATION  
**Run:** substrate00-1796376105  
**Workload:** 64 families, 257 exact UTF-8 records, 255 typed edges, 138972 payload bytes.

| Engine | Open ms | Ingest ms | Reingest ms | Lookup p50 / p95 µs | Search p50 µs / hits | Native hybrid search p50 µs / hits | 3-hop p50 µs / nodes | Disk bytes | Exact | Idempotent | Atomic change | Stale write | Rollback | MCP tool p50 µs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---|---:|
| sqlite | 24.39 | 17.62 | 25.27 | 6.50 / 6.70 | 81.50 / 4 | — / — | 30.30 / 4 | 581632 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | — |
| khive | 44.90 | 72.12 | 79.29 | 76.40 / 120.90 | 179.70 / 4 | — / — | 137.90 / 4 | 1619144 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | 97.20 |
| graphqlite | 137.19 | 14.54 | 4726.57 | 233.20 / 365.90 | 162.90 / 4 | — / — | 1046.00 / 4 | 5213832 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | — |
| mentedb | 22.57 | 674.78 | 447.27 | 0.40 / 0.40 | 613.30 / 4 | 5.20 / 1 | 2.20 / 4 | 778309 | 257/257 before close; 257/257 after reopen | true | UNSUPPORTED native multi-record transaction | UNSUPPORTED native conditional revision update | UNSUPPORTED native atomic rollback | — |

## Notes and limitations

- **sqlite:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **khive:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **graphqlite:** Bulk node and bulk edge import are separate transactions; adapter-managed FTS/head updates use a separate transaction.
- **graphqlite:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **mentedb:** MenteDB's native API has no compare-and-swap or transaction spanning node, edge, and current-head state; kept as an explicit limitation.
- **mentedb:** pre-cutover census: records=257, edges=255, search_rows=257, heads=0
- Synthetic fixed-shape workload; one measured run per engine. Latencies are warm in-process observations, not confidence intervals.
- Khive and GraphQLite use SQLite; MenteDB uses its native file/index/graph persistence. SQLite control and custom adapter schemas are benchmark-owned.
- SQLite, Khive, and GraphQLite use equivalent FTS5 term queries. MenteDB's matched all-history search uses its paginated content-substring listing; its native BM25 hybrid recall is separately reported and hides superseded revisions.
- No app/library/production database, credentials, source documents, or existing Phoenix artifacts were read or written.

**Isolation:** all inputs are generated synthetic records. No Phoenix, Kammi Library, live MenteDB, production database, credentials, source documents, or existing artifact trees were used as benchmark targets.
