# Kammi V3 Reader Gateway Host Identity: Gotcha Audit v01

**Date:** 2026-11-25 (America/New_York)  
**Scope:** Synthetic Stage A host identity setup and the immediate failure of `Resume-ReaderGatewayHostIdentity-v03.ps1`.  
**Disposition:** `STAGE_A_NOT_QUALIFIED / TASK_REGISTRATION_FAILED / SUCCESSOR_REPAIR_REQUIRED`

This review does not authorize V1/V3 credentials, a research vault, remote ingress, provider connections, or protected evaluation access. The v03 attempt reached Task Scheduler registration after the binary/config checks and ACL commands; it did not start the gateway.

## Current observed state

- The v03 command failed at `Register-ScheduledTask` with HRESULT `0x80070005` (`Access is denied`).
- Read-only checks after that attempt found no `KammiV3ReaderGateway-Synthetic-v01` task, no listener on ports 4194 or 4197, and no v03 install receipt.
- The Windows `Schedule` service is running. A read-only Task Scheduler COM `Connect()` and root-folder security-descriptor query succeeded from the ordinary shell.
- The Task Scheduler root descriptor has Administrators and SYSTEM control entries, plus an inheritable `CREATOR OWNER` full-control ACE. A task registered with default security can therefore inherit creator permissions unless its task DACL is explicitly set.
- No firewall rule matching the gateway was found. The active firewall profiles report outbound action `NotConfigured`; Windows Firewall allows outbound traffic by default unless a matching block rule exists.
- The gateway remains configured for an IPv4 loopback listener and synthetic loopback backend only. No live daemon or credential was used.

The failed v03 attempt had already applied the corrected file and directory DACLs. Do not rerun v03 unchanged. Its exact staged paths remain suitable for a guarded successor, which must revalidate them before modifying anything.

## Findings

### 1. Task registration used an incomplete S4U binding — immediate repair

The script creates a task principal for `DESKTOP-N8K3I16\KammiV3ReaderGateway` using `S4U`, while the registering account is a different user. The task API documentation says an administrator registering an S4U task for a different user must supply that user's password at registration. The script supplies no password because the original account password was intentionally generated and discarded. Microsoft also documents that S4U does not store a password and does not provide network credentials.

This is a definite contract defect in the prepared registration call and the strongest repair target. It is a likely explanation for the failure, but the screenshot alone does not prove it was the sole cause: Microsoft documents `0x80070005` as Task Scheduler service access denial. A successor should use the Task Scheduler COM registration API, preflight service access, and supply an ephemeral newly generated account password while keeping the task logon type S4U. The password must remain only in memory and must not appear in arguments, environment variables, receipts, or files.

Microsoft further documents that S4U tasks require `SeBatchLogonRight`. The successor must check for a conflicting `SeDenyBatchLogonRight`, grant batch logon only to the gateway SID if absent, and verify the task principal after registration.

### 2. Task DACL was not explicitly restricted — fix before retry

The v03 call does not provide an SDDL for the task. The host's root task-folder SDDL includes an inheritable Creator Owner full-control ACE, and Microsoft documents that the task creator can read, update, delete, and run a task by default. Since the elevated shell runs as `shuga`, the ordinary `shuga` identity could retain control of a task created by that shell.

Register the task with a protected DACL that grants full control only to SYSTEM and Administrators and gives no control to the ordinary interactive user. Then probe the effective task ACL as ordinary `shuga`, including attempts to read task security metadata and start/modify the task. Preserve administrator access for maintenance.

### 3. Ownership should be made explicit — verify before retry

The setup uses `icacls` to replace DACL entries but does not explicitly set object owners. The current state-root owner is `BUILTIN\Administrators`; protected file owners could not be read from the ordinary shell. The successor should set SYSTEM ownership on the install/state roots and all staged files, then verify ownership and DACLs while elevated. This removes reliance on whatever owner the creating token selected.

The ordinary-user probe should test effective read/write denial, not just display ACLs. Include a harmless `WRITE_DAC` handle-open denial probe for protected files and directories so the user cannot weaken the DACL while remaining unable to read the file today.

### 4. Outbound networking is not OS-enforced — qualification gap

