# ORRÆNIX · The Foundry — Negative Ledger & Open Residuals (FDR-11)

**Campaign:** `orraenix-foundry-fdr11-v01`  
**Qualification:** `HOLD` | **Authority:** `proposed`

Honest record of every defect discovered during FDR-11, what was fixed, and every remaining limitation or unmet target.

## 1. Defects Caught & Repaired During FDR-11 Execution

1. **Polling Watcher Idle CPU (`31.25%`):** Initial Run 1 used an 80 ms directory-walk loop causing `31.25%` idle host CPU. Replaced with OS-native `notify::RecommendedWatcher` (`ReadDirectoryChangesW`), dropping measured idle host CPU to **`0.0%`** across all 3 runs.
2. **Worktree ID Colon Breaking Cursor Parsing:** `wt:<hex>` embedded `:` inside `working-wt:...` revision tags, causing `cursor.split(':')` to produce 7 tokens instead of 6. Repaired in `foundry-context-v11` by sanitizing `:` -> `-`.
3. **PowerShell UTF-8 BOM Blocking Freeze Manifest Verification:** Existing freeze manifests (e.g., FDR-09/FDR-10 `RELEASE-FREEZE-V01.json`) carry UTF-8 BOMs (`0xEF 0xBB 0xBF`), causing `serde_json::from_slice` to skip them (`0` verified chains initially). Stripping leading UTF-8 BOMs + scanning `deliverables/` unlocked **`380` indexed campaigns** and **`28` on-disk verified SHA-256 chains**.
4. **Synchronous Archaeology Crawl Delaying Warm Reopen (`2,015 ms`):** Crawling 380 experiment directories synchronously on warm reopen pushed Tier 1 reopen just over `2 s`. Caching `archaeology-cache-v11.json` in `state_dir` reduced Tier 1 warm reopen to **`145.56 ms`**.
5. **Uncommitted Working-Tree Isolation Verified on MCP:** Initial Stage 11-03 test queried an uncommitted disk edit using `website-agent` (which intentionally lacks `InspectWorktree`), and the host correctly denied it. Updated the gate to prove BOTH: `website-agent` blocked AND `local-engineering` MCP sees the live save without restart.

## 2. Open Residuals & Unmet Targets (Honestly Reported)

| Item | Current Status | Measured Reality / Reason |
|---|---|---|
| **24-Hour Real Wall-Clock Soak** | **PENDING** | Not elapsed within this engineering session. Short/simulated runs NEVER substitute for a true 24-hour wall-clock soak. Required before production cutover. |
| **Tier 2 Multi-Repo Warm Reopen (`< 2 s` target)** | **PARTIAL (`3.65–4.05 s`)** | Tier 1 warm reopen is **`145.56 ms`** (PASS). Tier 2 (`164` files, `48,239` edges) warms in `3.65 s` unloaded (`3.96×` faster than cold under load) because `PartitionedReactiveWorkspace::build_cold` still re-resolves graph edges on reopen. Persisting the packed `FDR06GRP` mmap sidecar directly for zero-resolve reopen is the clean follow-on if `< 2 s` is mandatory at multi-repo scale. |
| **Full 63-Root Estate Indexing (`26,305` files)** | **SCOPED TO TIER 2 (`4` primary roots, `164` files)** | Full estate indexing was reconciled honestly against FDR-00 rather than simulated. Raising `max_files` and mounting all 63 roots requires an explicit memory/disk budget review (`~198 MiB` PrivateBytes at Tier 2). |
| **Human Interactive Desktop GUI Review** | **PENDING HUMAN REVIEW** | Automated `cargo test -p phoenix-shell` (`124/124` PASS, including 3 new Foundry v11 pagination/stale-ID/witness tests) and `--release` build verify code correctness; visual UX verification requires the owner launching `Start-Foundry-FDR11-RC.ps1`. |
| **Standalone Git Metadata on Subfolder Mounts** | **NOTED** | Mounting `.../crates` or `.../src` subfolders discovers them as `standalone` worktrees (`branch: null`) rather than walking upward to parent `.git`. Passing repository roots directly (with path allowlists) preserves Git branch/HEAD commit metadata cleanly. |
