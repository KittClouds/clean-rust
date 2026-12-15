# Kammi Library permissions for a personal workstation

Proposed architecture · 2026-12-02 · design for implementation

## Owner experience

An agent running under the owner's Windows account can read shared research and register its own work immediately. A new agent needs neither enrollment nor a Library credential. The Library automatically records the application it observed, the registration session, and the evidence for that attribution. An unfamiliar application gets the same research capability on its first run.

Install one command on PATH. A shell-capable agent can use it directly. An MCP host can launch the same installed program in stdio mode. Configure the command once in hosts that require an MCP entry. New chats inherit the host setup. The CLI remains usable when a host omits MCP tools from a conversation.

Proposed entry points:

    kammi library whoami
    kammi library search "FPI second pass"
    kammi library register --manifest .\run.json
    kammi library receipt <registration-id>
    kammi library mcp

The manifest describes the campaign, attempt, outcome, summary, file paths, retention class and any retry relationship. The CLI generates and persists a nonsecret request ID beside the run on first submission. Doctor output distinguishes command discovery, connection, Windows account admission, attribution and artifact eligibility. For an unfamiliar host the expected result is “ready · local agent, application unknown.”

## Where to put it

    Codex / Claude Code / OpenCode / Antigravity / T3 Code / other local tools
                → shared CLI or stdio MCP adapter
                → local Windows named pipe in kammid
                → research operations → V3 graph, artifact metadata and receipts

Use the existing daemon and a thin adapter. Make the daemon the point that admits the caller and stamps the receipt. Add a local principal constructor beside the existing network principal constructor. Both call the existing research handlers. Extend the graph research module for transactional submission and provenance. The permanent Library gateway continues to provide its existing search and indexing functions. For the local read surface, share the existing authorized research reader/query implementation or delegate to an explicitly local read capability in the gateway. Never forward the local writer capability over HTTP. Graph readback is immediately available after a successful commit. Full-text discovery follows the indexer's own freshness signal. Expose those as separate receipt fields.

R2 documents the shared V02 Worker token, its overwrite hazard, and the V03 candidate's per-agent token directory, create-only attempts, artifact hasher and durable receipts. The FPI registration demonstrated why assigning one credential per product still misses the workflow: a prepared CLI and an authorized MCP connection can exist on the same machine yet be undiscoverable to each other. Build on V03's write semantics. Implement the local transport inside the daemon so an adapter never needs to open a Worker token file.

Source entry points relative to the repository:

- `program-infrastructure/kammi-v3-worker-route-v01/WORKER_WRITE_ROUTE_DESIGN_R2.md`
- `program-infrastructure/kammi-v3-custody-v03/crates/kammid/src/main.rs`
- `program-infrastructure/kammi-v3-custody-v03/crates/kammi-v3-mcp/src/lib.rs`
- `program-infrastructure/kammi-v3-custody-v03/crates/kammi-v3-graph/src/research.rs`

## Permission decision

| Caller or action | Decision |
|---|---|
| Local process admitted under the configured owner SID | Search shared research, inspect records and lineage, read eligible artifacts, create proposed research attempts, attach eligible metadata and append provenance through typed operations. |
| Unknown app, generic shell, opaque launcher | Same permissions. Preserve uncertainty in the receipt. |
| Network client, browser page, tunnel or remote MCP connector | Use its existing remote identity and scopes. A local proxy handling remote requests cannot use this path on their behalf. Run network-facing services under separate service SIDs/accounts excluded from local-owner admission before enabling this path for deployments that expose those services. |
| Private notebooks, sealed material, custody, scorer, grants, authority promotion, production publication | Existing specialized routes and policies govern these actions. The local research API has no generic graph mutation or privilege selection. |

The deliberate trust decision is that software running as the owner can contribute proposed research. A process label cannot distinguish a trustworthy program from a hostile program running as the same user. Agents sharing that user can also see ordinary files accessible to that user. OS account separation is necessary wherever enforced confidentiality between processes is required. No ordinary contributor needs that separation to publish shared research.

Use a local-only named pipe with remote clients rejected and an explicit DACL for the owner and service. Set individual client read/write rights so a client cannot create server instances. Validate the effective client SID from the connection during handshake, then revert impersonation immediately. Protect the server endpoint against pre-creation and have the adapter verify the expected service process before sending paths or metadata. SID admission failure denies the operation. Missing application metadata only lowers attribution confidence. The owner SID is installed once as configuration and is not a secret. [Windows named pipe security](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights)

## Fingerprint and authorship

