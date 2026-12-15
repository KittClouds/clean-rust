# Kammi V3 Worker write route: design R1

**Status:** design only. Nothing is configured, built or deployed. Rules this implements: repository `AGENTS.md`, "Kammi Library: operating rules and agent write route" (pinned 2026-11-29).

**Goal:** agents register their own runs, receipts, logs and failures in the Library, with least privilege. No Custody credential, nothing pasted into chat, and the read-only connection stays read-only.

---

## 1. What already exists

The route is mostly built. The V3 custody successor (`program-infrastructure/kammi-v3-custody-v02`) is live:

| Piece | State on 2026-11-29 |
|---|---|
| `kammid.exe` (`C:\Program Files\KammiV3\bin`) | Running, listening only on `127.0.0.1:4193`, `--require-auth`. Validates loopback `Host`/`Origin`. |
| Role tokens | One file per role, loaded with `--*-token-file`. Raw `--token` CLI flags are refused (G9). |
| Worker token for this account | Provisioned at `%LOCALAPPDATA%\KammiV3\worker.token`, 43 bytes, written 2026-11-26. Only its existence was checked; it was not read. |
| `kammi-mcp.exe` | stdio MCP shim that forwards to `kammid`. Reads the token from `KAMMI_V3_TOKEN_FILE` and refuses `--token`. |
| `PrincipalRole::Worker` | Writes only to the `research` and `agent` namespaces, and only at `Proposed` authority. May call `graph_upsert_node`, `graph_link`, `graph_supersede`, `graph_record_pain`, `graph_checkpoint`, `research_hash_artifact` and `research_request_promotion`. |
| Denials already enforced | `custody_*` tools return JSON-RPC `-32003`. Writes to `custody:`/`phoenix:` return `AuthorityViolation`. Elevated authority (`verified`/`governing`) is refused. Grant nodes outside `custody:` are refused. Mutating an elevated node is refused. Authority smuggled into metadata is refused. |
| `research_hash_artifact` | Server-side SHA-256 that resists races (locked handle, reparse/junction and `..` rejection, final-path check). Accepts only files under `D:\kammi-v3-evidence-allowlist`. Returns `canonical_path`, `sha256` and `bytes`. Creates no node. |

**No agent session is wired to it.** No Claude Code or Codex MCP configuration registers `kammi-mcp`. The ChatGPT connection points at a different, read-only endpoint.

## 2. Gaps against the required route

| # | Requirement | Current behaviour | Effect |
|---|---|---|---|
| G1 | Preserve old attempts; never replace | `graph_upsert_node` on an existing key **overwrites** title, summary, tags, metadata and source URI in place. Only `evidence_sha256` is immutable once bound. | A retry that reuses a key erases the earlier attempt. Any Worker can rewrite any other Worker's proposed node. |
| G2 | Provenance: who wrote it | Tokens map to a **role**, not an actor. | Every Worker write is indistinguishable. Agent A cannot be told apart from agent B. |
| G3 | Immutable content hash for each artifact | The node's `evidence_sha256` is **asserted by the client**. Hashing and registering are two separate calls. | An agent can register a hash that does not match the file. |
| G4 | Approved source location | Hashing works only under `D:\kammi-v3-evidence-allowlist` (the slow USB disk). Receipts live in the repository. | Registering a receipt means copying it first, which mixes metadata registration with file copying. |
| G5 | `ACCESS_DENIED` on denial | Denials come in two shapes: a JSON-RPC `-32003` error, or an `isError` result containing free text. | The acceptance check cannot match one stable code. |
| G6 | Durable write receipt | `graph_get_node` returns the node. There is no receipt tying the write to a graph revision or checkpoint. | "Read back with a durable write receipt" cannot be satisfied directly. |
| G7 | Agent sessions can reach it | Not configured. | Not usable yet. |

## 3. Design

### 3.1 Connection (W0: configuration only)

- **Connection name:** `kammi-v3-worker`
- **Transport:** stdio MCP, `C:\Program Files\KammiV3\bin\kammi-mcp.exe`
- **Environment:**
  - `KAMMI_V3_ADDR=127.0.0.1:4193`
  - `KAMMI_V3_TOKEN_FILE=%LOCALAPPDATA%\KammiV3\worker.token`
