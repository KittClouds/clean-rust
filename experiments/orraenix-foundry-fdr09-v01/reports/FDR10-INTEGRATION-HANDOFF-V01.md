# FDR-10/11 · Production Integration & Packaging Handoff (`FDR10-INTEGRATION-HANDOFF-V01`)

**Predecessor:** `orraenix-foundry-fdr09-v01` (`Qualification: HOLD`, `authority: proposed`)

## 1. What FDR-09 Delivers Ready for FDR-10 Wiring

- `foundry-maintenance`: `MaintenanceSupervisor` (wrapping FDR-02's single `LiveWorktreeWatcher` + `Acquirer` + volume-ID guard + self-trigger guard + Windows RSS probe), SQLite `MaintenanceJournal`, P0–P6 `PriorityScheduler`, 11-class `ChangeClass` AST/token diffing, `ChrysalisMaintainer`, `GenesisMaintainer`, `FirstBreathMaintainer` (content-addressed E1 cache + offline queue), `PharosMaintainer` (wrapping `PartitionedReactiveWorkspace` + `GovernedGraph`), and `MaintenanceHealthSnapshot` (`D09-07`).
- `foundry-publication`: `GenerationCoordinator` supporting all 5 query consistency policies (`StrictCurrent`, `LatestCoherent`, `AvailableLanes`, `PinnedRevision`, `Historical`), `FullReconstructionComparator`, and the 15-class recovery suite.

## 2. Explicit Deployment & Boundary Checks Deferred to FDR-10/11

1. **Named-Pipe Dimension Auto-Negotiation (`LivePlugBackend`):** Connect to `orraenix-r03-first-breath-v01` using its native advertised passport dimension (`768`) or parameterized runtime config rather than hardcoded `256` (see `NEGATIVE-DATA-LEDGER-V01` N2).
2. **Continuous OS Startup / Service Supervision:** FDR-09 intentionally creates NO scheduled task, NO background Windows service, and NO production install; FDR-10/11 owns lifecycle integration into ORRÆNIX R02.
3. **Real External USB/Network Volume Probe Integration:** Wire Win32 `GetVolumeInformationW` volume-serial extraction into `MaintenanceSupervisor::verify_volume_identity` for live removable/network worktree roots.
4. **Full Workspace Scale Calibration:** Test full `63`-root (`~26K`-file) end-to-end continuous maintenance once E1 vectors on the 768-dim GPU daemon are pre-warmed.
