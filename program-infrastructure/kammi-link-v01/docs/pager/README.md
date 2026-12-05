# Kammi Pager v1 — P0 read-only investigation bridge

This first cut adds a private task queue and a local Codex worker. It does not use the synthetic L0 board and does not modify the Library or Notebook. The only operation class is `p0_inspect`; there is no test execution, write, restart, or intervention API.

## Flow

1. A scientist calls `pager_request` on `/mcp/pager/v1`. The server derives the requester from the authenticated token, fixes the target worker to `codex_pager_worker`, binds the request to a configured `source_scope_id` plus a digest of its canonical root/include-path set, and sets a 24-hour expiry.
2. The request is stored in a separate `pager.sqlite` database. Requests and receipts are visible only to the authenticated requesting agent. Idempotency is per stable agent identity.
3. The local foreground worker polls `/api/v1/pager/worker/claim` with its separate `pager:worker` credential. Atomic claim plus a hashed lease token prevents another worker from completing the job.
4. The worker copies only the scope's explicit `include_paths` to a temporary snapshot, skipping symlinks, VCS metadata, known secret-like paths, agent instruction files, non-text extensions, and over-limit files. It runs `codex exec` with `--sandbox read-only`, `--ephemeral`, `--ignore-user-config`, and the snapshot as its working directory.
5. The worker submits an immutable request-bound receipt: findings, source hashes, CLI version, exit status, and execution-log hashes. It does not invoke Git to inspect source-controlled configuration, so revision/dirty status are explicitly unavailable. The log and final report are also retained under the local artifact directory.

## Owner configuration

The checked-in template is deliberately empty. Empty means no source scope is authorized, so requests fail closed. The owner must make a private local copy and add an exact source root plus explicit relative include paths. Do not point a scope at a whole drive, user profile, `AppData`, secret store, protected corpus, or a directory containing material not approved for model inspection.

Example shape (replace values in a private local copy; this is not a grant):

```json
{
  "scopes": [
    {
      "scope_id": "approved-repo-source",
      "root": "C:/owner/approved/repo",
      "include_paths": ["src", "Cargo.toml", "docs/approved"]
    }
  ]
}
```

Pass that same configuration to the gateway and worker. The task request contains only the opaque scope ID and its digest, never a path. Changing the source scope changes the digest; the worker rejects a queued request if its local root/include-path configuration no longer matches the gateway binding. The worker revalidates canonical paths and rejects parent traversal and escaping symlinks.

Start the gateway with `--pager-source-scopes <private-config.json>`. Run `kammi-pager-worker --once` for a single foreground poll or omit `--once` for foreground polling. The worker token is separate from Codex's normal connector token and is stored at `%LOCALAPPDATA%/KammiLinkV01/secrets/codex_pager_worker.token` after gateway bootstrap.

## Authorization and lifecycle

- Scientist scopes: `pager:request`, `pager:read`, `pager:cancel`.
- Worker scope: `pager:worker`, bound to the server identity `codex_pager_worker`.
- `queued → claimed → running → completed`; terminal alternatives are `failed`, `cancelled`, and `expired`. A running cancellation remains `cancel_requested` until the worker confirms termination. Leases recover after worker loss, with two bounded attempts.
- P0 requests cannot specify commands, executable paths, worker identities, or permission changes. The model's instructions are not the security boundary. The source-scope configuration controls what is staged as task context, but is **not** a hard filesystem access boundary for the Codex process.
- No source scope is enabled by this patch. Existing external clients need the new endpoint and an OAuth reauthorization for the Pager scopes. The live gateway was not restarted by this change.

## Security limitation before activation

The worker stages an allowlisted snapshot and invokes Codex with its read-only sandbox. **This is not yet a confidential scope boundary:** Codex's read-only profile can still grant broad local-drive reads, so a model-directed tool may be able to inspect files outside the staged snapshot that the Windows account can read. The current cut must not be pointed at credentials, protected data, sealed evaluation material, or private source material that is not already approved for that account's Codex use. Before unattended use or any source scope with stricter confidentiality expectations, add and verify an OS-enforced isolated worker identity/sandbox that can read only the staged snapshot and required Codex runtime/auth endpoints. A task receipt records the worker's report and hashes the staged source snapshot; it is not independent reproduction or scientific authority.

## Contracts

- [Investigation request v1](request-v1.schema.json)
- [Investigation receipt v1](receipt-v1.schema.json)
- [Empty source-scope template](source-scopes.template.json)