The binary binds to loopback and the staged upstream is `127.0.0.1:4197`; these are application-level endpoint constraints. There is no gateway-specific Windows Firewall rule, and the host's active firewall profiles do not set a default outbound block. A process compromise or future configuration error could still attempt non-loopback egress.

Before any external tunnel or real credential is introduced, define and test an OS-enforced egress policy that preserves only the required loopback calls. Verify both a positive loopback connection and a negative external connection under the gateway identity. Do not claim “network isolated” from a loopback bind alone.

### 5. Process-memory isolation is untested — qualification gap

The accepted binary does not contain process-DACL self-hardening, and the owner-denial probe does not test whether ordinary `shuga` can open the gateway process with `PROCESS_VM_READ`, `PROCESS_VM_WRITE`, or `PROCESS_TERMINATE` rights. Once the synthetic task is running, add effective process-handle denial probes. If they succeed, stop before real credentials: host ACLs alone would not establish secret isolation.

### 6. Concurrency and ingress rate limits are absent from the source — external-ingress gate

The source applies a 64 KiB request-body cap, a 2 MiB downstream response cap, a 10-second downstream timeout, and output limits. The reviewed router does not show an explicit concurrency limiter or request-rate limiter. The qualification contract requires both. This does not explain the current task-registration failure and does not authorize a source change here, but it blocks external ingress qualification until resolved and independently tested.

### 7. OS resource containment is not present — document as an operational limit

The scheduled task has an execution time limit and restart settings, but the host script does not place the gateway in a Windows Job Object or enforce a memory/process-count cap. This is not needed to explain the failed registration. Record it as an unresolved runtime-containment limit before exposing the gateway to remote traffic.

## Next successor requirements

Before another elevated run, prepare one versioned continuation that:

1. Confirms the exact existing account, paths, synthetic files, hashes, empty ports, and absence of task/receipt; refuses any unexpected state.
2. Confirms it is elevated, checks Task Scheduler service registration access, and validates the task definition before changing credentials.
3. Applies and verifies explicit SYSTEM ownership and the intended protected DACLs.
4. Checks the batch-logon allow/deny rights, then grants only the required right to the gateway SID if policy permits it.
5. Creates a fresh random password in memory, resets the now-unused account, registers S4U through COM with the required credential, and clears transient password buffers. No credential may be written to disk, argv, environment, or receipts.
6. Registers with an explicit protected task SDDL, starts manually, and verifies the exact task identity, task logon type, loopback listener PID, process owner SID, auth positive/negative controls, and audit-chain receipt.
7. Records a create-only receipt. The ordinary-user denial probe must verify file, directory, task-control, and process-handle boundaries.
8. Keeps real V1/V3 credentials, vault access, remote tunnels, ChatGPT/Gemini, and protected panels out of scope.

The separate egress, process-handle, concurrency/rate, and OS resource-containment gaps remain visible in the final qualification report. They must not be reported as passed merely because synthetic health succeeds.

## Evidence and limits

**Directly checked in this session:** no task, no gateway/fake-backend listener, no v03 receipt; Task Scheduler service running; ordinary-shell COM connection and root security descriptor query; no gateway-specific firewall rule; active firewall profile outbound setting; current state-root owner and access list; gateway source router/body/response/timeout controls.

**Reported by the owner screenshot:** v03 registration failed with HRESULT `0x80070005` at the `Register-ScheduledTask` call.

**Not established:** the exact Task Scheduler denial cause, owners of individual protected files, effective gateway-process handle ACLs, outbound packet denial, batch-logon policy, or a successful Stage A run.

## References

- [Microsoft: Task Scheduler security contexts](https://learn.microsoft.com/en-us/windows/win32/taskschd/security-contexts-for-running-tasks) — S4U credential requirements, batch-logon privilege, and default task-owner permissions.
- [Microsoft: `ITaskFolder::RegisterTask`](https://learn.microsoft.com/en-us/windows/win32/api/taskschd/nf-taskschd-itaskfolder-registertask) — S4U semantics and `0x80070005` return meaning.
- [Microsoft: Windows Firewall outbound rules](https://learn.microsoft.com/en-us/windows/security/operating-system-security/network-security/windows-firewall/configure) — default outbound behavior and program-scoped rules.
- [Microsoft: `New-NetFirewallRule`](https://learn.microsoft.com/en-us/powershell/module/netsecurity/new-netfirewallrule?view=win10-ps) — program and principal filters.
