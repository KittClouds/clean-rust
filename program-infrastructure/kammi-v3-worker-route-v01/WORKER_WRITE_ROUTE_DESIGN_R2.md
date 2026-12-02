# Kammi V3 Worker write route: design R2 (owner decisions applied)

**Supersedes:** `WORKER_WRITE_ROUTE_DESIGN_R1.md` (kept unchanged).
**Date:** 2026-11-29.

| Decision | Owner answer | State |
|---|---|---|
| D-W1 | Local Worker connection: yes, in Codex `config.toml`, token by path | **Done** (against live V02) |
| D-W2 | Hash root `C:\code land\clean-rust\experiments`, with explicit exclusions | **Implemented and qualified in V03** |
| D-W3 | Build V03 beside V02 and prove the five properties; cutover is a separate decision | **Built and qualified (PASS)**. V02 still live and unchanged |
| D-W4 | ChatGPT gets its own attributable Worker write route; research scope only | **Candidate built and synthetically qualified under D-W7. Not deployed or exposed** |
| D-W7 | Build gateway and add the external submitted-artifact V03 operation; ingress remains separate | **Done (candidate only; synthetic qualification PASS)** |

---

## 1. D-W1: local Worker connection (live V02)

- **Where:** `C:\Users\shuga\.codex\config.toml`, merged next to the existing `kammi_link` / `kammi_pager` entries. A backup of the original config is in the session scratchpad.
- **Entry:**
  ```toml
  [mcp_servers.kammi_v3_worker]
  command = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe'
  args = ["--addr", "127.0.0.1:4193", "--token-file", 'C:\Users\shuga\AppData\Local\KammiV3\worker.token']
  ```
- **Token:** referenced by path only. It was never read, printed or copied.
- **Verified:**
  - the TOML parses;
  - `tools/list` through the entry authenticated as role `worker` and returned 22 tools;
  - no `custody_*` tool is listed.
- **Interim rule while V02 is live:** V02 can overwrite an existing key. Every run must use a **fresh key** and must never reuse one, until V03 is cut over.
- **Known shim issue on V02:** the V02 `kammi-mcp.exe` rejects a UTF-8 byte-order mark on the first line. That happens when PowerShell or .NET pipes requests under a UTF-8 code page. Codex's own MCP client does not send a BOM. V03's shim strips it.

## 2. D-W2: hash root and exclusions (V03)

- **Hash root:** `--artifact-allowlist-dir "C:\code land\clean-rust\experiments"`.
- **Hashing method:** files are hashed in place, using V02's existing race-resistant hasher:
  - a locked handle;
  - final-path verification;
  - rejection of reparse points, junctions and `..`;
  - an identity and size re-check after hashing.
- **What is stored:** only the hash, byte count, media type, class and location.

**Built-in exclusions.** These cannot be removed. They are checked before any byte is read, and each refusal returns `ACCESS_DENIED`, rule `artifact_allowlist`.

| Class | Rule |
|---|---|
| Sealed / held-out material | Any path component containing `seal` (sealed, seals, sealer, unsealed), `holdout`, `held-out`, `held_out`, `heldout` or `quarantin` |
| Custody-only paths | Any component containing `custody`, or exactly `kammiv3`, `kammilinkv01` or `.kammi` |
| Credentials | Any component containing `secret`, `credential`, `password`, `passwd`, `private-key` or `private_key`. Also components `.git`, `.ssh`, `.gnupg`, `.aws`, `.azure` |
| Credential files | Names ending `.token`, `.key`, `.pem`, `.pfx`, `.p12`, `.kdbx`, `.keystore`, `.jks`, `.ppk`, `.gpg`. Names `tokens.json`, `id_rsa*`, `credentials`, `cookies*`, `owner-pubkey.txt`, `owner-hello-public.json`. Any name starting `.env` |
| Operator additions | `--artifact-deny-component <substring>`, repeatable. Can only add exclusions |

