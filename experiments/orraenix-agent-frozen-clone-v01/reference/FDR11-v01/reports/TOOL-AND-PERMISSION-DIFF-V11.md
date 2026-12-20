# ORRÆNIX · The Foundry — Tool Catalog & Permission Diff (FDR-11)

**Campaign:** `orraenix-foundry-fdr11-v01`  
**Receipts:** [LIVE-WORKBENCH-CATALOG-DIFF-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/manifests/LIVE-WORKBENCH-CATALOG-DIFF-V11.json) · [CORRECTNESS-AND-SECURITY-GATES-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/results/CORRECTNESS-AND-SECURITY-GATES-V11.json)

## 1. Live Workbench Catalog Preservation (Zero Regressions, Zero Live Edits)

Read-only introspection of `D:\orraenix-workbench-r02` confirmed two distinct live catalogs:

| Mode | Live Base Tools | Foundry V11 Tools Added | Total Exposed | Tool Name Collisions | Live Pin Integrity |
|---|---:|---:|---:|---:|---|
| `--mode stdio` (`Governed(Workbench)`) | 38 | 14 | **52** | 0 | 100% untouched |
| `--mode tunnel-equivalent` (`Governed(Liber(Runtime))`) | 52 | 14 | **66** | 0 | 100% untouched (`verify_pins()` PASS) |

All `14` tunnel-only Hall/Liber tools (`orraenix_liber_read`, `orraenix_liber_edition`, `orraenix_liber_search`, `orraenix_liber_write`, `orraenix_liber_forum`, `orraenix_liber_review`, `orraenix_liber_inbox`, `orraenix_recall`, `orraenix_numerical_search`, `orraenix_graph_explore`, `orraenix_evidence_collect`, `orraenix_connection_propose`, `orraenix_lexical_lookup`, `orraenix_ner_extract`) and `orraenix_library_register` are preserved intact.

## 2. Pre-Retrieval Permission Matrix & Verified Security Controls

| Control | Enforcement Seam | Verified Result |
|---|---|---|
| Protected paths (`.env`, `secrets/`, `worker.token`, `sealed`, `holdout`, `custody`, `local-owner.json`) | Rejected BEFORE `fs::read` / Tree-sitter parse in `walk_source_files_safe` & `GovernancePolicy::is_protected_path` | **PASS** (`3` fixture secrets excluded pre-open; `0` search/read leaks) |
| Denied / Unknown principal | Blocked at entry of `dispatch_json` across ALL 14 MCP tools | **PASS** (`14/14` tools denied) |
| Server-side principal pinning | `workbench_fdr11_rc.py` strips caller `authenticated_principal`/`principal` args and binds profile identity | **PASS** |
| Pre-scoring lexical & semantic ACLs | Checked inside `GenesisV11::search_authorized`, `ChrysalisV11`, `search_packed_e1_authorized` BEFORE scoring | **PASS** |
| Pre-traversal graph intermediate ACLs | Checked on every seed and outgoing/incoming CSR neighbor BEFORE enqueuing (`A -> Restricted B -> C` reroutes to `A -> Authorized D -> C`) | **PASS** (`safe_bridge` returned; `restricted_bridge` absent) |
| Mid-session path revocation | Bumps `permission_epoch`, blocks current & historical reads, invalidates old cursors (`stale_cursor`) immediately | **PASS** (`epoch 1 -> 2`) |
| Uncommitted working-tree edits | Requires `InspectWorktree` capability (`desktop_owner` & `local_engineering_agent` allowed; `website-agent` blocked) | **PASS** (verified live over MCP!) |
| Exact source fidelity & strict budgets | Preserves CRLF/LF without `"..."` injection; `used_bytes <= max_bytes` even on oversized item 0 | **PASS** (`used_bytes <= 128`, `oversized_item_skipped: true`) |
