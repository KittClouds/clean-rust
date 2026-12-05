# Kammi Live Library Gateway — Final Reconciliation

**Disposition:** LIVE_LIBRARY_GATEWAY_RESTORED_TASK_SUPERVISED_AND_EVIDENCE_REGISTERED

This v02 reconciliation preserves the earlier v01 seal and corrects its stale pending bookkeeping using live endpoint, MCP, V3 record, and lineage read-backs. The exact original daemon-exit cause remains unresolved.

## Current service check

Observed 2026-11-29 19:42 UTC:

- The gateway is listening on one loopback socket, 127.0.0.1:4196 (PID 50600), with the pinned candidate SHA-256 e13579cd4d1f895a19d07cf95e2febff4e0d8d76cb8438666b153295fbfe1b41.
- The permanent HTTPS endpoint and local endpoint both returned healthy Library status. The current index reported 8,825 files and 361,122,580 bytes, zero pending work, not paused, and five of five watch targets active.
- OAuth discovery returned the permanent origin and the Library resource URL https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1.
- Unauthenticated POSTs to /mcp/v1 and /mcp/library/v1 both returned HTTP 401 with the corresponding protected-resource challenge. The Library endpoint advertised board:read only.
- Exactly one listener owns port 4196. Both user-level scheduled tasks report Running; Task Scheduler returned 0x00041301 (“task is currently running”). Each has three one-minute restart attempts, an unlimited duration, and an interactive-logon trigger.

## Actual ChatGPT read check

The permanent ChatGPT connector was called in this session, not inferred from the project excerpt:

- connector_whoami authenticated scientist_1_chatgpt over chat_gpt / streamable_http.
- board_ping returned OK, watermark sequence 5, and message count 5.
- library_get_record read research:phoenix-qps-revc-owner-closeout: active, verified, with evidence SHA-256 32455ad7ec495b05aff938c3009fb7f10c964971b37d5997e866cecdc147acfd.
- A separate live read confirmed the final V3 seal record is active and succeeded, authority status proposed. Four tool calls were read-only; no board or Library writes came from the ChatGPT connector.

## V3 lineage reconciliation

Read-only V3 record reads and Worker graph traversal confirmed the complete registration chain. The persisted V3 registration receipts independently report matching artifact-hash read-backs:

| Run | V3 status | Read-back evidence |
| --- | --- | --- |
| Initial outage observation | failed, preserved | 5 artifact nodes; includes no listener / HTTP 502 and initial qualification failure evidence |
| First bulk registration | succeeded then superseded | 52 artifact nodes traversed; its local receipt records basename collisions and failed hash read-back. This attempt remains preserved and inactive. |
| Collision repair observation | failed, preserved | 2 artifact nodes; records the key-collision defect and path-derived key repair |
| Corrected recovery registration | succeeded | 66 artifacts, all 66 hashes matched; traversal found the run, all 66 artifact nodes, and its linked failure lineage |
| Final v01 seal | succeeded | 9 artifacts; traversal found the seal, its artifacts, and the corrected recovery run |

The erroneous first registration was not rewritten or deleted. The previous outage, failed qualification, scale attempt, collision failure, repaired registration, and final successful receipts remain addressable. The local artifact manifests include the run logs and both successful and failed receipts. V3 receives metadata and hashes only; source documents, parsed documents, model outputs, and credentials were not uploaded.

The graph traversal API returns the reachable nodes but does not include edge objects in its response. Therefore this report claims verified node membership and hash read-backs, not an independently returned edge-type receipt.

## Reliability and permission boundary

The earlier gateway task ended with 0xFFFFFFFF; its captured stderr showed normal startup/indexing, and no matching Windows application crash event was found. Its cause is still unresolved.

The current tasks supervise the pinned executables after the signed-in user logs on. They are not Windows services. A pre-login service was not installed: the available service installer requires an elevated Windows action. If the three scheduled restart attempts are exhausted, manual recovery may still be needed. The service installer’s non-mutating preflight passed.

No OAuth origin, DNS, Google account connection, L0 board history, hybrid CURRENT, or frozen Custody V02 state was changed. Gemini was not independently reauthenticated during this reconciliation. The V02 Worker route still supplies role-level rather than per-agent write attribution and accepts client-supplied artifact hashes; registrations remain proposed evidence, not authority promotion.

## Receipts

- receipts/PUBLIC-ENDPOINT-SMOKE-v02.json — current local/public health, OAuth discovery, 401 challenges, listener, and task status.
- receipts/LIVE-MCP-READ-SMOKE-v02.json — actual authenticated identity, board watermark, and live record read.
- receipts/V3-LINEAGE-READBACK-v02.json — preserved failed/succeeded run statuses and traversal counts.
- ARTIFACT-MANIFEST-v02.json — versioned inventory including v01 evidence, logs, source fingerprints, and v02 receipts; excludes itself and registration receipts to avoid self-reference.

The v01 report, JSON, and manifest remain unchanged as historical evidence. This v02 record is a dated reconciliation derived from the successful v01 V3 seal.