**Consequence to note:** the `seal` rule also excludes the many `seals/` manifest folders under `experiments/` (FAS, drosophila). That is the safe reading of "exclude sealed material". If seal *manifests*, which are hash lists rather than sealed data, should be registrable, that needs a narrow, explicit exemption approved by the owner.

## 3. D-W3: V03 (`program-infrastructure/kammi-v3-custody-v03`)

V03 is a source copy of V02 plus the changes below. It is built to its own `target/`. It is not installed, and the live V02 binaries, launcher, data and tokens were not touched.

| Property | How V03 enforces it |
|---|---|
| **Create-only attempts** | `research_register_run` assigns `research:run:<campaign>:<slug>:aNNN` on the server, under a lock. Key collisions are refused. `research:run:*` and `research:artifact:*` are reserved: generic `graph_upsert_node` cannot create or modify them (non-Custody). A retry is a new attempt with a `retry_of` → `DerivedFrom` edge. Terminal runs are immutable, and status only moves forward. |
| **Writer attribution** | `--worker-token-dir` holds `<actor>.token` files, each mapped to `(Worker, actor)`. `--worker-actor` names the legacy single token. One token value cannot map to two principals. The server stamps `written_by` / `written_ms` on every Worker write, and a client-supplied value is `ACCESS_DENIED`. A writer cannot modify, extend or change the status of another writer's node or run. Worker `graph_link` / `graph_supersede` rationales are prefixed `by=<actor>`. `initialize` reports `principalActor`. |
| **Server-side hashing** | `research_register_artifact` hashes on the server and creates the content-addressed `research:artifact:sha256:<hash>` (registering the same bytes twice reuses it). It links run → artifact with `Produced`. Retention is `metadata_only` (the only accepted value). |
| **Consistent denials** | Every authority refusal is JSON-RPC `-32003` with `error.data = {code: "ACCESS_DENIED", rule, reason}`. Rules: `capability`, `authority_boundary`, `artifact_allowlist`, `server_stamped_provenance`. Other failures are `isError` results with `INVALID_ARGUMENT`, `NOT_FOUND`, `CONFLICT` or `FAILED`. |
| **Durable write receipts** | Every research write checkpoints storage and graph before replying. It returns `write_receipt {key, content_sha256, evidence_sha256, graph_revision, identity_sha256, written_by, written_ms, durable: true}`. |

**V03 behaviour changes that tighten the Worker route** (the owner should know about these before cutover):
- `phoenix_sync_workspace` is now **Custody-only**, because the Worker route never writes `phoenix:*`.
- `research_submit_signed_grant` is no longer available to Workers, because relaying grants is authority promotion. Owner-signed promotions go through the Custody connection (`custody_execute_signed_grant`). The Scorer path is unchanged.

**Qualification:**
- Unit and e2e tests pass offline, and `clippy -D warnings` is clean.
- 5 new research unit tests were added.
- The e2e stdio test was extended to cover agent A/B attribution, every denial, and Custody-relayed promotion.
- A live side-by-side run on `127.0.0.1:4197` used a scratch data dir and synthetic tokens. It drove the owner acceptance check through the V03 `kammi-mcp`:
  - steps 1–7 PASS;
  - a wrong token is rejected (`-32001`);
  - 14 denials all return `ACCESS_DENIED`;
  - the run, artifact and failed attempt read back identically after a **hard kill and restart**.
- Receipt: `kammi-v3-custody-v03/receipts/KAMMI-V3-WORKER-ROUTE-V03-QUALIFICATION-r1.json` (sha256 `ec0d2a93…e3a5`).

**Cutover is not done.** It needs a separate owner decision and a Custody-run deployment. The deployment follows the v02 pattern: backup, ACLs, launcher, rollback. It provisions per-agent Worker token files, for example `codex-desktop.token`. The Codex entry then switches to the V03 `kammi-mcp.exe` and that agent's token file.

## 4. D-W4 / D-W7: ChatGPT research-write route (candidate build)

