# SUBSTRATE-00 · The Economics of Persistence

**Completed:** 2026-12-04  
**Run:** `substrate00-1796376105`  
**Status:** Bounded synthetic development probe; not product qualification  
**Scope:** Khive DB + Khive Storage, MenteDB, GraphQLite, and a benchmark-owned SQLite control.

## Executive result

This probe shows that Khive can host a narrow application-owned persistence layer and a small in-process JSON-RPC/MCP-shaped operation without adopting its larger agent workflow. The probe does **not** show that Khive is a faster or smaller storage substrate than a direct SQLite schema: for this workload, the custom SQLite control was smaller and materially faster on warm lookup, ingestion, FTS search, and bounded traversal.

The working default for the design principle “maximum computational capability with minimum permanent machinery” is therefore **SQLite plus a deliberately small application schema**, subject to a later workload-specific review. Keep Khive as a serious integration candidate if its storage contract, managed SQLite access, or custom-operation ergonomics materially reduce Phoenix implementation burden. GraphQLite stays in the comparison for graph/query expressivity and very fast initial bulk load, but its re-import and traversal measurements were poor in this particular adapter. MenteDB gives exceptionally fast warm in-memory reads, while its native API did not provide the multi-record compare-and-swap and rollback contract this probe required.

This is a one-run decision aid, not a general ranking. Khive and GraphQLite both use SQLite underneath; the control and adapters use benchmark-owned schemas. The results do not establish comparative performance for Phoenix's production graph, library, or document workloads.

## Workload and method

The run generated a deterministic dataset: 64 synthetic families, 257 source records (including two distinct records with identical content), 255 typed dependency edges, and 138,972 UTF-8 payload bytes. Text included CRLF, multibyte names and symbols, and unique search terms. Dataset seed: `20261204`; combined payload SHA-256: `5dfc5d9b9b585a7b8df3c2d2f67209e5dcfa40ad58a2c36a0a12f11800babff8`.

Each engine received the same record/edge inputs and was measured for open, initial ingest, repeated ingest, exact ID lookup, a 4-hit search query, three-hop directed supersession traversal, revision cutover, stale-write rejection, rollback, close/reopen and copied-backup restoration. Lookup used 514 warm reads; search and traversal used 21 repetitions; Khive's `tools/call`-style retrieval used 51 repetitions after `initialize` and `tools/list`. Timings are one run's warm in-process observations, not confidence intervals. The Khive probe measured an in-process JSON-RPC envelope, not an external MCP server, transport, authentication, or network round trip.

## Results

| Engine | Open ms | Ingest ms | Reingest ms | ID lookup p50 / p95 µs | Search p50 µs / hits | 3-hop p50 µs / nodes | Persistent bytes* | Exact recovery | Transaction probe |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| SQLite control | 24.39 | 17.62 | 25.27 | 6.50 / 6.70 | 81.50 / 4 | 30.30 / 4 | 581,632 | 257/257 before and after reopen | CAS, stale rejection, rollback pass |
| Khive | 44.90 | 72.12 | 79.29 | 76.40 / 120.90 | 179.70 / 4 | 137.90 / 4 | 1,619,144 | 257/257 before and after reopen | CAS, stale rejection, rollback pass |
| GraphQLite | 137.19 | 14.54 | 4,726.57 | 233.20 / 365.90 | 162.90 / 4 | 1,046.00 / 4 | 5,213,832 | 257/257 before and after reopen | CAS, stale rejection, rollback pass |
| MenteDB | 22.57 | 674.78 | 447.27 | 0.40 / 0.40 | 613.30 / 4 | 2.20 / 4 | 778,309 | 257/257 before and after reopen | Native multi-record CAS/rollback unsupported |

\* SQLite, Khive and GraphQLite sizes count the database and WAL files; MenteDB counts its store directory. Khive's volume-lock directory and benchmark output/backup copies are excluded. This is a workload-store footprint, not total installed dependency size or full application footprint.

### What the measurements say

