# Kammi V3 | Phase 1.5 Operational Qualification Report v01

**Date:** November 23, 2026  
**Disposition:** `PHASE_1_5_QUALIFIED_AND_FROZEN`  
**Qualification Package:** `program-infrastructure/kammi-v3-qualification-v01` (`v0.1.0`)  
**Frozen Phase 1 Daemon Manifest SHA-256:** `e2f88c02164dc1a67f8421c489d00ff6d6be8ba852efa8414f04e6b1ad97b943`

---

## 1. Executive Summary

- **Qualification Matrix:** **28/28 PASS** (`QA-01..08`, `QB-01..06`, `QC-01..07`, `QD-01..07`)
- **Failure-Injection Campaigns:** **10/10 PASS** (`FI-01..10`)
- **MCP Interoperability Profiles:** **3/3 PASS** (`antigravity-codex-stdio-client`, `claude-code-streamable-http-client`, `mcp-2024-11-05-compat-client`)
- **Scope & Freezing:**
  - `program-infrastructure/kammi-v2/` (Kammi V2.5) and `phoenix-native/` have **0 modified tracked files**.
  - Zero heavy embedding models introduced (`Vec::new()` embeddings; `EmbeddingProvider` trait remains uninstantiated).
  - Phoenix Native bridge operates strictly **read-only** (`phoenix.agent-control/v1` named-pipe consumer).
  - The qualified Phase 1 standalone daemon (`kammid.exe` + `kammi-mcp.exe`) is cryptographically frozen under `phase1-frozen-daemon-manifest-v01.json`.

---

## 2. Qualification Test Matrix (28/28 PASS)