**Shape.** This mirrors the qualified read-only `kammi-v3-reader-gateway`. It is a separate package, `kammi-v3-research-writer-gateway`, a loopback MCP gateway that holds its own credential.

```
ChatGPT ──(qualified ingress: tunnel + OAuth, separate decision)──► writer gateway 127.0.0.1:4195
        writer gateway ──(V03 Worker token for actor "chatgpt-research")──► kammid V03 127.0.0.1:4193
```

**Identity:**
- A distinct actor, `chatgpt-research`, with its own `chatgpt-research.token` in the V03 worker-token dir. It is readable only by the gateway's Windows identity.
- It does **not** reuse the Scientist 1 / kammi-link identity, the local `worker.token`, or any Codex token.
- The gateway authenticates ChatGPT with a separate per-client credential stored only as a SHA-256 digest, the same as the reader gateway. The V03 token never leaves the host.

**Tools exposed by the candidate.** Nothing else is proxied; the raw V03 catalog is not published.
- `writer_whoami`, `register_run`, `set_run_status`, `get_run`, `register_submitted_artifact`, and `link_artifacts`.
- `register_run` fixes `campaign` to `chatgpt-research`; the gateway rejects other campaign run keys. `get_run` uses the new V03 `research_get_owned_run` operation, which filters attempts and artifacts to the authenticated writer. Links use `research_link_owned_records`, which permits only `DerivedFrom`, `PartOf`, and `RelatesTo` between research records owned by that writer.
- `register_submitted_artifact`. ChatGPT cannot reach local files, so it submits the receipt bytes (≤ 256 KiB, UTF-8 / JSON only). The gateway:
  1. hashes them in memory;
  2. zeroizes temporary request buffers where uniquely owned, then discards the bytes;
  3. calls a new V03 tool, `research_register_external_artifact`. That tool records the hash, bytes, media type, `hash_source: "gateway_computed_from_submitted_bytes"`, `retention_class: metadata_only` and a non-filesystem `source_uri`, for example `chatgpt://conversation/<opaque-id>`.

  The node is labelled so it is never confused with a hash computed from a server-side file.
- `link_artifacts`: typed lineage (`DerivedFrom`, `PartOf`, `RelatesTo`) between this actor's own research nodes only.

**Never exposed:**
- `custody_*`, grants, promotion and promotion requests;
- `phoenix_*`;
- generic `graph_upsert_node`;
- `graph_supersede` across writers;
- filesystem hashing.

**Audit:**
- Hash-chained append-only JSONL, using the reader gateway's audit pattern. The Windows file open uses append-only access.
- It records client id, tool, outcome, run key and hashes.
- It never records arguments' text, bytes or tokens.
- The head hash is not yet registered in the Library.

**D-W7 candidate qualification:** `../kammi-v3-research-writer-gateway/receipts/DW7-SYNTHETIC-QUALIFICATION-v01.json`. Offline unit tests, clippy, and a temporary V03 end-to-end run pass. The synthetic run checks create/read, metadata-only artifact hashing, actor-owned typed links, failed retry preservation, foreign-owner read denial, custody and Phoenix denials at V03, hidden generic upsert, and submitted-body absence from graph/audit storage. No real credential, corpus, or live service was used.

**Still required before a real ChatGPT writer exists:**
1. D-W5 V03 cutover and provisioning the dedicated `chatgpt-research` Worker token with gateway-only ACLs.
2. Owner decision on ingress/OAuth. This is outward-facing; any tunnel must route only to `:4195`, never to `:4193`, `:4194` or `:8765`.
3. Native ChatGPT synthetic write/read-back after those independent boundaries are configured.

## 5. Remaining owner decisions

- **D-W5:** V03 cutover. Replace the live V02 binaries and launcher through a Custody deployment with rollback. Provision per-agent Worker tokens. Repoint Codex.
- **D-W6:** Should `seals/` *manifest* folders get a narrow registrable exemption, or stay excluded?
- **D-W7:** Approved and completed for the candidate build/qualification. This does not approve D-W5 cutover or ingress/OAuth.
