# Kammi Library live custody cutover

Status **draft for review**. The scope covers the writer, store, master bearer, SYSTEM monitor, and operator access. The existing signer identity is preserved. Stage 5 authorization has its own execution boundary.

## Bound inputs

| Input | Binding |
| --- | --- |
| Active release | `16dd6e83`, acceptance `sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7` |
| Runtime manifest | [KammiLiveCustodyRuntime-v02.json](<C:/code land/clean-rust/experiments/e012-stage5/KammiLiveCustodyRuntime-v02.json>), SHA-256 `5bcaf1970e5a8c53928437a5c76e2135c4e2c0bcfc601f5d977e4bae098560dd` |
| Protected runtime | `C:/ProgramData/Kammi-Library-Custody-v03/runtime` with the protected `Start-ProtectedWriter-v01.ps1` launcher |
| Prior startup result | [SYSTEM boot probe](<C:/ProgramData/Kammi-Library-Custody-v03/review/boot-probe-v03.json>) for the synthetic store |
| Recovery point | [Protected recovery receipt](<D:/Kammi-Library-Recovery-v01/review/recovery-receipt-v02.json>) with 15,781 events, 2,328 files, and a passing deep verification |
| Recovery evidence seal | `sha256:272600b1e7bc0e4914f281fc7d8a4e036c561a226bdc40b03ce24a9507619cc8` |
| Operator dispositions | [65-file triage](<C:/code land/clean-rust/experiments/e012-stage5/KammiLiveCustodyOperatorTriage-v01.md>) |
| Proposed monitor | [SYSTEM monitor](<C:/code land/clean-rust/experiments/e012-stage5/Invoke-KammiProtectedMonitor-v01.ps1>) and [offline tests](<C:/code land/clean-rust/experiments/e012-stage5/Test-KammiProtectedMonitor-v01.ps1>) |

The last inspected monitor sample recorded 15,786 events. Resolve both live journal heads again for the cutover. Five evidence-registration events followed the D: recovery point.

## Planned paths and authority

| Role | Proposed binding |
| --- | --- |
| Live listener | `127.0.0.1:8765`, owned by the pinned writer image running as SYSTEM |
| Current store | `C:/code land/clean-rust/program-infrastructure/kammi-ledger-rs-operational/store` |
| Protected live store | `C:/ProgramData/Kammi-Library-Custody-v03/live-v01/store` |
| Writer configuration and key files | `C:/ProgramData/Kammi-Library-Custody-v03/live-v01/` with `writer.json`, `master.secret`, and the existing signing seed in `signing.secret` |
| Scheduled writer | New task named `KammiLibraryProtectedWriter-v01` invoking the bound protected launcher |
| Scheduled monitor | New task named `KammiLibraryProtectedMonitor-v01` calling the protected monitor script with the inspected reader SID |
| Public health result | `C:/ProgramData/Kammi-Library-Custody-v03/review/live-health-v01.json`, with SYSTEM and Administrators write access and read access for the exact reader SID |
| Administrative client | Protected operator session with custody methods restricted to the bound operation |
| Research execution client | Separate actor principal and scoped grant for the specific run, stage and operation |

Bind the reader SID from the actual ordinary `shuga` token. Bind System32 Windows PowerShell, the task definitions, signer continuity and the source/runtime closure in the execution package. Monitor arguments carry the reader SID. The writer arguments carry the private configuration path. Credential values stay in the protected process and protected files.

The existing protected launcher accepts this proposed writer configuration. Install it inside the protected root after approving the exact maintenance operation.

```json
{
  "port": 8765,
  "store": "C:\\ProgramData\\Kammi-Library-Custody-v03\\live-v01\\store",
  "token_file": "C:\\ProgramData\\Kammi-Library-Custody-v03\\live-v01\\master.secret",
  "signing_key_file": "C:\\ProgramData\\Kammi-Library-Custody-v03\\live-v01\\signing.secret",
  "log_prefix": "live-v01"
}
```

The monitor checks the accepted writer image and the owning Windows PID and SYSTEM SID of the established connection before it reads or sends the bearer. It uses that same connection for the bounded status request. Its fixed projection publishes the sample time, status, gate, writer PID, journal count and heads, acceptance identity and projection lag. Exit 0 means healthy, 1 means a bounded unhealthy sample, 2 means an invalid deployment boundary, and 3 means the health file could not be published. Configure the task to ignore overlapping invocations. Check sample age independently.

Use `C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe` with these monitor arguments after replacing the reader SID placeholder. Bind the executable location to the actual SystemRoot during staging. Use the existing 30-minute monitoring interval and a 30-second task execution limit, and run the first sample on activation.

```text
-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "C:\ProgramData\Kammi-Library-Custody-v03\live-v01\Invoke-KammiProtectedMonitor-v01.ps1" -ReviewReaderSid <BOUND_ORDINARY_READER_SID>
```

## Pre-cutover acceptance