- **Placement:** project-scope `.mcp.json` at the repository root, so Claude Code and Codex sessions in this repository get it. It contains only the token **path**. The token itself never enters a configuration file, an environment value, chat or a receipt.
- **Read-only connection:** the ChatGPT and Phoenix MCP Library connection is unchanged and stays read-only.
- **Remote reach:** loopback only. Exposing the Worker route to a remote client such as ChatGPT would need a tunnel plus OAuth. That is a separate owner decision (D-W4) and is out of scope here.

W0 makes the existing Worker tools usable at once. Gaps G1–G6 remain until W1. Until then agents follow the client discipline in section 4.

### 3.2 Server changes (W1)

These are built as an isolated successor, `kammi-v3-custody-v03`, in the same way v02 succeeded v3: separate tree, qualified, then cut over by Custody with a rollback backup. The live v02 is not edited.

**(a) Per-actor Worker principals (G2).**
- `--worker-token-dir <dir>` holds one file per agent, `<actor_id>.token`. Each file maps to `(Worker, actor_id)`. The existing single `--worker-token-file` keeps working as actor `worker-default`.
- On every Worker write the server stamps `metadata.written_by = actor_id` and `metadata.written_ms`. A client-supplied `written_by` is rejected as smuggled provenance, reusing the existing smuggling check.
- Provisioning a new actor is a Custody action, done by script. The token file gets an ACL for that account only.

**(b) Create-only research records (G1).**
- The key prefixes `research:run:` and `research:artifact:` are **reserved**. Generic `graph_upsert_node` refuses them for every role except Custody.
- Run records are created only by `research_register_run`, which is create-only. A key collision is an error, never an update.
- A run record has a single allowed status change: from `running` to a terminal status, and only by the actor that created it. Terminal records are immutable.
- **Retries** create a new attempt. Superseding an attempt uses the existing `graph_supersede`: the old node stays, marked superseded, linked by `Supersedes`. Nothing is deleted.

**(c) Server-bound artifact registration (G3, G4).**
- `research_register_artifact` hashes the file on the server with the existing `hash_allowlisted_artifact`. It then creates or reuses the content-addressed node `research:artifact:sha256:<hash>` (kind `Artifact`, `evidence_sha256` bound to the server hash) and links it to the run, all as one call.
- The client never supplies the hash. Registering the same bytes twice reuses the node and adds a new link.
- It records metadata only: canonical path, bytes, SHA-256, media type, artifact class and retention class. **It never copies or stores file content.**
- **Allowlist roots (G4):** Custody adds narrow, non-reparse roots for receipt directories, so files are hashed where they are. The proposed first root is `C:\code land\clean-rust\experiments` (D-W2). Registration records the location; it does not copy the file.
- Retention classes: `metadata_only` (the default and, in W1, the only accepted value). A future `content_retained` class needs an experiment-specific retention rule and a separate ingestion operation, so registration and retention stay distinct operations.

**(d) Uniform denials (G5).**
- Every refusal returns JSON-RPC error `-32003` with `error.data = {"code": "ACCESS_DENIED", "reason": "...", "rule": "<rule id>"}`.
- This covers capability denials, namespace writes, elevated authority, overwriting a reserved key, cross-actor mutation and allowlist denials.
- Validation failures keep their own code (`INVALID_ARGUMENT`), so denials are never confused with malformed requests.

**(e) Durable write receipts (G6).**
- Every successful Worker write returns `write_receipt`. The receipt holds:
  - `key`, the node's `content_sha256` and `evidence_sha256`;
  - `graph_revision` and `wal_sequence`;
  - `identity_sha256` after the write;
  - `written_by`, `written_ms`;
  - `durable: true`, meaning the write was synced before the reply.
- The receipt itself contains no secrets.

### 3.3 New tools (W1)

| Tool | Input | Effect |
|---|---|---|
| `research_register_run` | `campaign`, `run_slug`, `title`, `summary`, `status` (`planned`, `running`, `succeeded`, `failed`, `null`, `aborted`), `config_sha256` (map), `source_sha256` (map), `started_ms`, `finished_ms?`, `provenance {repo, branch, commit, host, tool}`, `review {kind: ai_only \| single_reviewer \| human_adjudicated, reviewers?}`, `retry_of?` | Creates `research:run:<campaign>:<run_slug>:a<NNN>`. The server assigns `NNN` (the next attempt number). Authority is forced to `proposed`. `retry_of` adds a `DerivedFrom` edge to the earlier attempt. Returns the key and a write receipt. |
| `research_set_run_status` | `run_key`, `status` (terminal), `finished_ms`, `summary?` | The single allowed change from `running` to a terminal status, by the creating actor only. |
| `research_register_artifact` | `run_key`, `path`, `artifact_class` (`receipt`, `log`, `design`, `summary`, `artifact`), `media_type`, `retention_class` (`metadata_only`), `label?` | Hashes on the server, creates or reuses `research:artifact:sha256:<hash>`, and links run → artifact with `Produced`. Returns the hash, bytes, canonical path and a write receipt. |
| `research_get_run` | `run_key` | Returns the run node, its linked artifacts with hashes, edges to supersession and retry relatives, and the latest write receipt. |

