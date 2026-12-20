# SUBSTRATE-00 · The Economics of Persistence

**Status:** BOUNDED SYNTHETIC DEVELOPMENT PROBE; NOT PRODUCT QUALIFICATION  
**Run:** substrate00-1796375776  
**Workload:** 64 families, 257 exact UTF-8 records, 255 typed edges, 138972 payload bytes.

| Engine | Open ms | Ingest ms | Reingest ms | Lookup p50 / p95 µs | Search p50 µs / hits | 3-hop p50 µs / nodes | Disk bytes | Exact | Idempotent | Atomic change | Stale write | Rollback | MCP tool p50 µs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---|---:|
| sqlite | 14.00 | 20.02 | 26.81 | 6.50 / 14.40 | 111.10 / 4 | 51.10 / 4 | 581632 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | — |
| khive | 44.72 | 73.98 | 80.97 | 73.70 / 117.30 | 204.10 / 4 | 159.20 / 4 | 1619144 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | 93.90 |
| graphqlite | 137.07 | 13.72 | 5050.62 | 275.00 / 435.40 | 151.10 / 4 | 1250.60 / 1 | 5213832 | 257/257 before close; 257/257 after reopen | true | PASS | PASS rejected stale expected revision | PASS injected transaction abort removed staged row | — |
| mentedb | 18.27 | 667.00 | 462.40 | 0.40 / 0.50 | 5.30 / 1 | 1.00 / 1 | 778309 | 257/257 before close; 257/257 after reopen | true | UNSUPPORTED native multi-record transaction | UNSUPPORTED native conditional revision update | UNSUPPORTED native atomic rollback | — |

## Notes and limitations

- **sqlite:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **khive:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **graphqlite:** bounded supersession traversal expected 4 nodes; observed 1
- **graphqlite:** Bulk node and bulk edge import are separate transactions; adapter-managed FTS/head updates use a separate transaction.
- **graphqlite:** pre-cutover census: records=257, edges=255, search_rows=257, heads=65
- **mentedb:** search expected 4 family-1 revision hits; observed 1
- **mentedb:** bounded supersession traversal expected 4 nodes; observed 1
- **mentedb:** MenteDB's native API has no compare-and-swap or transaction spanning node, edge, and current-head state; kept as an explicit limitation.
- **mentedb:** pre-cutover census: records=257, edges=255, search_rows=257, heads=0
- Synthetic fixed-shape workload; one measured run per engine. Latencies are warm in-process observations, not confidence intervals.
- Khive and GraphQLite use SQLite; MenteDB uses its native file/index/graph persistence. SQLite control and custom adapter schemas are benchmark-owned.
- GraphQLite and SQLite/Khive use equivalent FTS5 side indexes; MenteDB uses its native text retrieval index with embeddings and cognitive inference disabled.
- No app/library/production database, credentials, source documents, or existing Phoenix artifacts were read or written.

**Isolation:** all inputs are generated synthetic records. No Phoenix, Kammi Library, live MenteDB, production database, credentials, source documents, or existing artifact trees were used as benchmark targets.
