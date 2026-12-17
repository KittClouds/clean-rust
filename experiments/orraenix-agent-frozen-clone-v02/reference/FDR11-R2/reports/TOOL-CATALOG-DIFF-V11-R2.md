# FDR-11 R2 · Tool Catalog & Schema Diff Report

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Evidence:** [TOOL-SCHEMA-PARITY-V11-R2.json](../manifests/TOOL-SCHEMA-PARITY-V11-R2.json), [DESKTOP-AND-MCP-LIVE-PARITY-V11-R2.json](../receipts/DESKTOP-AND-MCP-LIVE-PARITY-V11-R2.json)

---

## 1. Live Workbench vs FDR-11 R2 Surface

| Check | Result |
| --- | --- |
| Live base Workbench tools (`tunnel-equivalent` against `D:\orraenix-workbench-r02\orraenix-workspace.exe`) | `52` |
| Foundry tools added in `workbench_fdr11_rc.py` | `14` |
| Combined FDR-11 R2 MCP catalog (`tools/list`) | **`66`** |
| All `52` live Workbench schemas bit-identical (`all_live_schemas_identical`) | **`true`** |
| Live `verify_pins()` across 21 Workbench/Hall files | **`true`** (untouched) |

## 2. Foundry MCP Wrapper & Host Security Contract (`R2`)

1. `SharedFoundryV11Client` in `workbench-rc/workbench_fdr11_rc.py` strips caller-supplied `"authenticated_principal"`, `"principal"`, and `"auth_token"` before dispatch and authenticates each local TCP connection exclusively from `<tokens_dir>/<role>.token`.
2. On the host (`foundry-host-v11`), `auth_token` binds `session_principal` server-side before tool inspection; mid-session rebind is denied, `__telemetry` and `__shutdown` require `FoundryCapability::AdminControl` (`DesktopOwner` only), and `--stdio` defaults to `FoundryPrincipal::Unknown` unless explicitly launched with `--bind-principal`.
3. `foundry-host-v11` + `workbench_fdr11_rc.py` expose all `14` Foundry MCP tools (`orraenix_codebase_discover`, `orraenix_codebase_status`, `orraenix_codebase_context`, `orraenix_codebase_search`, `orraenix_codebase_peek`, `orraenix_codebase_read`, `orraenix_implementation_lookup`, `orraenix_code_references`, `orraenix_call_graph`, `orraenix_call_graph_path`, `orraenix_code_impact`, `orraenix_code_history`, `orraenix_code_compare`, `orraenix_code_evidence`), plus desktop internal UI tools (`foundry_browse_tree`, `foundry_inspector`, `foundry_graph_projection`, `foundry_maintenance_control`).
