# FDR-11 · Final Qualification & Live Cutover Handoff (`FDR11-QUALIFICATION-HANDOFF-V01`)

**Predecessor:** `orraenix-foundry-fdr10-v01` (`Qualification: HOLD`, `authority: proposed`)

## 1. Completed Release Candidates Delivered for FDR-11 Qualification

1. **Shared Resident Authority (`C:\foundry-fdr10-target\release\foundry-host.exe`):** Hosts one `GenerationCoordinator` (FDR-09), `MaintenanceSupervisor`, `GovernanceEngine`, `foundry-context` (FDR-07 byte budgets), and `foundry-archaeology` (FDR-08 research provenance) over authenticated loopback TCP + `--stdio`.
2. **Isolated Desktop Candidate (`C:\code land\orraenix-r10-fdr10-rc`):** Extends R08 GPUI 0.2.2 V2 shell with `WORKSPACE | HALL | FOUNDRY` navigation, Foundry Sidebar (`10-01`), Read-only Source Reader (`10-02`), Computational Inspector (`10-03`), and WGPU V2 Graph Projection (`10-04`) without modifying live R08.
3. **Isolated Workbench Candidate (`workbench-rc/workbench_fdr10_rc.py`):** Exposes 38/38 preserved `workbench.py` tools + all 14 `orraenix_codebase_*` / `orraenix_code_*` / `orraenix_call_graph*` / `orraenix_implementation_lookup` tools (`0` mismatches, `0.59 ms` MCP p95).

## 2. Mandatory Entry Gates for FDR-11 Live Cutover

- Wire `workbench_fdr10_rc.py` (all 14 Foundry tools) into `serve-workbench-tunnel.py`'s updated pinned manifest (`52 R03/Liber + 14 Foundry = 66` tunnel tools) ONLY after owner approves updating SHA-256 pin table.
- Wire 768-dim `LivePlugBackend` passport auto-negotiation into resident `foundry-host.exe`.
- Complete interactive visual GUI walkthrough of `Start-Foundry-FDR10-RC.ps1` across all 4 Foundry panes (Sidebar, Source Reader, Inspector, WGPU Brick Graph) before promoting `Qualification: HOLD -> VERIFIED`.