| ID | Priority | Verification Target | Observed Outcome | Latency | Status |
|---|---|---|---|---:|---|
| `QA-01` | A | MCP protocol version negotiation (`2025-03-26`, `2024-11-05`, reject `1999-01-01`) | Negotiated `2025-03-26` & `2024-11-05`; rejected `1999-01-01` with `-32602` | 27 ms | **PASS** |
| `QA-02` | A | `initialize` / `notifications/initialized` / `ping` lifecycle | HTTP returned `202 Accepted` (empty body); stdio produced no spurious stdout reply | 27 ms | **PASS** |
| `QA-03` | A | Role-filtered tool discovery (`tools/list`) & resource discovery (`resources/list`, `resources/read`) | Discovered `11` (`reader`), `14` (`reviewer`), `17` (`worker`), `18` (`custody`) tools; `3` resources; unknown URI rejected with `-32002` | 6 ms | **PASS** |
| `QA-04` | A | `GET /mcp` vs `POST /mcp` & `GET /health` behavior | `GET /mcp` returned HTTP `405 Method Not Allowed` (`Allow: POST`, `-32600`); `GET /health` returned `200 OK` | 1 ms | **PASS** |
| `QA-05` | A | Malformed JSON-RPC 2.0 handling | Broken JSON -> `-32700`; `"jsonrpc":"1.0"` & missing `"method"` -> `-32600`; unknown method -> `-32601` | 3 ms | **PASS** |
| `QA-06` | A | Localhost-only binding enforcement | `kammid.exe --bind 0.0.0.0:4193` and `192.168.1.50:4193` exited non-zero pre-bind | 25 ms | **PASS** |
| `QA-07` | A | `Host` and `Origin` header validation (DNS rebinding & CORS) | External `Host`, external `Origin`, and `Origin: null` rejected with HTTP `403 Forbidden` (`-32004`) | 1 ms | **PASS** |
| `QA-08` | A | Unauthenticated access, invalid tokens, role escalation, hidden-tool invocation | Missing/forged Bearer tokens -> HTTP `401` (`-32001`); `reader` write & `worker`/`reviewer` calling hidden `custody_promote_claim` -> `-32003` | 4 ms | **PASS** |
| `QB-01` | B | 8 simultaneous MCP clients (4 `kammi-mcp.exe` stdio + 4 HTTP) sharing one `kammid.exe` | 160 concurrent node upserts + 19 edge links completed with 0 lock contention or lost writes | 355 ms | **PASS** |
| `QB-02` | B | Single-writer exclusive `LOCK` enforcement | Second concurrent `KammiGraphStore::open` rejected while `kammid.exe` held `<data_dir>/storage/LOCK` | 2 ms | **PASS** |
| `QB-03` | B | Abrupt process kill (`TerminateProcess`) during uncheckpointed state + restart recovery | 160/160 nodes and 19/19 edges recovered via WAL + `edges.jsonl` replay | 546 ms | **PASS** |
| `QB-04` | B | Torn `edges.jsonl` tail & orphan graph node crash reconciliation | Torn final JSON line dropped; orphan graph node pruned (`orphan_graph_nodes = 0`, `dangling_edges = 0`) | 40 ms | **PASS** |
| `QB-05` | B | Interrupted checkpoint recovery (`storage/records_map.bin` corruption) | `StorageEngine` fell back to 512-byte extent-chain scan and rebuilt locator table (160/160 records) | 32 ms | **PASS** |
| `QB-06` | B | Persisted graph `identity_sha256` equality across crash & recovery stages | Pre-fault and post-recovery `identity_sha256` matched bit-for-bit (`9f64c94150c31a98...`) | 32 ms | **PASS** |
| `QC-01` | C | Namespace isolation (`research`, `agent`, `phoenix`, `custody`) by `PrincipalRole` | `worker` blocked from `custody:*` & direct `phoenix:*`; `reviewer` restricted to `Receipt`/`Note` | 3 ms | **PASS** |
| `QC-02` | C | Cross-namespace edge permission enforcement | Blocked cross-namespace `Supersedes`, `worker` edges originating from `custody:*`/`phoenix:*`, and `Contradicts` into `custody:*` | 7 ms | **PASS** |
| `QC-03` | C | Evidence-hash validation, immutability binding, & `VerifiedBy` target verification | Rejected non-64-hex hashes, in-place mutation of bound `evidence_sha256` (`EvidenceHashMismatch`), and `VerifiedBy` to unhashed nodes | <1 ms | **PASS** |
| `QC-04` | C | Supersession cycle detection & rejection | Rejected 1-node (`A->A`), 2-node (`A->B->A`), and 3-node (`A->B->C->A`) cycles via `graph_supersede` & `graph_link` (`supersession_cycles = 0`) | 10 ms | **PASS** |
| `QC-05` | C | Contradiction & supersession edges treated as graph records, not automatic authority | `Supersedes` and `Contradicts` recorded without elevating challenger or downgrading `Governing` target | 5 ms | **PASS** |
| `QC-06` | C | Unauthorized promotion & `Governing` claim dethroning prevention | Blocked direct `worker` promotion, `metadata` authority smuggling, and unilateral `worker` supersession of `Governing` node | 5 ms | **PASS** |
| `QC-07` | C | Authorized `Custody` promotion with bound `evidence_sha256` & supporting `Receipt` | `Custody` promoted `research:claim-v3` to `governing` linked `VerifiedBy` `research:blind-review-receipt-v01` | 5 ms | **PASS** |
| `QD-01` | D | Offline standalone operation (unconfigured & missing descriptor) | Reported `online: false, read_only_mode: true` cleanly | 3 ms | **PASS** |
| `QD-02` | D | Phoenix descriptor validation (schema, local pipe prefix, instance ID, live PID) | Rejected `v0` schema, remote UNC pipe, and dead PID `u32::MAX` (`StaleDescriptor`) without deleting file | 1 ms | **PASS** |
| `QD-03` | D | Malformed workspace path rejection | Rejected empty path, `..` traversal, remote UNC path, and illegal chars in library and `kammid.exe` CLI | 13 ms | **PASS** |
| `QD-04` | D | Rejection of Phoenix mutation commands & shell injection | Rejected 11/11 mutation (`block insert`, `note delete`, `workspace write`, etc.) and shell-operator payloads pre-pipe | <1 ms | **PASS** |
| `QD-05` | D | Strict adherence to Phoenix `PhxCommandV1` grammar | Rejected 13/13 malformed flag, bound (`--limit 0`, `--limit 257`), range (`--from 10 --to 5`), and quote vectors | <1 ms | **PASS** |
| `QD-06` | D | Live Windows named-pipe round-trip & stale revision rejection | Accepted `(5, 10)`; rejected regressed `workspace_revision=8` and sub-floor `12 < 20` with `StaleRevision` | 10 ms | **PASS** |
| `QD-07` | D | Preservation of Phoenix Native & frozen Kammi V2.5 | `git diff --name-only -- phoenix-native program-infrastructure/kammi-v2` confirmed 0 modified tracked files | 59 ms | **PASS** |

---

## 3. Failure-Injection Summary (10/10 PASS)

