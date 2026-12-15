# ORRÆNIX Consolidation — Route, MCP Surface, Auth & Responsibility Census (V01)

- **Commission:** `OWNER-GO-ORRAENIX-CONSOLIDATION-ABC-V01` (Phase A · A3)
- **Date:** 2026-12-12
- **Deployed Incumbent Binary:** `kammi-link-gateway-live-bd9ee4b6242a.exe` (SHA-256 `bd9ee4b6242a317eda86555153f1561dab59046e7de5a64d4166b4b8389452a1`)
- **Workspace Source Audited:** `program-infrastructure/kammi-link-v01` + `program-infrastructure/kammi-hybrid-runtime`
- **Unified ORRÆNIX Reference:** `D:\orraenix-workbench-r02` (`orraenix-workspace.exe`, 36 exposed Workbench MCP operations under `orraenix.workspace/v1`)

> [!IMPORTANT]
> Binary string inspection of the deployed incumbent (`bd9ee4b6242a`) shows that `/mcp/orraenix/v1` (`orraenix_worker` / `orraenix_gemini_bridge.rs`) is present in the dirty local working tree (`kammi-link-mcp/src/lib.rs`) but **NOT** compiled into `bd9ee4b6242a`. Similarly, `bd9ee4b6242a` carries `/mcp/library/v1`, `/mcp/notebook/v1`, `/mcp/foxglove/v1`, `/mcp/v1`, `/mcp/pager/v1`, OAuth 2.1 + DCR, and `library_search_hybrid_exp`.

---

## 1. HTTP Route Inventory & Access Policy

| Route | Methods | Auth / Scope | Host / Network Boundary | Consumers | ORRÆNIX Equivalent | Classification |
|---|---|---|---|---|---|---|
| `/health` | GET | Unauthenticated (path-free) | Loopback + `allowed_hosts` | Tunnel health, local ops, monitoring | `tunnel-client` `/health` (port 50710) | **DUPLICATED** (distinct daemon) |
| `/.well-known/oauth-protected-resource` (+ `/mcp/v1`, `/mcp/library/v1`, `/mcp/notebook/v1`, `/mcp/foxglove/v1`, `/mcp/pager/v1`, `/mcp/orraenix/v1`*) | GET | Public OAuth metadata | Loopback + `allowed_hosts` | ChatGPT / Gemini remote MCP OAuth clients | OpenAI Tunnel OAuth / Gemini bridge | **UNIQUE** (for Cloudflare public origin) |
| `/.well-known/oauth-authorization-server`, `/.well-known/openid-configuration` | GET | Public OAuth metadata | Loopback + `allowed_hosts` | OAuth 2.1 PKCE + DCR clients | None in `orraenix-workspace.exe` | **UNIQUE** |
| `/oauth/register`, `/oauth/authorize`, `/oauth/token`, `/oauth/revoke` | GET/POST | Owner PIN on `/authorize` POST; PKCE + client auth on `/token` | Loopback + `allowed_hosts` | Remote ChatGPT/Claude/Gemini MCP connectors | None in `orraenix-workspace.exe` | **UNIQUE** |
| `/mcp/v1` (`McpSurface::Full`) | POST/GET/DELETE | Bearer (`board:read`, `board:write`) | Loopback + `allowed_hosts` | Legacy L0 board + full surface | Partial (`orraenix_*`) | **DUPLICATED** (partial) |
| `/mcp/library/v1` (`McpSurface::LibraryOnly`) | POST/GET/DELETE | Bearer (`board:read`) | Loopback + `allowed_hosts` | Local/remote read-only Library search + hybrid FOB-01 | `orraenix_archive_search`, `orraenix_record_*`, `orraenix_source_read` (missing 3-way TQ4+WILD02 hybrid!) | **DUPLICATED** (lexical/read) / **UNIQUE** (`library_search_hybrid_exp`) |
| `/mcp/notebook/v1` (`McpSurface::Notebook`) | POST/GET/DELETE | Bearer (`board:read`, `board:write`, `notebook:read`, `notebook:write`) | Loopback + `allowed_hosts` | Legacy Scientist Notebook + Library + Lab Board | `orraenix_document_*`, `orraenix_working_observation`, `orraenix_archive_search` | **DUPLICATED** |
| `/mcp/foxglove/v1` (`McpSurface::Foxglove`) | POST/GET/DELETE | Bearer (`foxglove:read`, `foxglove:write`) | Loopback + `allowed_hosts` | Legacy Foxglove creative continuity | `orraenix_foxglove_perspective` + `foxglove` domain | **DUPLICATED** |
| `/mcp/pager/v1` (`McpSurface::Pager`) | POST/GET/DELETE | Bearer (`pager:request`, `pager:read`, `pager:cancel`) | Loopback + `allowed_hosts` | Scientist async pager queue | None in `orraenix-workspace.exe` | **UNIQUE** |
| `/mcp/orraenix/v1` (`McpSurface::Orraenix`, *workspace-only, not in `bd9ee4b6242a`*) | POST/GET/DELETE | Bearer (`agent_id == "orraenix_gemini"`, `orraenix:read`, `notebook:write` for writes) | Loopback + `allowed_hosts` | Gemini pilot (`orraenix_gemini_bridge`) | Direct bridge to `orraenix-workspace.exe` | **DUPLICATED** (adapter) |
| `/api/v1/l0/whoami`, `/api/v1/l0/messages` | GET/POST | Bearer (`board:read` / `board:write`) | Loopback + `allowed_hosts` | L0 REST scripts | None | **UNUSED** (verify before retirement) |
| `/api/v1/pager/worker/{claim,heartbeat,complete,cancelled,fail}` | POST | Worker bearer token | Loopback + `allowed_hosts` | `kammi-pager-worker` | None | **UNIQUE** |
| `/admin/kill-switch`, `/admin/audit`, `/admin/revoke`, `/admin/library/reindex` | GET/POST | Owner PIN / admin auth | **Loopback-only, no proxy headers** | Local operator scripts | None | **UNIQUE** |
| `/admin/library/live/{status,reconcile,refresh-hybrid,pause,watcher,notify,freshness/:id}` | GET/POST | Bearer `SCOPE_LIBRARY_ADMIN` + `conn_local_library_admin` | **Loopback-only, no proxy headers** | Local operator & live library admin | None | **UNIQUE** |

