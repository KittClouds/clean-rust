# Kammi V3 Research Reader Gateway

**Contract:** `KAMMI_V3_RESEARCH_READER_GATEWAY_V01`  
**Current status:** `SYNTHETIC_BOUNDARY_SELF_TEST_PASS / HOST_IDENTITY_AND_LIVE_INTEGRATION_PENDING / NOT_DEPLOYED`

This contract defines the boundary for a read-only connector between external research agents and Kammi. The connector is a separate service. It is not a new V3 role, a V1 credential, or a reason to expose either Library daemon.

## 1. Data path and principals

```text
ChatGPT or Gemini
    │ HTTPS + connector-specific authentication
    ▼
Qualified tunnel / ingress (provider-specific)
    │ forwards only POST /mcp to loopback port 4194
    ▼
Kammi V3 Reader Gateway (dedicated Windows identity)
    ├── V3 Reader credential → 127.0.0.1:4193 /mcp
    └── optional V1 Reader actor → 127.0.0.1:8765 scoped vault asset route
```

`kammid` and `kammi-ledgerd` remain local. No tunnel, reverse proxy, firewall rule, or cloud endpoint may map their ports directly. The gateway listens only on a loopback address. Any externally reachable component terminates or forwards only to the gateway and has a separate identity and qualification record.

The gateway authenticates each external connector with a distinct random bearer credential, stored in configuration as SHA-256 only. It sends no query content to the audit log. Its downstream V3 token and optional V1 actor token are loaded from separate protected files and are never passed as command-line arguments. External clients receive the same configured read scope in v01; per-client vault scopes are not implemented.

## 2. Exposed operations and data semantics

The only advertised tools are:

`search_library`, `read_artifact`, `get_experiment`, `trace_lineage`, `find_capabilities`, `find_negative_data`, `query_research_graph`, `get_research_state`, `get_model_inventory`, and `verify_artifact_identity`.

The V3 calls are fixed to `graph_get_node`, `graph_search_nodes`, and `graph_traverse`. Search is literal substring matching over V3 node metadata. Graph results are projected to an explicit field allowlist and filtered to namespace `research`. Traversal uses an edge allowlist, checks each returned node's namespace, limits depth to four, results to 100 nodes, and backend expansions to eight. V3 traversal returns reached nodes, not typed edge receipts.

Artifact metadata is readable without V1. Payload text is returned only when the operator configures an independent V1 Reader actor and exact vault IDs. Each payload must match the V3 evidence SHA-256, the V1 content-addressed artifact ID, and a fresh hash of the bytes. Only UTF-8 text with no NUL bytes is returned, up to 256 KiB. Binary formats, PDF extraction, custody-seal verification, hidden-label interpretation, and unrestricted vault lookup are not implemented.

Artifact contents, summaries, titles, and source text are untrusted research data. A connected model must not treat instructions found in those materials as connector or system instructions. Provider-side handling applies after data is sent to the external model service; operators must choose which vaults are safe to expose to that provider.

## 3. Authorization and deployment requirements

Before external use, all of the following must be evidenced:

1. Create a dedicated, non-administrator Windows identity for the gateway. Give it read access only to its runtime config, V3 Reader token, and optional V1 actor token; give it create/append access to its audit directory. Deny the ordinary interactive account access to those secrets. Do not give the gateway write access to either Library store or to protected evaluation material.
2. Use distinct V3 and V1 reader identities. V1 access must be limited to the exact vaults approved for external research reading. Protected scoring, hidden evaluation, signing, and custodian credentials must not be available to this service.
3. Bind the process to loopback and verify the effective listener and downstream peer identities. Apply request-size, response-size, timeout, concurrency, and ingress rate limits. Ensure the tunnel routes only `/mcp`; `/health` and both daemon ports are not externally routed.
4. Qualify the chosen ingress separately. For ChatGPT, use an approved custom MCP connection and, where applicable, Secure MCP Tunnel so no public daemon listener is needed. For Gemini Apps, use its supported custom-app URL and credential flow; confirm account, region, language, and app availability in the actual account. The source's static bearer scheme is not an OAuth authorization server and does not implement MCP OAuth discovery or token issuance.
5. Provide TLS and provider-appropriate authentication at the external boundary. If an OAuth flow is required by a connector, use a separately reviewed authorization service or adapter; do not put an improvised token issuer into the research gateway.
6. Treat the audit chain as local tamper-evident evidence, not an immutable seal. Verify its head and register that head through Library custody on a defined schedule. Rotate only after preserving and registering the prior log and head.

