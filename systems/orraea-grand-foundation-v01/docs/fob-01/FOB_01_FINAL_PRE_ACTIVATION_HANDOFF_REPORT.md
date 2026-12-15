# KAMMI FRONTIER · FOB-01 Final Pre-Activation Engineering & Track A Handoff Report

**Date:** `2026-11-27`  
**Disposition:** `PRE_ACTIVATION_VERIFIED__READY_FOR_EXPLICIT_OWNER_GO`  
**Parent Record:** `research:kammi-frontier-p4-readiness-exec-v01`  
**Candidate Generation:** `gen-0004-p4-c2` (`%LOCALAPPDATA%\KammiHybridRuntime\fob01-p4`)  
**Confirmatory H1 Status:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`

> [!IMPORTANT]
> All pre-activation Track B engineering verifications (Items `1`, `2`, `3`, `7`, `8`) and Track A pre-freeze clarifications are verified on disk and in isolated execution. Permanent gateway activation (`Step 4`: atomic binary swap and restart of `127.0.0.1:4196` with `--enable-hybrid-runtime-exp`) and connected application checks (`Step 6`: Scientist 1 & Scientist 2 live verification) remain gated on explicit **Owner `GO`**.

---

## 1. Track B Pre-Activation Verification Summary

### Items 1–3 · Fail-Closed Revocations, UTF-8 BOM & Persistence Across Lifecycle

Code hardened in [`policy.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/policy.rs), [`service.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/service.rs), and [`kammi_link_gateway.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-link-v01/crates/kammi-link-mcp/src/bin/kammi_link_gateway.rs); verified by unit tests (`kammi-hybrid-runtime`: `9 passed; 0 failed`; `kammi-link-v01`: `9 passed; 0 failed`) and live isolated gateway execution on port `4199` ([`FOB_01_PRE_ACTIVATION_VERIFICATION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_PRE_ACTIVATION_VERIFICATION_RECEIPT.json)):

| Check | Result | Observed Evidence |
|---|---|---|
| **Startup fail-closed (`8` negative cases)** | **PASS (`8/8`)** | `malformed_json`, `truncated_json`, `empty_bytes` (0B), `empty_object` (`{}`), `wrong_top_level` (`[]`), `unknown_field`, `directory_at_path`, and `acl_inaccessible` (`icacls /deny`) all terminated on startup before binding (`exit_code = 1` verified via stderr capture) |
| **UTF-8 BOM startup & enforcement** | **PASS** | `revocations.json` with UTF-8 BOM (`0xEF 0xBB 0xBF`) revoking `art_6853202905723835`: `status = "OK"`, `redacted_by_policy_count = 6`, `0` leaks |
| **Live corruption after valid cache** | **PASS (Fail-Closed)** | Corrupting `revocations.json` while running (`fallback_fts5 = true` requested) returned `status = "REVOCATION_POLICY_INVALID"`, `hybrid_active = false`, `actual_backend_used = "none"`, `hits = 0`, `fallback_fts5_hits = 0` — cached revocations alone never bypass validation |
| **Restore after corruption** | **PASS** | Restoring valid UTF-8 BOM `revocations.json` restored `status = "OK"`, `redacted_by_policy_count = 6`, `0` leaks without restart |
| **Generation replacement & rollback** | **PASS** | Switching `CURRENT.json` to `gen-0003-b3-revfix-ref` and rolling back to `gen-0004-p4-c2` across restarts preserved `redacted_by_policy_count = 6`, `0` leaks on both generations |

### Item 7 · Latency Decomposition & Empirical RTT Gap Investigation

Measured (`N = 20` warm calls after warmup) against isolated `127.0.0.1:4199` (`gen-0004-p4-c2`, `hybrid_rrf_3way_tq4_rerank64`, `packing_mode = "revised"`), live loopback `127.0.0.1:4196` (`N = 10`), and remote Cloudflare tunnel `https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1` (`N = 5`, FTS5/schema only):

| Path & Client Stack | Internal Engine (`p50`) | MCP Handler (`p50`) | HTTP Loopback / Remote RTT (`p50`) | Delta vs Handler (`p50`) |
|---|---|---|---|---|
| **Isolated `4199` · `library_search_hybrid_exp` · `[HttpClient]` (keep-alive)** | `69.735 ms` | `70.593 ms` | `73.770 ms` | **`+3.177 ms`** (`+0.858 ms` handler) |
| **Isolated `4199` · `library_search_hybrid_exp` · `Invoke-WebRequest` (default)** | `70.798 ms` | `71.748 ms` | `117.392 ms` | **`+45.644 ms`** |
| **Isolated `4199` · `library_search_hybrid_exp` · `Invoke-WebRequest -DisableKeepAlive`** | `70.153 ms` | `70.986 ms` | `118.347 ms` | **`+47.361 ms`** |
| **Isolated `4199` · `tools/list` (`[HttpClient]` vs `IWR`)** | — | — | `1.600 ms` vs `28.198 ms` | `+26.598 ms` IWR client overhead |
| **Isolated `4199` · `board_ping` (`[HttpClient]` vs `IWR`)** | — | — | `2.512 ms` vs `19.724 ms` | `+17.212 ms` IWR client overhead |
| **Live `4196` (pre-activation FTS5) · `tools/list` (`[HttpClient]` vs `IWR`)** | — | — | `1.507 ms` vs `25.262 ms` | `+23.755 ms` IWR client overhead |
| **Live `4196` · `library_search` FTS5 (`[HttpClient]`)** | — | — | `7.609 ms` | — |
| **Remote `https://kammi-link.kittcloudworx.dpdns.org` · `tools/list` / `FTS5` (`[HttpClient]`)** | — | — | `86.943 ms` / `98.540 ms` | `~85–91 ms` remote transit |

**Root Cause of the `~40 ms` P4 RTT Gap:** The Rust gateway and local loopback TCP add `< 4.1 ms` combined above `t_e2e_wall_ms` (`~0.86 ms` JSON/router handler + `~3.18 ms` loopback HTTP socket). The entire `~40–46 ms` discrepancy observed in PowerShell acceptance scripts came from **PowerShell 5.1 `Invoke-WebRequest` (`HttpWebRequest`/cmdlet wrapper) client overhead**, not the Rust gateway or hybrid runtime.

### Item 8 · Append-Only Package 04 Reconciliation

Recorded in [`PACKAGE_04_ERRATUM_01.md`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_ERRATUM_01.md) (`PACKAGE_04_EXECUTION_RECEIPT.json` kept unmodified on disk):
1. **2-Span Lifecycle Match:** `gen-0003-b3-revfix` (`402` docs, `5,163` spans) -> `gen-0004-p4-c2` (`403` docs, `5,182` spans) added `PHOENIX_INGEST_01_REPORT.md` (`19` AST spans), of which `2` separator spans (`"---\n\n"`, `content_sha256: fb9f586e...`) matched an existing `b3` span, yielding `reused_spans = 5,165` and `newly_embedded_spans = 17` (`5,165 + 17 = 5,182`).
2. **Empty `b2_pointer: {}` Placeholder:** Supplied the verbatim `%LOCALAPPDATA%\KammiHybridRuntime\fob01-b2\CURRENT.json` pointer (`gen-0002-b2-binary`, `manifest_sha256: d26087ea776c2a62ee2dbcafb0b84d50209d7dcb4654a73217524f2aa587319a`).

---

## 2. Track A · Pre-Freeze Clarification Binding

Written at [`H1_QUAL_PROTOCOL_V04_CLARIFICATION_01.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V04_CLARIFICATION_01.md):
- Locks **strict conjunctive superiority** (`H1-C1` beats BOTH `B0` and `B3` on BOTH `nDCG@10` AND `WitnessSetComplete@1500tok` via IUT + Holm-Bonferroni `k = 2`) as the sole primary `F1` PASS route.
- Demotes pooled NI strictly to secondary characterization, preserves mandatory `S1` NI protection (`nDCG@10 > -0.020`, `Recall@10 > -0.030`), locks exact statistical tests / CIs / multiplicity / code / model / corpus / scoring bindings, excludes unqualified NLI (`P3_ADJ`), and keeps the `72`-query confirmatory panel **`ON_HOLD_UNCONSUMED_72_QUERY_PACKET`**.

---

## 3. Permanent Endpoint Activation Staging (`Step 4` Ready Upon Owner `GO`)

- **Staged hardened binary:** `D:\cargo-targets\kammi-link-v01-p4\release\kammi-link-gateway.exe` (`sha256: 241418b21f8dd406be3fcb8585db0c678e17bde6d8d762e69570ece59f30a76a`, `13,869,568` bytes)
- **Live permanent endpoint (untouched):** `http://127.0.0.1:4196` (`hybrid_runtime_exp_enabled: false`, `library_indexed_files: 8155`, live binary `sha256: 3282b8c1fcc61b4dda4b32a54a66d6103db7f38bb014243a49f1aa78428191b8`)
- **Live Kammi V3 endpoint:** `http://127.0.0.1:4193` (`status: ok`, `revision: 299`)
