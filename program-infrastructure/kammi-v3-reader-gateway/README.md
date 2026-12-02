# Kammi V3 Research Reader Gateway

This is a separate, read-only MCP connector package. It does not modify or share the data lock with `kammid`, does not modify Kammi V1, and does not expose either daemon. The process binds only to loopback and calls only the local V3 HTTP MCP endpoint on the fixed graph-read allowlist (`graph_get_node`, `graph_search_nodes`, and `graph_traverse`).

## Data boundaries

- Graph requests are forced to the `research` namespace. The gateway does not publish V3's raw tool catalog.
- Metadata projection omits arbitrary node metadata and local filesystem paths.
- `read_artifact` returns graph metadata by default. To return text bytes, configure an independent V1 actor credential and an exact list of readable vault IDs. The V1 asset route rechecks vault membership and the content-addressed identity; the gateway verifies the response identity and SHA-256 again.
- Artifact text is returned only as UTF-8, up to 256 KiB, and is marked untrusted source material. Binary/PDF extraction is not implemented.
- `verify_artifact_identity` distinguishes V3 evidence-hash metadata from an actual V1 payload hash; it does not claim that a custody seal was verified.
- Search is the V3 literal substring search over keys, titles, and summaries. V3 currently has no semantic search contract here.
- Capability and model inventories are tag-based projections, not complete canonical registries. Negative-data lookup currently covers V3 `pain_signal` nodes only.

## Local configuration

The runtime config is deliberately not checked in. Place it in a directory whose ACL grants read access only to the dedicated gateway identity, `SYSTEM`, and administrators. Store both token values in separate ACL-protected files, never in command-line arguments or this JSON:

```json
{
  "bind": "127.0.0.1:4194",
  "kammid_addr": "127.0.0.1:4193",
  "kammid_reader_token_file": "C:\\ProgramData\\KammiV3ReaderGateway\\secrets\\kammid-reader-token.txt",
  "audit_log_file": "C:\\ProgramData\\KammiV3ReaderGateway\\audit\\reader-audit.jsonl",
  "clients": [
    { "client_id": "chatgpt", "token_sha256": "<sha256-of-32-byte-random-client-token>" },
    { "client_id": "gemini", "token_sha256": "<sha256-of-distinct-32-byte-random-client-token>" }
  ],
  "v1_reader": {
    "addr": "127.0.0.1:8765",
    "actor_id": "<dedicated-vault-reader-actor>",
    "token_file": "C:\\ProgramData\\KammiV3ReaderGateway\\secrets\\v1-vault-reader-token.txt",
    "allowed_vault_ids": ["<explicit-readable-vault-id>"],
    "max_artifact_bytes": 262144
  }
}
```

`v1_reader` is optional. Without it, artifact metadata is searchable but original bytes cannot be returned. The V1 actor must already have read access to each listed vault; this gateway neither creates actors nor grants vault access. Use separate random client credentials per external integration. Configured client credentials are stored as SHA-256 digests; the raw tokens are supplied by each connector during authentication.

The local JSONL audit log is hash-chained and verified on startup. It records client ID, MCP tool name, outcome, timestamp, sequence and prior-entry digest; it deliberately excludes query arguments, tokens and result content. Protect its directory with the gateway identity ACL. The chain detects changes to retained entries, but cannot prove that an entire file was not replaced or truncated; periodically register its head hash in Library custody.

Run locally with:

```powershell
$env:CARGO_TARGET_DIR = 'D:\cargo-targets\kammi-v3-reader-gateway'
cargo run --release --manifest-path 'C:\code land\clean-rust\program-infrastructure\kammi-v3-reader-gateway\Cargo.toml' -- --config 'C:\ProgramData\KammiV3ReaderGateway\gateway-config.json'
```

Do not bind this process to a LAN or public interface. An external connector requires a separately qualified ingress/tunnel and authentication layer that routes only to this gateway. The tunnel must not map to ports 4193 or 8765. Deploying a public endpoint, adding OAuth, provisioning a Windows identity, creating V1 Reader access, and connecting ChatGPT/Gemini are not done by this source package.

## MCP tool contract

The gateway advertises only these ten operations: `search_library`, `read_artifact`, `get_experiment`, `trace_lineage`, `find_capabilities`, `find_negative_data`, `query_research_graph`, `get_research_state`, `get_model_inventory`, and `verify_artifact_identity`. Their descriptions and structured responses retain current V3 limitations rather than upgrading metadata into claims of semantic search, complete inventory, authority, or seal verification.

The endpoint supports current stateless MCP `2026-07-28` requests with required per-request metadata and HTTP routing-header validation, plus the older initialize handshake for compatibility. Modern-protocol markers cannot downgrade to legacy dispatch. See [QUALIFICATION-CONTRACT-v02.md](docs/QUALIFICATION-CONTRACT-v02.md) for the current staged qualification status and deployment/provider gates.

## Qualification boundary

The current synthetic self-test passes 37 tests, including fake V3/V1 HTTP round-trips and hostile backend cases for protocol downgrade, namespace leakage, over-return, identity/hash forgery, malformed HTTP framing, size limits, and unapproved vault denial. See [SYNTHETIC-BOUNDARY-RECEIPT-v01.json](docs/SYNTHETIC-BOUNDARY-RECEIPT-v01.json) and [BUILD-RECEIPT-v02.json](docs/BUILD-RECEIPT-v02.json). This author-run test pass is not independent security review. It does not qualify Windows ACLs, gateway task identity, a remote tunnel/OAuth provider, actual V1 actor grants, ChatGPT/Gemini interoperability, or live research-data handling.
