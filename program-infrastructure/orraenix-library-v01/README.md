# ORRÆNIX governed Library registration v1

Live agent guide in Notebook `orraenix-library-registration-guide-v01`. The hosted and local Python adapters advertise `orraenix_library_register`. The native document route works with older catalogs and the Gemini bridge where Notebook writes are admitted.

```json
{
  "campaign": "example",
  "attempt": "a001",
  "status": "completed",
  "operation_id": "example-a001-b01",
  "sources": [{"local_id": "replace-me", "revision_id": "replace-with-current-revision"}]
}
```

See the repository AGENTS.md for the document route and exact readback steps. Each batch produces its own run and one linked metadata record per Notebook source. Use distinct operation IDs across agents sharing a principal. Include individual file hashes, sizes and approved locations in the referenced Notebook inventories. Source hashes cover Notebook bytes. No file upload or independent file attestation takes place.

## Commit boundaries

The caller needs Notebook write and Library read access. The reserved request must reference current shared working or proposed Notebook evidence at validation. The registrar submits only generated research records as proposed, with qualification HOLD. Author and submitter use authenticated principal IDs. Agents sharing a principal should include producer and reviewer details in the Notebook inventory. No automatic promotion or arbitrary Library mutation is exposed.

The shared request and atomic Library batch are separate commits. The receipt verifies every Library revision by digest, commit and proposed lifecycle. The Python adapter repeats the identical keyed call once on transport failure or -32000. Never infer rollback from an error.

## Offline registration

On the enrolled website and Gemini profiles the native worker commits a SQLite intent before attempting publication. A queued receipt carries `verified: false`. Replay the exact same arguments for status. A different body under the same operation ID conflicts. Every delivery rechecks current authority and evidence. Stale, invalid and denied submissions stop. Resolve the cause and use a fresh operation for corrected evidence. An already verified operation still requires access for readback.

The user-level Windows task `ORRAENIX-Library-Outbox-v01` runs drain.py each minute while signed in. Each profile has its own .outbox.sqlite beside the host JSON. The SHA-256 in .outbox.pin binds the host config. A deliberate configuration change requires review of pending rows before updating that pin. Jobs reserve 90 seconds for delivery. Retry delays grow from 5 to 300 seconds plus the polling interval. Each pass takes up to 32 due jobs per profile. At 4096 pending jobs new requests fail. Inspect counts with `SELECT state,count(*) FROM jobs GROUP BY state` in read-only mode. Terminal rows retain identity, request digest and disposition with the commit ID on success. Request bodies are cleared logically. No manuscript or Notebook payload is spooled.

This protects submissions that reach the native worker and are durably accepted. A disconnected remote client cannot enqueue a request that never reaches the host. Reuse the original operation ID if acknowledgment is missing. Ordinary Notebook drafts are outside this queue.

Run check_outbox.py for the isolated recovery exercise. stage_outbox.py expects the original registration release on disk. activate_outbox.ps1 switches the pinned files. Before rollback inspect pending work, disable the scheduled task, restore via activate_outbox.ps1 -Rollback and reload the hosted worker. Keep the outboxes for recovery. Never redirect a pending queue to another actor.

## Verification and recovery

Use Python with -B. verify.py checks the prepared isolated fixture, permission rejection, replay, conflicts and native catalog names. check_recovery.py drops successful replies in that fixture and tests stale rejection. The frozen live adapter baseline and release are under D:/orraenix-library-r01/previous and release. stage.py expects the original live hashes and the locked release build in D:/orraenix-r01-workspace-target. The source uses sibling foundation crates. provision_registrar is an owner-only deployment step, never an agent tool.

activate.ps1 -Rollback checks installed hashes and restores the three previous files with per-file replacement. Reload the supervised tunnel worker and reconnect IDE clients after rollback. Existing evidence and the registrar membership persist. Deactivate the dedicated service separately through owner membership controls if retiring the route. No V3 dependency.
