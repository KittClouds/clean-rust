# Kammi V3 Sole-Custody Cutover & Hardening Report (Final)

**Date:** 2026-11-26  
**Final Disposition:** **`V1_RETIRED_FROZEN / V3_SOLE_CUSTODY_ACTIVE / READER_GATEWAY_V3ONLY_HARDENED`**

---

## 1. Executive Summary

The transition from dual V1/V3 custody to **Kammi V3 as the sole authoritative Library and Custody system** is complete and verified live on the workstation:

1. **Kammi V1 (`kammi-ledgerd.exe`, `127.0.0.1:8765`) retired & frozen:** Stopped cleanly (`PID 12560`), port `8765` closed (`0` listeners), pre-freeze journal head pinned cleanly at **`sha256:b384fb2a34a2a968980ac895c7371d144ebb0a728836b57e3e38cc5bc000ee93`** (`BANK-06 v04` seal event; `16,428` journal events, `10,508` artifacts, `1,227` custody facts, `294` seals, `projection_lag: 0`), ACL backup saved to `D:\kammi-preservation\v1-terminal-freeze-v01\live-v01-acl-backup.txt`, and V1 retirement recorded inside V3 as `custody:v1-ledgerd-retired-receipt-v01`.
2. **Kammi V3 (`kammid.exe`, `127.0.0.1:4193`) qualified for sole custody:** Running under non-admin service identity `DESKTOP-N8K3I16\KammiV3Worker` (`PID 17640`) with verified three-way RBAC (`Reader` 11 / `Worker` 17 / `Custody` 18 tools), non-elevated `shuga` host/memory denial (`KAMMI_V3_HOST_DENIAL_PASS`), and **19 active nodes / 23 edges** (`revision: 47`, `consistent: true`, `identity_sha256: 7e67bccf763c22c90ee69c3af3d29561bd3a6e19177ce528a8771d0f8923c338`).
3. **Lane 0a post-Nov-22 closeouts promoted under `Custody`:** All 8 Lane 0a research records (`bank-06-dsa-01-v1-3`, `eng-idx-01`, `osg-03-g9`, `wtns-008-qual-v01-1`, `neon-s02-d3a-v2-d3b-v2`, `phoenix-qps-revc-owner-closeout`, `fas-s12-v02`, `blackbox-theory-canonical-registry-v01`) verified on disk and promoted to `authority_status: "verified"` backed by `custody:lane-0a-workspace-intake-receipt-v01`.
4. **Reader Gateway (`127.0.0.1:4194`) upgraded to V3-only & hardened:** Running `PID 37804` under non-admin `DESKTOP-N8K3I16\KammiV3ReaderGateway` with `v3_only: true` (`v1_reader_configured: false`), `#4` Windows Firewall non-loopback outbound blocks, `#6` bounded concurrency/rate limiting, and `#7` native Rust Win32 Job Object containment (`0025e444...`, **42/42** tests pass, `HOST_IDENTITY_V3ONLY_DENIAL_PASS`).

---

## 2. Live Runtime & Identity Inventory

