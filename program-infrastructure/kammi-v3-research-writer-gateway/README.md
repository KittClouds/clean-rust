# Kammi V3 research writer gateway

Private local MCP gateway for ChatGPT's own proposed-research write identity. This is the D-W7 candidate build. It is not installed, started, connected to an ingress, or authorized to write to the live V02 service.

## Exposed tools

- `writer_whoami`
- `register_run`
- `set_run_status`
- `get_run`
- `register_submitted_artifact`
- `link_artifacts`

Every run is created under the fixed `chatgpt-research` campaign and the upstream V03 actor must be exactly `chatgpt-research`. Reads and typed links use V03 actor-owned operations. The gateway does not expose generic graph upsert, filesystem hashing, Phoenix tools, custody tools, grants, or authority promotion.

Submitted artifacts must be one UTF-8 JSON value no larger than 256 KiB. The gateway computes SHA-256, forwards the body only to the local V03 MCP endpoint, and records only hash, byte length, media type, artifact class, an opaque `chatgpt://conversation/...` source URI, and V03's durable write receipt. The append-only local audit chain records operation, outcome, run key, and content hash; it does not record submitted JSON or bearer credentials.

## Build and synthetic qualification

Run the checks offline from this directory:

```powershell
cargo test --offline
cargo clippy --all-targets --offline -- -D warnings
cargo build --release --offline --bin kammi-v3-research-writer-gateway
```

The integration test starts a temporary V03 server and a synthetic Worker identity, exercises the real gateway route, then deletes its temporary graph, credentials, and audit file. No live service or research corpus is used.

The gateway accepts only a loopback bind and loopback upstream. Runtime configuration must contain an absolute V03 token-file path, absolute audit-file path, and SHA-256 hashes for gateway client credentials. Do not put token values in JSON, command arguments, or logs. The sample deployment values are intentionally not generated here.

## Not yet connected

The following are separate remaining work:

1. D-W5 V03 deployment/cutover and issuance of the dedicated `chatgpt-research` Worker token with its required Windows ACL.
2. Gate 4 ingress and ChatGPT authentication/OAuth choice. No tunnel, public route, OAuth registration, or browser connection is configured by this package.
3. A native ChatGPT synthetic write/read-back after those boundaries are separately approved and configured.

Until those steps are complete, this candidate must not be pointed at the live V02 daemon, the installed V03 service, or a public ingress.