| ID | Priority | Injected Fault | Observed Recovery / Rejection | Pre / Post `identity_sha256` |
|---|---|---|---|---|
| `FI-01` | B | `TerminateProcess` hard kill on live `kammid.exe` after 160 concurrent node writes & 19 edge writes without `checkpoint()` | Reopened cleanly; WAL + `edges.jsonl` replayed 160/160 nodes and 19/19 edges | `9f64c94150c31a98...` == `9f64c94150c31a98...` |
| `FI-02` | B | Appended orphan `AddNode` UUID + torn mid-write JSON tail to `graph/edges.jsonl` | Torn final line dropped; orphan graph node pruned against storage WAL (`orphan_graph_nodes = 0`) | `9f64c94150c31a98...` == `9f64c94150c31a98...` |
| `FI-03` | B | Corrupted `storage/records_map.bin` locator snapshot to simulate mid-checkpoint crash | `StorageEngine` scanned 512-byte extent chain in `memories.rec` and rebuilt locator table with 0 data loss | `9f64c94150c31a98...` == `9f64c94150c31a98...` |
| `FI-04` | C | In-place mutation of bound `evidence_sha256` on `research:claim-v1` + `VerifiedBy` link to unhashed `Note` | Rejected with `EvidenceHashMismatch` and `AuthorityViolation`; graph state unchanged | `9b52d4159d3e5e2d...` == `9b52d4159d3e5e2d...` |
| `FI-05` | C | Injected 1-node, 2-node, and 3-node transitive supersession cycles via `graph_supersede` and `graph_link` | All 4 cycle injections rejected with `SupersessionCycle`; `supersession_cycles = 0` | `7689021cf9299c98...` == `7689021cf9299c98...` |
| `FI-06` | C | `Worker` attempted direct `Verified` upsert, `metadata` authority smuggling, `promote_claim_authority`, and superseding a `Governing` node | All 4 escalations denied; `Contradicts` edge recorded without altering `Governing` status | `4d1b08316f4b0e8b...` (verified consistent) |
| `FI-07` | D | Injected `.agent-control-v1.json` descriptors with `v0` schema, remote UNC pipe name, and dead PID `u32::MAX` | Rejected with `IncompatibleSchema`, `InvalidDescriptor`, and `StaleDescriptor`; file left untouched | N/A (transport boundary) |
| `FI-08` | D | Passed `..\escape\workspace.json`, remote UNC path, and illegal characters to bridge & `kammid.exe` | Rejected with `MalformedWorkspacePath`; `kammid.exe` exited non-zero pre-open | N/A (transport boundary) |
| `FI-09` | D | Injected 11 Phoenix mutation commands (`phx block insert`, etc.) and shell operators (`|`, `;`, `&`, `<`, `>`) | 11/11 rejected with `ReadOnlyViolation` before opening Windows named pipe | N/A (transport boundary) |
| `FI-10` | D | Live Windows named-pipe mock Phoenix host returned regressed `workspace_revision` (`10 -> 8`) and sub-floor revision (`12 < 20`) | Both rejected with `PhoenixBridgeError::StaleRevision` | N/A (transport boundary) |

---

## 4. Frozen Phase 1 Daemon Manifest (`phase1-frozen-daemon-manifest-v01.json`)

- **Manifest SHA-256:** `e2f88c02164dc1a67f8421c489d00ff6d6be8ba852efa8414f04e6b1ad97b943`
- **Qualified Binaries:**
  - `program-infrastructure/kammi-v3/target/release/kammid.exe` (`2,798,592` bytes, SHA-256 `15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554`)
  - `program-infrastructure/kammi-v3/target/release/kammi-mcp.exe` (`710,144` bytes, SHA-256 `1419d445f1d79e60235bebc02e2557853dccf01c9b9a47a6e155e7dddfd721dd`)
- **Sealed Receipts:**
  - `program-infrastructure/kammi-v3-qualification-v01/receipts/qualification-matrix-receipt-v01.json`
  - `program-infrastructure/kammi-v3-qualification-v01/receipts/mcp-interoperability-receipt-v01.json` (SHA-256 `b2fd0125786ab4d04786b707c04ac6c22d83028e5b95b5567d9c115eefbfcb56`)
  - `program-infrastructure/kammi-v3-qualification-v01/receipts/failure-injection-receipt-v01.json` (SHA-256 `1c21b109f9c30b6ffdd2cca5d7eecda9ee1f6237e610d0d6925931cefa9ef7da`)
  - `program-infrastructure/kammi-v3-qualification-v01/receipts/phase1-frozen-daemon-manifest-v01.json` (SHA-256 `e2f88c02164dc1a67f8421c489d00ff6d6be8ba852efa8414f04e6b1ad97b943`)