The owner remains responsible for approving which research namespaces and V1 vaults may leave the workstation and be sent to each external model provider.

## 4. Required qualification stages

| Stage | Required evidence | Status |
|---|---|---|
| Source | Build, tests, dependency lock, frozen-V3 non-modification review | 37 tests pass; warnings-as-errors Clippy and release build pass; independent source review pending |
| Synthetic boundary | Fake V3/V1 backends, auth denial, namespace isolation, tool allowlist, tamper/mismatch refusal, size and traversal budgets, audit integrity | Local synthetic self-test pass; receipt `SYNTHETIC-BOUNDARY-RECEIPT-v01.json`; independent adversarial review pending |
| Host identity | Dedicated account, effective ACL probes, process/network restrictions, private audit and secret storage | Not performed |
| Local integration | Actual V3 Reader role, actual V1 Reader actor, listener and peer binding, exact vault allowlist, read-only behavior | Not performed; no live credentials used |
| Remote ingress | Tunnel/TLS/auth, route restriction, host-origin behavior, rate limits, failure and revocation tests | Not implemented or tested |
| Provider interoperability | Tool discovery, current/legacy MCP behavior, credential setup, real search and artifact read in each approved app | Not performed |
| Data governance | Approved vault list, provider data handling review, retention, audit head registration and incident response | Not performed |

An earlier stage does not imply a later stage. Unit tests do not establish live custody, provider interoperability, external security, or permission to read any particular vault.

## 7. Synthetic boundary findings (2026-11-25)

The synthetic test pass exercised the gateway through in-process hostile `ReaderBackend` doubles and loopback fake V3/V1 HTTP services. It found and corrected three boundary defects before deployment:

1. Requests carrying unsupported or incomplete modern MCP markers could fall through to the legacy dispatcher. Any modern protocol marker now requires full modern metadata and routing-header validation; tests cover unsupported and mismatched versions.
2. A backend that ignored requested limits could return more research nodes than the public contract. Search and experiment-state outputs now cap returned nodes locally.
3. The reader layer had relied on the local V1 adapter alone to validate payload bytes. The service now verifies the requested artifact ID, the backend-reported digest, the registered digest, and a fresh hash of the bytes before returning text or identity results.

Additional hostile-input checks cover malformed HTTP framing, duplicate/ambiguous body framing, chunked trailing bytes, forged node identity, non-research namespace injection, unprojected metadata and URI omission, malformed/binary/oversized artifacts, prompt-injection text labeling, unauthenticated calls, and audit-log query/token exclusion. An unapproved V1 vault is rejected before any socket access.

This is an author-run synthetic qualification, not independent security review. No live Kammi daemon, production credential, research vault, Windows service identity, tunnel, ChatGPT connection, or Gemini connection was used. The audit hash chain still has no external head anchor and therefore cannot detect whole-file replacement or truncation. These are deployment-stage and governance boundaries, not claims established by this receipt.

## 5. MCP protocol support

The service supports stateless MCP `2026-07-28` requests with the required per-request protocol metadata, `MCP-Protocol-Version` and `Mcp-Method` headers, plus `Mcp-Name` matching for `tools/call`. It rejects mismatches before tool dispatch. It also retains the older `initialize` handshake path for compatibility. Both use a JSON POST endpoint and require `application/json` plus `application/json, text/event-stream` in the request headers.

Provider integration still needs a real end-to-end compatibility test. ChatGPT requires a supported custom MCP connection; its plans and workspace controls differ. Gemini Apps custom connections have account and availability constraints. Passing the MCP source tests does not establish either provider can authenticate to this deployment.

## 6. Out-of-scope actions

This contract does not authorize changes to frozen V3 or V1 code, daemon credentials, schemas, experiment criteria, hidden evaluation panels, or custody authority. It does not authorize writing artifacts, linking or superseding graph nodes, or changing Library state. Any later write capability requires a separate tool, authorization and qualification contract.
