# Agent rules for this repository

## Kammi Library: operating rules and agent write route

Pinned by the owner on 2026-11-29. These rules apply to every agent working in this repository.

### Purpose

Agents register their own run artifacts and results directly in the Library, failures and logs included. Research publication stays separate from custody actions that carry authority.

The Library should support routine, traceable research. Agents should not need to send their files to a coordinator, or ask the owner to approve each ordinary run.

### Rules for agents

1. **Use the Library directly.** If you produced a run, register the run and its artifacts through your authorized write route. Then return short references and hashes to the coordinating chat. Do not send complete logs, source files or artifact bundles to another agent when the Library can accept them directly.
2. **Register failures as well as successes.** Keep failed, null, superseded and successful attempts. Give each attempt its own stable run identity. Never overwrite an earlier result to make the latest run look clean.
3. **Keep evidence and authority separate.** Ordinary research results are proposed evidence. Registering an artifact does not verify it, promote it, grant execution authority or authorize production use.
4. **Use the least-privileged route that fits.** Routine `research:` and `agent:` records use the existing Worker-level write capability. Custody access is only for actual custody records, authority promotion and grant issuance.
5. **Respect the retention class.** A metadata-only registration stores identifiers, paths, sizes, hashes, status and provenance. It does not store source text or parsed payloads. Keep source files, parsed documents, mention surfaces and model outputs only when the experiment's explicit retention rule allows it.
6. **Label review honestly.** You may register AI-only or single-reviewer results as exploratory evidence. Do not describe them as human-adjudicated or independently verified unless that review actually happened.

### Credentials

- Never ask for credentials in chat, and never paste, print, log or store them. That includes `KAMMI_TOKEN`, `phoenix_native.token` and OAuth secrets.
- Do not create or distribute a Custody credential for routine research registration.
- The read-only Library connection (Phoenix MCP) stays read-only. Do not try to write through it.

### Write route (requested, not yet confirmed available)

The V3 source already defines a Worker role:
- It may write to the `research` and `agent` namespaces.
- It may call `graph_upsert_node`, `graph_link` and `graph_supersede`.

Agent sessions are to get a managed, authenticated Worker write connection, or an equally narrow MCP route.

**The route must let an agent:**
- Create a unique proposed research run record. The record holds a title, summary, status, source and configuration hashes, timestamps and provenance.
- Register metadata for each receipt, artifact and log: its immutable content hash, byte length, media type and approved source location.
- Link artifacts to their run record with typed lineage edges.
- Read back the created record. The read-back returns its canonical key, artifact references, content hashes and a durable write receipt.
- Keep old attempts when a run is retried, instead of replacing them.

If the graph writer cannot register file artifacts or their locations, expose the approved artifact-ingestion path to agents as a separate operation. Registering metadata stays distinct from copying or retaining file contents.

**The Worker route must deny:**
- writes to the `custody:` and `phoenix:` namespaces;
- custody grant operations;
- authority promotion.

These stay reserved for the authorized Custody process.

### Acceptance check for the route

Run this using a clearly labelled synthetic record:

1. Authenticate through the managed Worker connection.
2. Register one proposed `research:` run record and one metadata-only receipt.
3. Link the receipt to the run.
4. Read both back with matching hashes.
5. Register a failed synthetic attempt without replacing the successful attempt.
6. Receive `ACCESS_DENIED` for a custody write and for a Phoenix namespace write.
7. Finish without uploading source text, parsed documents or secrets.

Return the connection name, the permitted namespaces and tools, the denial results and the synthetic read-back receipt. Never return the credential itself.

### Current route status (2026-12-02)

- **Live local V03:** From any client running under the owner's Windows account, use `C:\Program Files\KammiV3\local-agent-v03\kammi.exe`. Run `library doctor` to check access, `library register --manifest <path>` to file a run with its receipts, and `library receipt <run-key>` to check the result. Set a local MCP client's command to the same executable with arguments `library`, `mcp` if you want native tools. Use the CLI from a running session whenever its tool list lacks the writer. The local connection uses the Windows sign-in.
- The server authorizes `local-owner` for proposed research and stamps the observed application on registrations. Application attribution comes from the process evidence Windows supplies. `inferred_name_only` and `application_unknown` are valid provenance values and do not prevent registration. Use `produced_by` in manifest provenance when the agent doing the work differs from the app filing it.
- The daemon can hash eligible artifacts in place under `C:\code land\clean-rust\experiments` and `D:\kammi-v3-evidence-allowlist`. The file must pass the existing artifact checks and exclusions.
- The live Local V03 smoke verified attempt creation, a linked failed retry, server-computed artifact hash, read-back, and rejection of custody and Phoenix writes. See `program-infrastructure/kammi-v3-worker-route-v01/receipts/LOCAL_AGENT_PERMISSIONS_CUTOVER_VERIFY_R05.json`.

- **Legacy compatibility:** Codex has the `kammi_v3_worker` MCP server in `%USERPROFILE%\.codex\config.toml`. It is `kammi-mcp.exe` → `127.0.0.1:4193`, with the Worker token referenced by path.
  - V02 **can overwrite an existing key**. Every run must use a fresh, never-reused key, for example `research:run:<campaign>:<slug>:<UTC timestamp>`. Check with `graph_get_node` before writing.
  - Hashing works only under V02's allowlist. For files elsewhere, record a local SHA-256 with `metadata.hash_source = "client"`.
- **Claude Code legacy compatibility (owner override, 2026-11-30):** the same `kammi_v3_worker` server is registered at user scope in `%USERPROFILE%\.claude.json`.
  - The tools appear in new Claude Code sessions.
  - A session already running before the change can drive the same binary over stdio.
  - The V02 rules above apply unchanged: fresh keys, check with `graph_get_node` first, snake_case edge kinds (`produced`, `part_of`, `derived_from`, `relates_to`).
- **ChatGPT (D-W7, 2026-11-29):** `program-infrastructure/kammi-v3-research-writer-gateway` is built and synthetically qualified as a candidate. It exposes only `writer_whoami`, `register_run`, `set_run_status`, `get_run`, `register_submitted_artifact` and `link_artifacts`; external JSON bodies are hashed and discarded, with metadata-only persistence. It never reuses the Scientist 1 identity or the local Worker token. It is not deployed or exposed. D-W5 V03 cutover/token provisioning and the separate ingress/OAuth decision remain prerequisites to native ChatGPT access. See its README and `receipts/DW7-SYNTHETIC-QUALIFICATION-v01.json`.

### If your session has no Worker write route

Try the local V03 CLI first. If the session cannot run it and has no other authorized write route:
- Prepare a dry-run-by-default registration script that reads credentials only from the environment and never echoes them. One example is `experiments/phoenix-forge-lane-a-20261127/scripts/Register-ForgeFicEvidence.ps1`.
- List the files and their SHA-256 hashes in your handoff.
- Say that registration is pending. Do not claim it happened.