1. On each pipe connection, capture the OS-reported client PID, process creation time and executable identity. Resolve a bounded chain of live parent processes through wrappers such as the Kammi adapter, PowerShell and Node. Check creation times to reject reused PIDs. Record the immediate peer separately from the inferred host. A shared MCP host can serve several chats.
2. Recognize hosts through versioned rules using package identity, executable metadata, signer or a corroborated launcher entry point. A generic interpreter or filename alone is insufficient for a high-confidence match. Support aliases for T3 Code, Antigravity, OpenCode, Codex and Claude Code as fixtures are captured. Unrecognized, ambiguous and inaccessible chains are valid results.
3. Give each installation a nonsecret random ID. Keep a stable application family label across updates, a version-specific fingerprint from canonical versioned evidence, and a daemon-issued connection ID. Cache executable digests by file identity and change metadata. A reconnect gets a new connection ID. Use a client-supplied chat or model label only as optional, declared context. A model behind an editor cannot reliably be inferred from the editor process.
4. Store the Windows principal as the authorization principal and the observed application as provenance. Suggested receipt fields include `registered_by.principal`, `observed_app`, `attribution_basis`, `confidence`, `app_build_fingerprint`, `session_id` and `rules_version`. Keep any manifest-declared `produced_by` separate. If Codex files a result produced by another agent, both roles stay legible. Do not retain raw command lines, environment contents, host serials or prompt text. No biometric or hardware fingerprint is needed. [Windows pipe client PID](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-getnamedpipeclientprocessid)

Illustrative registration receipt excerpt:

    {"registered_by":{"principal":"local-owner","observed_app":"codex",
      "attribution_basis":"launcher_ancestry","confidence":"inferred",
      "session_id":"<server-issued>","rules_version":1},
     "produced_by":{"label":"claude-code","basis":"manifest-declared"},
     "authority_status":"proposed","retention":"metadata_only"}

## Writes, retries and file access

- Make a completed run a single manifest submission. Server-stamped time, registrar and evidence hashes are reserved fields. Existing V03 per-writer ownership checks should bind to the local account principal. App labels are audit fields. For long jobs, use the same principal to append status events and finalize once. Earlier records and attributions survive.
- Within a single writer transaction, allocate the attempt, attach artifacts with typed input/output relationships, record the fingerprint, bind the request ID to a canonical manifest digest and commit the receipt. If the current stores cannot commit atomically together, use a durable intent journal, deterministic node/edge IDs and replay. Expose a completed receipt only after both stores are durable. At retry, identical request and file digests return the original receipt. Changed content under the same ID returns a conflict. A new experimental attempt gets a fresh ID with an explicit predecessor. Identical content may recur in several attempts with distinct attachment paths and roles.
- Reuse the handle-based artifact hasher and exclusions. Configure the actual experiment and run-output directories once, including eligible outputs on D:. Hash only files individually listed for registration. Directory eligibility does not opt the directory into content indexing. Preserve metadata-only manifests for large outputs. For an eligible path outside server hash roots, support an explicit client-digest reference with its origin visible. Enforce restricted categories on references as well. Search and file reads continue to enforce their own scope.
- Preserve all existing records and historical actor stamps. Store supplementary attribution or corrections as linked events. The owner can disable local research writes once for the machine. Re-enabling them requires no per-agent reconfiguration.

## Delivery and acceptance

1. Implement against a scratch V03 store. Add pipe admission, shared handlers, CLI and MCP discovery, then receipt attribution and idempotent submission. Keep the live service on its existing route during development.
2. Run from fresh sessions of each installed named host, a generic PowerShell session and an unrecognized client. Record actual app label, evidence basis and outcome. Include wrapped CLIs, two concurrent chats, a host upgrade and a launcher that exits early. Pass requires successful registration and honest attribution in every supported path. Count recognizable hosts separately from successful writes.
3. Replay the FPI-shaped workload with synthetic fixtures. Preserve the pre-scoring failure, successful rerun, predecessor link and 12 attachment references. Read back every hash and role. Run two concurrent identical requests, interrupt a commit, restart, retry and verify one durable receipt per submission. Test an accepted research read through both entry points and observe index visibility separately.
4. Exercise a different Windows account, a remote client, forged actor fields, an excluded artifact and a custody write. Verify admissions and denials. Inventory the live gateway's actual service identity and ensure remote routes cannot dispatch the local adapter. Measure new-connection identification cost, cached cost, registration latency and idle overhead.
5. Package the CLI on PATH and one shared command definition for MCP hosts. Switch routine clients after scratch readback and rollback rehearsal. Keep existing token routes during transition for compatibility. Retire each legacy route only after its consumers have moved and audit history remains readable. Roll back by disabling the listener and restoring the prior client entry points. Verify any storage migration against a backup before deployment.

Acceptance from the owner's perspective: a newly installed agent can file a failed or successful run from a fresh chat, retrieve its receipt, and find the shared record without asking anyone for credentials. The receipt says which application registered it whenever Windows supplied enough evidence.