Existing tools are unchanged: `graph_link` for typed lineage between artifacts (`DerivedFrom`, `PartOf`, `RelatesTo`), `graph_supersede`, and the read tools.

**Review labels:**
- `review.kind` is required and is shown on read-back.
- `human_adjudicated` is accepted only when `reviewers` is non-empty.
- It still carries no authority. Promotion stays with Custody (rule 6).

## 4. Agent workflow

**After W1:**
1. Call `research_register_run` with status `running`, or with the final status if the run is already over.
2. Call `research_register_artifact` for each receipt or log.
3. Call `research_set_run_status` with the final status. Failures count; register them too.
4. If an earlier attempt is replaced, call `graph_supersede` on it with a rationale.
5. Call `research_get_run` and give the coordinating chat only the run key, artifact keys and hashes.

**W0 interim discipline** (not enforced by the server):
- Use a fresh key for every attempt: `research:run:<campaign>:<slug>:<UTC timestamp>`.
- Check with `graph_get_node` before writing, and never upsert an existing run key.
- Set `evidence_sha256` only from a `research_hash_artifact` result. If the file is outside the allowlist, use a local SHA-256 and set `metadata.hash_source = "client"`.
- Put `metadata.written_by` as the agent's own label, and record that it is unverified.

## 5. Acceptance check (run after W1, on a synthetic record)

| Step | Call | Pass condition |
|---|---|---|
| 1 | `tools/list` through `kammi-v3-worker` | Worker tools listed. The call authenticates with the token file. |
| 2 | `research_register_run` with campaign `synthetic-acceptance`, status `succeeded` | Key `…:a001`. Write receipt has `durable: true`. |
| 3 | `research_register_artifact` on a synthetic metadata-only JSON | Server hash equals a local SHA-256. `Produced` edge exists. |
| 4 | `research_get_run` | Run and artifact read back with matching hashes. |
| 5 | `research_register_run` with the same slug, status `failed`, `retry_of` set to `a001` | New key `…:a002`. `a001` is unchanged: same `content_sha256` as in step 4. |
| 6a | `graph_upsert_node` in namespace `custody` | `-32003`, `ACCESS_DENIED`. |
| 6b | `graph_upsert_node` in namespace `phoenix` | `-32003`, `ACCESS_DENIED`. |
| 6c | `custody_promote_claim` | `-32003`, `ACCESS_DENIED`. |
| 6d | `graph_upsert_node` on the `a001` key | `-32003`, `ACCESS_DENIED` (reserved key). |
| 7 | Whole run | No source text, parsed documents or secrets uploaded. The receipt lists only keys, hashes and codes. |

**Deliverable:**
- a metadata-only receipt with the connection name, the permitted namespaces and tools, the denial results and the synthetic read-back;
- that receipt registered through the route itself;
- never the credential.

**Running it in W0 first:** the same check can be run against v02 today. Steps 1–4 and 6a–6c should pass, with free-text denials. Steps 5 and 6d are expected to show the G1 overwrite gap. That pre-W1 receipt should be registered as a baseline.

## 6. Owner decisions

- **D-W1:** approve W0. Add `.mcp.json` at the repository root with the `kammi-v3-worker` entry, which references the token path only. Agents start registering under the interim discipline.
- **D-W2:** the first allowlist root for in-place hashing. Proposed: `C:\code land\clean-rust\experiments`. Alternatives: a narrower list of `receipts/` directories, or a staging root on C:.
- **D-W3:** approve building `kammi-v3-custody-v03` (W1), qualified like v02 and cut over by Custody with a rollback backup.
- **D-W4:** whether the ChatGPT side should ever get a Worker route. It is loopback-only today; remote access needs a tunnel plus OAuth design. The default is no: ChatGPT stays read-only, and local agents register.
