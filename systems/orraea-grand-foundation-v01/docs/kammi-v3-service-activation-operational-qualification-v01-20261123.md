# Kammi V3 Service Activation and Operational Qualification

**Date:** November 23, 2026  
**Disposition:** `LOCAL_WORKER_DAEMON_ACTIVE / OPERATIONAL_QUALIFICATION_PASS / DEDICATED_SERVICE_IDENTITY_PENDING`

## Result

The frozen Kammi V3 daemon is running at `127.0.0.1:4193` on its separate data directory, `D:\kammi-v3-data`. It requires bearer authentication and exposes the Worker role only. The V1 Library writer remains separate at `127.0.0.1:8765`; neither its process nor its custody data was changed by this activation.

The application is managed by a Windows Task Scheduler logon task named `KammiV3LocalGraphDaemon`. The frozen `kammid.exe` has no Service Control Manager wrapper, so this is a background daemon with logon startup, not a native Windows service. The task is registered and its action and principal were inspected. Startup after a new logon or reboot has not been observed.

## Operational qualification evidence

- Frozen runtime hashes match the staged binaries: `kammid.exe` SHA-256 `15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554`; `kammi-mcp.exe` SHA-256 `1419d445f1d79e60235bebc02e2557853dccf01c9b9a47a6e155e7dddfd721dd`.
- The independent local-state verifier recorded `OPERATIONAL_QUALIFICATION_PASS_LOCAL_DAEMON_ACTIVE`: health response, single loopback listener, exact executable and owner, missing/invalid-token rejection, authenticated Worker initialization, 17 Worker tools, hidden Custody tool, denied Custody invocation, graph-stat read, and no token in task arguments or process command line all passed.
- The actual `kammi-mcp.exe` stdio client passed initialization using protocol `2025-03-26`; it listed the same 17 Worker tools and did not expose the Custody tool.
- The existing Phase 1.5 qualification suite was rerun offline with the frozen runtime untouched. Its full matrix/fault-injection/interoperability assertions passed; Cargo reported `1 passed, 0 failed`, test body 2.48 seconds. The complete build/test log is included in the evidence package.
- Runtime staging verified both binaries and applied an install-tree DACL granting SYSTEM and Administrators full control and the current user read/execute.

## Exact execution boundary

- Windows identity: `DESKTOP-N8K3I16\shuga` (SID `S-1-5-21-1437352242-3184704396-2143392977-1001`), limited scheduled-task run level.
- Listener: loopback only, `127.0.0.1:4193`; data: `D:\kammi-v3-data`.
- Role: Worker only. No Reviewer or Custody credential is configured. Custody promotion is absent from the Worker tool list and an attempted Worker call was denied.
- The Worker token is stored in the current user's HKCU environment. Processes running as the same Windows user can read it. The same user also has full access to the V3 data directory. This is a single-user operational qualification, not a dedicated-principal or multi-user isolation qualification.
- The task is AtLogOn and currently `Ready`; the running daemon was started directly during activation. A controlled task restart was not completed, so task-launched startup and reboot recovery remain unqualified.
- The registration task binds the frozen executable and exact arguments; no token is present in its arguments. No client configuration was rewritten to point Codex or another application at V3.

## Preserved failed attempt

Activation attempt v01 successfully staged the binaries, created the data directory and logon task, and started the daemon, but failed while generating its final receipt: it attempted to read redirected logs while the daemon still held them open. The process and task remained active. The later non-mutating v02 verifier independently recorded the successful live state. The original attempt is preserved as failed; no historical receipt was rewritten. The original exception text was not captured in the available record.

## Scope and limits

This activation did not modify Kammi V3 source, frozen qualification criteria, E012 files, protected panels, model checkpoints, or live Library credentials. It did not alter the V1 writer or promote any artifact into V3 Custody. Phase 1.5 qualification evidence is kept separate from this operational activation record.

**Operational conclusion:** the V3 local Worker daemon is active and its current single-user request boundary is qualified. Dedicated service identity, protected token delivery to that identity, task-launched restart, reboot recovery, and production/multi-user qualification remain separate deployment work. The V1 Library continues to be the authoritative custody system until a separately recorded custody integration says otherwise.

## Evidence files

The evidence package contains the successful operational and stdio receipts, the preserved activation failure record, the runtime staging receipt and script, the exact scheduled-task XML, the pinned binaries, and the Phase 1.5 test log. Its manifest binds every packaged file by size and SHA-256.
