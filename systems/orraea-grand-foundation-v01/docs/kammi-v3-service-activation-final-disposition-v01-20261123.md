# Kammi V3 Service Activation — Final Disposition

**Date:** November 23, 2026  
**Status:** `LOCAL_WORKER_DAEMON_ACTIVE / OPERATIONAL_QUALIFICATION_PASS / DEDICATED_SERVICE_IDENTITY_PENDING`

## Activation

The frozen V3 daemon is active as PID `47496` from `C:\Program Files\KammiV3\bin\kammid.exe`, bound only to `127.0.0.1:4193`, using `D:\kammi-v3-data`. Authentication is required; the configured capability is Worker only. The Windows Task Scheduler task `KammiV3LocalGraphDaemon` is registered for AtLogOn as `DESKTOP-N8K3I16\shuga` at limited run level. The frozen daemon has no SCM service wrapper, so the deployed process is a scheduled background daemon rather than a native Windows service.

The live V1 writer remains PID `6536` on port `8765`. It was not restarted or modified. V1 remains the authoritative custody writer.

## Qualification

The independent live verifier passed the daemon identity, loopback listener, health, authentication rejection, authenticated Worker initialize, 17-tool allowlist, hidden and denied Custody operation, graph-stat read, and task/command-line secret checks. The frozen stdio client also passed against the live endpoint. The offline Phase 1.5 integration/fault-injection qualification suite passed (`1 passed, 0 failed`); its complete log and underlying receipts are in the evidence package.

The operational evidence archive is `sha256:05ed096914bfe9c99022c576514c06151b57572c3a9c4c4e0fda5c89965b8dd8` (1,471,224 bytes). Its 14 manifest entries were verified from both the C: package and the D: preservation copy. The two copies have identical archive hashes; both remain on the same physical host.

The V1 Library accepted the package, registration request, and exact registration script as a successor to `sha256:d151735992b6c6329b0a2e0be7034eccf8d30da59419bbfcd1e905966b9d7d31`. The verified successor seal is `sha256:a24d0f850d1af5101e7fef1dcf1a2a7480f6846eb4a0cd22b60b3c86c5a637f2` (six-entry lineage closure). Registration receipt: [operational-qualification-registration-receipt-v01.json](</C:/code land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/operational-qualification-v01/operational-qualification-registration-receipt-v01.json>).

## Boundaries and remaining operational limits

- The scheduled task runs as the interactive `shuga` account, not a dedicated service identity. That account can read its HKCU Worker token and has full access to the V3 data directory. This qualifies single-user Worker operation only; it is not multi-user or production-principal isolation.
- The task is registered and its action was inspected. Its startup path after a new logon or reboot was not observed. A controlled stop/restart check was not performed, so restart recovery remains unqualified.
- No Codex client configuration was changed. The V3 service does not expose the Custody role to its Worker token and has not replaced V1 custody.
- The first activation attempt's receipt-generation failure remains preserved in the package; the later independent v02 verifier reconciled the live state.

## Evidence locations

- [Operational qualification report](</C:/code land/clean-rust/docs/kammi-v3-service-activation-operational-qualification-v01-20261123.md>)
- [Evidence archive](</C:/code land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/kammi-v3-operational-qualification-evidence-v01.zip>)
- D: preservation copy: `D:\kammi-preservation\kammi-v3-operational-qualification-evidence-v01.zip`
- Operational receipt: [operational-qualification-receipt-v02.json](</C:/code land/clean-rust/program-infrastructure/kammi-v3-qualification-v01/operational-qualification-v01/operational-qualification-receipt-v02.json>)

**Conclusion:** local V3 Worker service activation and its separate operational qualification are complete within the single-user boundary above. Dedicated identity activation and reboot/restart qualification remain deployment work; no new V3 source or scientific evaluation is authorized or implied by this status.