- **SQLite is the simplest strong reference.** It round-tripped every byte, retained both identical-content observations as distinct records, made re-import idempotent, rejected the stale revision, rolled back an injected failure, and restored from a copied backup. It was fastest among the disk-backed SQL lanes on the measured direct ID, FTS, and traversal operations, with the smallest counted store. This is an encouraging baseline for persistence without a graph runtime.
- **Khive's narrow-operation hypothesis works.** Khive Storage's `SqlAccess` supported app-owned artifact, edge, head and FTS tables. A small application-defined `artifact_get` operation completed the in-process MCP-style request path at 97.2 µs p50, compared with 76.4 µs p50 for the direct Khive lookup path. The run also exercised `initialize` and `tools/list`. The custom operation is technically viable; however, Khive was about 10× slower than the SQLite control on warm ID lookup and used about 2.8× its counted persistent bytes. The marginal operation time is not isolated from dispatch or response handling.
- **GraphQLite's bulk ingest is a genuine strength in this slice.** Initial ingest was 14.54 ms, the fastest measured. But the adapter's repeated upsert took 4.73 s, and the three-hop traversal took 1.05 ms. Its graph API and the adapter's atomicity boundaries matter: bulk node import, bulk edge import and the adapter's FTS/head transaction were separate transactions. The result argues for measuring its expressive query benefit against application needs before adopting it as permanent machinery.
- **MenteDB's warm speed is not apples-to-apples evidence of a faster durable lookup.** Its ID map and adjacency were read in-process from the loaded store; its lookup and traversal p50 were 0.4 and 2.2 µs. The comparable persistence obligations it lacked are decisive for an evolving evidence store: the native API did not offer the tested multi-record conditional update or atomic rollback. Its paginated all-history substring search returned all 4 expected records in 613.3 µs; its native BM25/hybrid search returned 1 because superseded revisions are hidden. Search semantics differ, so the native 5.2 µs result is reported separately and not used as a matched-recall win.

No per-engine resident-memory measurement was captured. Startup and write figures include the adapters' setup work. They are not calibrated across multiple process launches or repeated trials.

## Integrity findings

All four stores recovered 257/257 exact payloads after reopen and copied-backup restore. Repeated import preserved record/edge/index counts, and two IDs with identical content stayed distinct. SQLite, Khive and GraphQLite passed the synthetic cutover, stale expected-revision rejection and injected rollback checks, including the post-reopen state check. MenteDB's exact data persistence passed; its unsupported native transaction operations were not counted as integrity passes.

The test did **not** perform forced process termination or power-loss injection, concurrent-writer races, authorization-boundary checks, external MCP transport, credential use, or real-source ingestion. Backup verification used a copied closed-store directory, not a production backup/restore service.

## Recommendation

1. Keep the measured direct SQLite schema as the low-machinery reference implementation.
2. Prototype Khive only where its backend contract or custom operation surface removes real integration work. Use narrowly scoped application-owned tools; do not infer that Khive's agent platform is required.
3. Keep GraphQLite for a focused follow-up only if representative Phoenix queries require its graph query model; the present micrograph did not repay its re-upsert/traversal costs.
4. Do not use MenteDB as the sole authoritative revision store unless an explicit deterministic transaction layer is added and independently tested. Its read-speed advantage here comes with different memory, search and update semantics.

Before selection, rerun a compact paired benchmark on the actual Phoenix data shape and operation mix, with multiple fresh-process repetitions, memory measurement, concurrent writers, interrupted commits, authorization filters, and a matched externally transported MCP request. This report does not authorize connecting any candidate to Phoenix, Library, production data, or credentials.

## Reproduction and evidence

Project: `C:\code land\clean-rust\experiments\substrate-00-economics-of-persistence-20261204`  
Raw final JSON: `runs/substrate00-1796376105/report.json`  
Machine-rendered table: `runs/substrate00-1796376105/REPORT.md`  
Raw JSON SHA-256: `47d3eaff6127292595b5122bb7fbe9bff3a2b061167ef8e15c470c06908c19a6`

Pinned packages are recorded in `Cargo.toml` and `Cargo.lock`. Rust 1.96.0, Windows x86_64, AMD64 Family 25 Model 33 Stepping 2, 16 logical threads. The release build used `opt-level=3`, no LTO, and 16 codegen units. The run completed with the release profile; two Rust unit tests passed. A per-file SHA-256 manifest is included alongside this report.

**Isolation:** only generated synthetic data and fresh experiment-local stores were used as benchmark inputs. No Phoenix, production, QPS, source-document, credential, or live MenteDB data was used. In keeping with the repository's research-run rule, only hashes, paths, sizes, and run metadata for the report and receipts were filed to the Library; no benchmark payloads or database files were uploaded.