---

## 2. MCP Tool Inventory & ORRÆNIX Overlap Mapping

| Tool | Exposed Surfaces | Auth / Policy Guard | ORRÆNIX Equivalent | Classification | Notes |
|---|---|---|---|---|---|
| `connector_whoami` | Full, Library, Notebook, Foxglove, Pager | Valid bearer token | `orraenix_workspace_discover` | **DUPLICATED** | Distinct identity schema (`connection_id` vs Workbench profile) |
| `board_ping` | Full, Library, Notebook, Foxglove | Valid bearer token | `ping` JSON-RPC | **DUPLICATED** | Trivial liveness check |
| `board_post_test_message`, `board_read_test_messages` | Full | `board:write` / `board:read` | None | **UNUSED** | L0 smoke-test primitives |
| `library_search` | Full, Library, Notebook | `board:read` + `AccessPolicy` + `RevocationList` | `orraenix_archive_search` (`domain: library`) | **DUPLICATED** | Requires Phase C replay (SQLite FTS5 vs ORRÆA cooperative recall) |
| `library_search_hybrid_exp` | Full, Library, Notebook | `board:read` + fail-closed `RevocationList` + `AccessPolicy` | None (no 3-way QPS + Gemma300 TQ4 + WILD-02 graph fusion in Workbench) | **UNIQUE** | **Primary resource optimization target** |
| `library_get_record` | Full, Library, Notebook | `board:read` + V3/SQLite read | `orraenix_record_current` / `orraenix_record_inspect` | **DUPLICATED** | Kammi V3 retired (2026-12-12); records migrated to Workbench `library` |
| `library_read_artifact` | Full, Library, Notebook | `board:read` + allowlisted roots + secret/sealed exclusion | `orraenix_source_read` | **DUPLICATED** | Requires Phase C replay on byte ranges & sealed-path denials |
| `library_list_campaigns` | Full, Library, Notebook | `board:read` | `orraenix_records_list` | **DUPLICATED** | Aggregation differs; verify in Phase C |
| `library_find_pain_signals` | Full, Library, Notebook | `board:read` + V3 bridge | `orraenix_research_graph` / `orraenix_archive_search` | **DUPLICATED** | Kammi V3 daemon is disabled (`KammiV3LocalGraphDaemon: Disabled`) |
| `library_trace_lineage` | Full, Library, Notebook | `board:read` + V3 bridge | `orraenix_research_graph` | **DUPLICATED** | Kammi V3 daemon disabled; lineage migrated to Workbench |
| `notebook_write`, `notebook_link`, `notebook_search`, `notebook_read` | Full, Notebook, Foxglove | `notebook:read/write` or `foxglove:read/write` | `orraenix_document_publish`, `orraenix_working_observation`, `orraenix_archive_search`, `orraenix_record_current` | **DUPLICATED** | Legacy SQLite `MansionStores` vs unified `orraenix.sqlite` |
| `temporal_write`, `temporal_query`, `domain_project` | Full, Notebook, Foxglove | Domain read/write scope | `orraenix_revision_compare`, `orraenix_foxglove_perspective`, `orraenix_project_orientation` | **DUPLICATED** | Semantically richer in ORRÆNIX; replay in Phase C |
| `lab_board` | Full, Notebook (explicitly denied on Foxglove) | `notebook:read/write` | None directly (excluded `agent_message`) | **UNIQUE** | Multi-agent thread board |
| `pager_request`, `pager_read`, `pager_query`, `pager_cancel` | Full, Pager | `pager:request/read/cancel` + `SourceScopeRegistry` | None | **UNIQUE** | Async investigation dispatch |