| Component | Identity / SID | Endpoint & PID | Hardening & Verification Status | Receipt |
|---|---|---|---|---|
| **Kammi V3 Daemon (`kammid.exe`)** | `DESKTOP-N8K3I16\KammiV3Worker` (`S-1-5-21-...-1013`) | `127.0.0.1:4193` (`PID 17640`) | `15cd08a2...`; `Custody`/`Worker`/`Reader` RBAC verified; `8/8` `shuga` file + `OpenProcess` probes denied | [`v3-custody-qualification-receipt-v01.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/custody-cutover-v01/v3-custody-qualification-receipt-v01.json) |
| **Kammi V3 Reader Gateway (`kammi-v3-reader-gateway.exe`)** | `DESKTOP-N8K3I16\KammiV3ReaderGateway` (`S-1-5-21-...-1014`) | `127.0.0.1:4194` (`PID 37804`) | `0025e444...`; `v3_only: true`; `#4` IPv4/IPv6 firewall blocks; `#6` `16` concurrent / `120/min` burst `30`; `#7` Job Object (`ActiveProcessLimit=1`, `256 MiB`); `9/9` `shuga` probes denied | [`v3only-cutover-receipt-v11.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-reader-gateway/host-identity/v3only-cutover-receipt-v11.json) |
| **Kammi V1 Ledger (`kammi-ledgerd.exe`)** | Retired (`S-1-5-18`) | Port `8765` **Closed** (`0` listeners) | Pre-freeze snapshot at `BANK-06 v04` `sha256:b384fb2a...` / `ed21d9ea...`; `live-v01` (`2,394` files) preserved with ACL backup | [`v1-terminal-freeze-receipt-v01.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/custody-cutover-v01/v1-terminal-freeze-receipt-v01.json) |

---

## 3. Kammi V3 Graph & Custody State

Live `/health` (`http://127.0.0.1:4193/health`) post-cutover state:

- **`node_count` / `active_node_count`:** `19` (`1` schema count = `8` promoted Lane 0a research nodes + `1` V1 terminal anchor receipt + `7` pain signals + `3` `custody:` governance nodes: `custody:v1-terminal-freeze-grant-v01`, `custody:lane-0a-workspace-intake-receipt-v01`, `custody:v1-ledgerd-retired-receipt-v01`)
- **`edge_count`:** `23` (`0` dangling edges, `0` orphan nodes, `0` contradiction edges, `0` supersession cycles, `consistent: true`)
- **`revision`:** `47`
- **`identity_sha256`:** `7e67bccf763c22c90ee69c3af3d29561bd3a6e19177ce528a8771d0f8923c338`

### Promoted & Preserved Research / Custody Artifacts
- **V1 Terminal Anchor:** `research:v1-custody-terminal-anchor-bank06-v04` (`authority_status: verified`), bound to [`BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/bank-06-lineage-registration-v01/BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json) (`seal_root: sha256:ed21d9ea0e40ea2cdac7d803267e220817d1d93662d573d73a090ebd48dd6adf`, `147` closure members).
- **Lane 0a Closeouts ([`lane-0a-custody-promotion-receipt-v01.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/custody-cutover-v01/lane-0a-custody-promotion-receipt-v01.json)):** All **8** records (`bank-06-dsa-01-v1-3`, `eng-idx-01`, `osg-03-g9`, `wtns-008-qual-v01-1`, `neon-s02-d3a-v2-d3b-v2`, `phoenix-qps-revc-owner-closeout`, `fas-s12-v02`, `blackbox-theory-canonical-registry-v01`) verified on disk and promoted to `authority_status: verified` with their factual scientific dispositions intact.
- **Canonical BBT Registry:** [`blackbox-theory-canonical-registry-v01.json`](file:///c:/code%20land/clean-rust/docs/blackbox-theory-canonical-registry-v01.json) and [`blackbox-theory-canonical-registry-v01.md`](file:///c:/code%20land/clean-rust/docs/blackbox-theory-canonical-registry-v01.md) commit `BBT-G9-01..05` verbatim and explicitly record that `BBT-1..9` have zero full definitions committed on disk.
- **FAS-S12 v02:** Verified sealed on `D:` (`51` entries, `798,131,146` bytes, root `ea753bd876981aeba199d15e621aa140928af685e9c3080eac13dbf78801182c`) via [`FAS-S12-V02-EXTERNAL-RECEIPT-BINDING-v01.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/lane-0a-v3-registration-v01/FAS-S12-V02-EXTERNAL-RECEIPT-BINDING-v01.json).

---

## 4. Reader Gateway Hardening & Test Verification

Build receipt [`BUILD-RECEIPT-v04.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-reader-gateway/docs/BUILD-RECEIPT-v04.json) (`0025e444a8d59a20a27c45af27e6f2280600fe1491ad9d5d164d696652d4a599`):
- **Tests:** **42/42** passed (`24` unit + `17` [`hostile_boundary.rs`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-reader-gateway/tests/hostile_boundary.rs) + `1` [`job_containment.rs`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-reader-gateway/tests/job_containment.rs)), `cargo clippy --all-targets -- -D warnings` `0` warnings.
- **Live V3-only Integration ([`v3only-cutover-receipt-v11.json`](file:///c:/code%20land/clean-rust/program-infrastructure/kammi-v3-reader-gateway/host-identity/v3only-cutover-receipt-v11.json)):** `unauthenticated_401: true`, `tools_count: 10`, `search_bank06_hits: 2`, `custody_namespace_blocked: true` (`custody:` denied over live `127.0.0.1:4193`).
- **Host Isolation (`kammi-v3-reader-gateway-owner-denial-v11.json`):** `HOST_IDENTITY_V3ONLY_DENIAL_PASS` (`9/9` `ACCESS_DENIED` across installed binary, config, `v3-reader-token.txt`, `client-v3only-operator.secret`, `reader-audit-v3only.jsonl`, `PROCESS_VM_READ`, `PROCESS_VM_WRITE`, `PROCESS_VM_OPERATION`, `PROCESS_TERMINATE`).
- **Firewall Rules:** `KammiV3ReaderGateway-V3Only-IPv4-NonLoopback-Outbound-Block` and `KammiV3ReaderGateway-V3Only-IPv6-NonLoopback-Outbound-Block` both `Enabled=True`, `Direction=Outbound`, `Action=Block`.

---

## 5. Recorded Operational Caveats & Remaining External Gates

- **V1 `live-v01` Deep-Leaf ACLs:** During `Freeze-KammiV1Custody-v01.ps1`, `icacls` locked top-level/admin-owned paths while reporting `Access is denied` on already-`SYSTEM`-protected content-addressed files under `live-v01\store\objects\sha256\` and `live-v01\store\projection\`. Those `SYSTEM`-owned leaf files remain inaccessible to non-elevated users and inert with `kammi-ledgerd.exe` stopped (`8765` closed).
- **V3 Raw-Blob Storage Scope:** V3 (`kammid` on `D:\kammi-v3-data`) stores structured graph metadata, WAL/CSR links, pain signals, and immutable `evidence_sha256` bindings rather than raw file blobs. Frozen binary/ZIP archives remain preserved under `D:\kammi-preservation\` and read-only `C:\ProgramData\Kammi-Library-Custody-v03\live-v01`.
- **External Ingress Not Exposed:** The Reader Gateway remains strictly bound to `127.0.0.1:4194` with no public tunnel, OAuth server, or external ChatGPT/Gemini connector exposed; remote ingress and external provider governance remain separate future stages if external access is later desired.
