# Kammi Library maintenance readiness

**Disposition — READY_FOR_MAINTENANCE_AUTHORIZATION_REVIEW**

The v06 synthetic integration passed using the accepted Windows runtime `16dd6e83` and a disposable store on loopback port 18772. The Windows SYSTEM tests and the ordinary-account test exited 0. The fixture listener exited, and the live listener remained PID 31088 on port 8765. [SYSTEM receipt](<C:/ProgramData/Kammi-Library-CustodyIntegration-v06/review/integration-receipt-v06.json>) · [Ordinary-account receipt](<D:/kammi-preservation/20261121-kammi-custody-integration-ordinary-v06.json>)

| Gate | Observed integration result |
| --- | --- |
| SYSTEM monitor | The monitor authenticated to the pinned writer on the verified connection, published the expected closed fixture status, and replaced the health file after restart. A SYSTEM listener running the wrong image received zero bytes and produced the bounded `PEER_UNVERIFIED` result. |
| Effective ACLs | The actual non-elevated author account passed 16 access-denial checks. Direct paths included the master bearer, private configuration, store directory, store marker, both journal segments, and an object pack. The health file was readable, and write and permission-changing handles were denied before and after replacement. |
| Protected operator | A separate elevated operator session imported a synthetic evidence artifact, created its seal and verified the one-object lineage over a verified connection. |
| Scoped actor | The ordinary process recorded one synthetic memory linked to the verified artifact, acquired and released its scoped lease, and received HTTP 401 from the master status route. |
| Stop and exact restart | The controller stopped the identified fixture writer and projector, verified the listener had exited, then restarted once on the same port and store. Eleven main-journal events and one memory record were preserved with exact matching heads. The retired synthetic master bearer returned HTTP 401. |

The monitor for maintenance review is [v03](<C:/code land/clean-rust/experiments/e012-stage5/Invoke-KammiProtectedMonitor-v03.ps1>), SHA-256 `7260b2054b1e639852291d20310989d9af9bec3257cf7765ebecb26a439267d8`. Sixteen offline assertions passed in Windows PowerShell 5.1. The integration variant replaces the fixed deployment paths and port with fixture bindings. It keeps the socket ownership, credential delivery, parsing and publication logic.

## Attempt lineage

| Attempt | Disposition |
| --- | --- |
| v01 | Stopped before fixture creation. The bootstrap inspection reproduced the hidden ProgramData lookup failure under Windows PowerShell. |
| v02 | The master import and seal passed. The resource step stopped with the unsupported `CPU` kind, corrected to `CPU_POOL`. |
| v03 | The ordinary-account checks, both restart heads and retired bearer rejection passed. Health replacement failed because Windows PowerShell converted the replacement backup-path argument to an empty string. The fault was reproduced with temporary files and corrected using `[NullString]::Value`. |
| v04 | Complete synthetic pass with an empty memory journal. |
| v05 | Supplemental memory test stopped before lease execution. The v2 write needs a v4 vocabulary event and an observed record needs a custody reference. |
| v06 | Complete synthetic pass, including a custody-referenced memory record through the v1 route and direct ACL checks on both journal segments and the object pack. |

## Maintenance decision boundary

The latest inspected live monitor sample at 12:28 p.m. Eastern reported `OPEN`, 15,786 events and zero projection lag. The verified D: recovery point contains 15,781 events. The live cutover packet requires the actual offline final heads, a transfer of the full current store with its committed suffix, and exact-head verification before production startup. The synthetic restart exercised one existing fixture store and provides evidence for the stop and replay controls. The production tree transfer, post-move descendant ACL checks, and protected production client bindings belong to the maintenance window. [Cutover packet](<C:/code land/clean-rust/experiments/e012-stage5/KammiLiveCustodyCutover-v01.md>) · [Recovery receipt](<D:/Kammi-Library-Recovery-v01/review/recovery-receipt-v02.json>)

The maintenance decision binds the live stop method, approved client pause, signing identity continuity, old bearer retirement, and current-head recovery procedure. Production activation requires an explicit maintenance authorization. E012 Stage 5 retains its separate protected-run grant.