---

## 3. Background Tasks, Watchers, Schedulers & Recovery Paths

| Subsystem | Location | Trigger / Cadence | State & Storage | Classification |
|---|---|---|---|---|
| **Native FS Watcher (`WatchSet`)** | `kammi-live-library/src/watcher.rs` | OS ReadDirectoryChangesW on `docs`, `experiments`, `preservation` + Phoenix vaults | In-memory channel (`65,536`) -> `live_library.sqlite` | **UNIQUE** |
| **Lexical Debounced Processor (`processor_loop`)** | `kammi-live-library/src/lib.rs` | `2 s` debounce, `30 s` max coalesce, `256` paths/batch | `library_index.sqlite` (SQLite + FTS5) | **UNIQUE** |
| **Periodic Reconciliation (`run_reconcile`)** | `kammi-live-library/src/lib.rs` | Startup + every `15 min` + admin trigger | Full incremental walk of allowlisted roots | **UNIQUE** |
| **Batched Hybrid Refresh (`hybrid_loop`)** | `kammi-live-library/src/lib.rs` + `kammi-hybrid-runtime/src/live_refresh.rs` | `60 s` batch interval when `hybrid_dirty_since_ms` set (kept fixed per commission) | `fob01-operational/generations/live-*` + `CURRENT.json` / `PREVIOUS.json` / `LIVE_STATE.json` | **UNIQUE** |
| **Idle Embedder Release (`release_idle_embedder`)** | `kammi-live-library/src/lib.rs:1015` -> `kammi-hybrid-runtime/src/service.rs:275` | `600 s` after `last_build_finished_ms` | **DEFECTIVE IN INCUMBENT**: returns `false` whenever serving `engine` is loaded (`UNLOAD-REFUSAL-FINDING-V01`) | **UNIQUE** (B2 fix target) |
| **Kammi V3 Poller (`v3_loop`)** | `kammi-live-library/src/lib.rs:1202` | Every `15 s` against `127.0.0.1:4193/mcp` | `live_library.sqlite` (`v3_last_revision`) | **UNUSED** (`KammiV3LocalGraphDaemon` is Disabled / retired 2026-12-12) |
| **Generation Rollback (`rollback_to_previous`)** | `kammi-hybrid-runtime/src/generation.rs:825` | Manual/recovery invocation | Verifies `PREVIOUS.json` manifest SHA-256 + generation integrity before swapping `CURRENT.json` | **UNIQUE** |
| **Stale Staging Cleanup & Prune** | `generation.rs:343`, `live_refresh.rs:175` | Before each refresh + post-publish (`keep = 3` + `CURRENT` + `PREVIOUS`) | Removes `.staging` dirs and superseded `live-*` generations only | **UNIQUE** |
| **Scheduled Tasks on Host** | Windows Task Scheduler | Persistent | `KammiLinkGatewayV01` (Running), `KammiCloudflareTunnelV01` (Running), `KammiV3LocalGraphDaemon` (Disabled), `KammiLibraryMonitor` (Disabled) | Operational host boundary (untouched in isolated lab) |
