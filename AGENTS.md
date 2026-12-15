# Agent rules for this repository

## The Library: operating rules and agent write route

Pinned by the owner on 2026-11-29. These rules apply to every agent working in this repository.

**Owner, 2026-12-12: the Library is now ORRÆNIX Workbench R02. Kammi V3 is retired.** Do not register through the Kammi V3 CLI, the `kammi_v3_worker` MCP server or the V3 writer gateway, even where an older handoff, script or receipt in this repository says to.

### Purpose

Agents register their own run artifacts and results directly in the Library, failures and logs included. Research publication stays separate from custody actions that carry authority.

The Library should support routine, traceable research. Agents should not need to send their files to a coordinator, or ask the owner to approve each ordinary run.

### Rules for agents

1. **Use the Library directly.** If you produced a run, register the run and its artifacts through your authorized write route. Then return short references and hashes to the coordinating chat. Do not send complete logs, source files or artifact bundles to another agent when the Library can accept them directly.
2. **Register failures as well as successes.** Keep failed, null, superseded and successful attempts. Give each attempt its own stable run identity. Never overwrite an earlier result to make the latest run look clean.
3. **Keep evidence and authority separate.** Ordinary research results are proposed evidence. Registering an artifact does not verify it, promote it, grant execution authority or authorize production use.
4. **Use the least-privileged route that fits.** Routine run records are written with the Workbench agent identity, which can write the Notebook domain only. Custody records, authority promotion and grants are not routine registration and need the owner.
5. **Respect the retention class.** A metadata-only registration stores identifiers, paths, sizes, hashes, status and provenance. It does not store source text or parsed payloads. Keep source files, parsed documents, mention surfaces and model outputs only when the experiment's explicit retention rule allows it.
6. **Label review honestly.** You may register AI-only or single-reviewer results as exploratory evidence. Do not describe them as human-adjudicated or independently verified unless that review actually happened.

### Credentials

- Never ask for credentials in chat, and never paste, print, log or store them. That includes `KAMMI_TOKEN`, `phoenix_native.token` and OAuth secrets.
- Do not create or distribute a Custody credential for routine research registration.
- The read-only Library connection (Phoenix MCP) stays read-only. Do not try to write through it.

### Route: the Workbench stdio MCP adapter

If your tool list already has the `orraenix_*` tools (Codex: the `orraenix-workbench-r02` server), use them. Otherwise start the adapter and speak MCP (JSON-RPC, one message per line) on its stdin and stdout:

```powershell
python -I -B "D:\orraenix-workbench-r02\workbench.py" "D:\orraenix-workbench-r02\orraenix-workspace.exe" "D:\orraenix-workbench-r02\website-agent.json"
```

- `website-agent.json` is the agent identity: it reads the `library`, `notebook`, `foxglove` and `agent` domains and writes `notebook` only.
- Do not use `local-owner.json`. It can write every domain.
- Records registered under Kammi V3 (`research:run:...`) are readable in the `library` domain.

### Registering a run

Use a shared Notebook metadata document for each attempt. Finish registration through the governed ORRÆNIX Library route below. The registrar publishes proposed evidence only. Agents keep their existing permissions.

1. **Name it:** `local_id` = `research-run-<campaign>-<slug>-a<NNN>`. A retry gets the next number. Never reuse one.
2. **Check it is free:** `orraenix_record_current` (`domain: notebook`). An absent record reads as `RESOURCE_UNAVAILABLE_OR_DENIED`.
3. **Write it:** `orraenix_document_publish` with `domain: notebook`, `local_id`, `title`, `operation_id`, `text` and `shared: true`. After an uncertain write, retry with the same `operation_id` and arguments.
4. **Read it back:** take `current_revision_id` and `payload_length` from `orraenix_record_current`, then call `orraenix_source_read` with `length` equal to `payload_length` (a longer request fails with `RANGE_OUT_OF_BOUNDS`; the maximum is 16384, so keep records shorter). Check that the text is what you sent and that its SHA-256 equals `payload_digest`.
5. **Register** terminal attempts with `orraenix_library_register`. Supply `operation_id` (fresh for each batch), `campaign`, `attempt`, `status` (completed, failed, partial, null, aborted or superseded) and `sources` (1–15 objects with Notebook `local_id` and `revision_id`). Use 1–64 ASCII letters, digits, dots, underscores or hyphens for the first three identifiers. Keep submission JSON under 4096 UTF-8 bytes. Use only current shared revisions. Map succeeded to completed.
6. **Verify** the Library receipt has `verified: true`. Check every returned Library record with `orraenix_record_current` against its revision, commit and corresponding SHA-256. Report the run key, commit and hashes. A Notebook receipt alone leaves Library registration pending.

The enrolled native Workbench profiles queue Library registrations before delivery. A `queued` receipt with `verified: false` is pending. The local scheduled task retries automatically while signed in. Preserve the operation ID and exact arguments for status checks. If a call never reached the host, resend it unchanged when connected. Private, revoked, invalid or stale sources require review. Ordinary Notebook edits are outside this queue.

If your catalog lacks the dedicated tool, use the same registration through `orraenix_document_publish` in notebook with `shared: true`, title `Library registration`, the same registration operation ID and local ID `library-request-<operation_id>`. Set text to compact JSON of the registration arguments without operation_id, recursively sorted by key, UTF-8 without ASCII escaping. On uncertain delivery replay identical arguments with the same operation ID. Never create a second attempt just because delivery failed. See `program-infrastructure/orraenix-library-v01/README.md`.

The text states: campaign, run, attempt, status (planned, running, succeeded, failed, null or aborted), authority (`proposed`), retention, review kind and reviewers, who produced it, a short summary, and for each artifact its path, byte length and SHA-256 computed by you (label it client-computed). Link related runs by their `local_id` or V3 run key. A working example is `experiments/grimoire-gr04-abstraction-forge-v01/manifests/library/WORKBENCH-RECORD-A0.md`.

### If you cannot reach the Workbench

- List the files and their SHA-256 hashes in your handoff.
- Say that registration is pending. Do not claim it happened.
- Do not fall back to Kammi V3.