1. Stage the monitor script and all task inputs in the protected root under an administrator or SYSTEM owner. Verify their hashes there. Exercise the actual Windows SYSTEM task and ordinary reader with synthetic identities and harmless status fixtures. Check accepted and impostor endpoints, response framing, status redaction, output ACLs, and file replacement. Demonstrate that the fake listener receives zero bearer bytes and that a missing or broken monitor is visible through stale health or task status.
2. Exercise a protected operator invocation with a synthetic import and seal. Test a distinct scoped actor call. Bind credential delivery to the identified listener before issuing a privileged request. Record the enabled task and approved client paths that will be switched. Keep archived script copies and exposed fixture tokens outside the production client set.
3. Confirm a maintenance slot and the exact supported control for stopping the old detached writer. The installed source handles Ctrl+C when delivered, and its legacy helper uses forced termination. The fence requires proof of writer exit, listener absence and startup suppression. Qualify the chosen stop and verify post-stop journal recovery behavior on the synthetic path first.
4. Generate 32 random bytes using an OS random source inside the protected operation and encode the fresh master bearer as 64 lowercase hexadecimal characters. Verify the public signing identity before and after transferring the same seed into protected custody. Track the previous credential access finding separately. Restrict remaining legacy seed copies and keep their contents out of receipts.

The draft has an offline monitor test. The test covers protocol parsing and projection. The deployed SYSTEM socket check, effective ACLs, operator client and maintenance controls require integration evidence before use.

## Maintenance and exact-head transfer

1. Enter a recorded maintenance window. Suspend approved writers and automated retries. Record the verified live listener owner, image, process identity, all launcher/task bindings, active leases, and online main and memory heads. Disable the old monitor and any verified auto-start path before activation of the new tasks.
2. Stop the exact old writer and its projector using the qualified control. Prove both have exited and the original listener is absent. Keep the port and startup path fenced while the store is offline. Inventory the live store layout and reject reparse points at the root and descendants. Use the writer lock on the authoritative root as the final same-store exclusion check.
3. Determine the final heads from the offline store. Keep the before-stop status heads as observations. If the offline heads have advanced, verify the appended history and preserve the advanced heads. Detect repair or unexplained regression before any launch. Bind the final event count and both exact heads to the maintenance receipt.
4. Use a same-volume transfer of the actual final C: store into the protected parent, after resolving both absolute roots. This carries the journal, memory and object changes after the D: snapshot. Protect the destination and transfer path first. Apply System and Administrators ownership and effective ACLs to the complete descendant tree before startup. Reserve the retired locator as a protected inactive placeholder. Any retained pre-switch copy belongs in an administrator/SYSTEM-only, read-only recovery location.
5. Run the pinned `kammi-migrate verify --v2` against the offline destination. Check success, absence of repairs and exact final main and memory heads. Keep the detailed verifier log private and record its digest and the verified head tuple in the receipt. A mismatch requires recovery of the canonical state before starting a writer.
6. From the actual ordinary author identity, verify denial on the store root, known direct object and journal paths, private logs, credentials and legacy paths. Check both read and permission-changing access. Verify the public health directory can be read and its contents cannot be changed by that identity. Verify the worker and authorized operator have only their intended access.

## Activation and acceptance

1. Start one SYSTEM writer using the protected runtime, verified store and protected writer configuration. Verify listener and projector identity, writer lock ownership, release acceptance and both exact committed heads before reopening the producer lanes. Keep the legacy launch operation inactive.
2. In the protected relay, verify that the new bearer can retrieve status. Verify that the exact retired bearer returns HTTP 401 on the verified endpoint. Record the result code only. Verify writer epoch, journal count and heads, projection convergence, scoped actor authorization, and one protected operator health check.
3. Bring up the new SYSTEM monitor, verify a fresh bounded health sample and an ordinary-reader check, then verify a scheduled repeat. Validate the production operator path and scoped clients at the new boundary. Release producer work after those checks pass.
4. Preserve the maintenance, runtime, ACL, old-token denial, cutover and health receipts. Record any endpoint absence and the elapsed maintenance window.

## Forward-safe recovery

| Failure boundary | Recovery action | Required proof |
| --- | --- | --- |
| Before the first protected writer starts | Keep the latest verified authoritative tree protected. Reconcile the transfer and start one qualified protected writer from the current tree. | Final source and destination heads and absence of a previous writer. |
| Protected writer started and a check fails | Re-enter maintenance, stop the exact active writer and record its final disk heads. Recover the runtime or task configuration against that current protected store. | One writer, current heads retained, protected bearer still enforced, ordinary direct access denied. |
| Current tree cannot open | Verify the last readable exact head, quarantine the damaged tree, and reconcile the verified recovery copy with every newer journal and object before using it. Escalate a missing committed suffix as a data recovery incident. | Proven continuity to the last committed heads before any resumed writes. |

A start of the protected writer counts as possible write admission, even when readiness checks fail. The D: snapshot remains a recovery basis. It never supersedes a later committed head. A restore rehearsal of protected production data requires an isolated, authorized execution boundary separate from the live endpoint.
