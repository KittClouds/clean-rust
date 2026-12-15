# ORRÆNIX Loom · LOOM-00 Wrapper & Contract Architecture

## 1. Existing Wrapper Stack Audited (Live Digests Recorded)

- **Stdio Workbench R02 (`D:\orraenix-workbench-r02\workbench.py`)**: wraps `orraenix-workspace.exe`, injects config identity (`domains`, `writable`), enforces `EXCLUDED` (`research_publish`, `agent_message`, `capability_invoke`, `maintenance_tick`), adds `Governed` (`orraenix_library_register`) + `Liber` (`orraenix_liber_*`), caps `MAX_FRAME = 262144` and `MAX_RESUME = 12000`.
- **Hall R03 / Live Instruments (`D:\orraenix-hall-v01\workbench.py`, `D:\orraenix-hall-sync-v01\hall_runtime.py`)**: adds R03 retrieval/graph surfaces (`recall`, `graph_explore`, `evidence_collect`, `lexical_lookup`, `numerical_search`, `ner_extract`), acquires `self.lock` (`RLock`), verifies `health()['state'] == 'current'` BEFORE and AFTER guarded acquisitions.
- **Tunnel (`D:\orraenix-workbench-r02\serve-workbench-tunnel.py`)**: serves authenticated HTTP tunnel over local runtime, verifying 21 file pins at startup (`verify_pins`). Drift detected between source `clean-rust` / `orraea-grand-foundation-v01` files and deployed `D:\` copies; recorded in `source-and-deployed-digests.json`.
- **Gemini OAuth (`C:\code land\clean-rust\experiments\orraenix-gemini-r01\gateway.py`)**: enforces DPAPI credential handling, OAuth scopes (`memory:read`, `notebook:write`), blocks writes (`readOnlyHint is False`) without `notebook:write`. Note: its pinned `ADAPTER_SHA256` (`c3d92561...`) differs from deployed `D:\orraenix-workbench-r02\workbench.py` (`8f5a186e...`), so Loom models a staged Gemini OAuth adapter explicitly.
- **Foundry R2 (`workbench_fdr11_rc.py`)**: loopback TCP auth using `tokens_dir/role.token` -> bound principal -> pre-traversal ACL across 14 code intelligence tools. **Active 24h Foundry soak constraint:** live Foundry host & shared `phoenix-embedd.exe` are untouched; Foundry integration is validated ONLY against isolated synthetic/disposable non-soak fixtures while live Foundry host tests remain explicitly `DEFERRED`.

## 2. Loom Tool Classification Counts (`contract-matrix.json`)

| Classification | Count | Exposure |
|---|---:|---|
| `read_allowlisted` | 35 | Guest program callable (`stdio` / `tunnel_equiv`: 35, `gemini`: 29) |
| `conditional_foundry_read` | 14 | Disposable non-soak host only (`conditional_foundry`: 39 total w/ core) |
| `write_governed_only` | 17 | Host-governed proposal/CAS/OAuth path only (absent inside guest VM) |
| `excluded_forbidden` | 4 | Permanently excluded (`-32602`): `research_publish`, `agent_message`, `capability_invoke`, `maintenance_tick` |

## 3. Native Functional Composition vs Programmatic Tool Calls

- `orraea-mind/src/functional.rs` limits `ProcedureSpec` (`NativeOperationKind`) to 4 fixed native Rust operations: `ManifestIntegrityVerify`, `DerivedReportBuild`, `ClaimRevalidationOp`, `ViewRefreshOp`.
- `capability_invoke` stays excluded from guest JS programs. Loom programs run inside an isolated V8 guest context over the read allowlist, saving checkpoints/proposals as explicit Notebook artifacts (`orraea/loom-investigation/v1`) and Lifeboat checkpoints, while compatible native capability chains remain inspectable/reproducible via `ProcedureSpec`.

## 4. Negative Descriptor Controls

- Tested 5 corrupted/disguised descriptors (`negative-controls.json`): all 5 rejected before reaching any guest catalog or `.d.ts` emitter.
