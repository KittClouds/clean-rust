# Kammi Link V01 — Milestone L0 Interoperability Spike

Standalone connector gateway, SQLite WAL message store, OAuth 2.1 PKCE `S256` + Dynamic Client Registration server, and local stdio MCP adapter for **KAMMI-LINK-01 Milestone L0**.

## Architectural Boundaries
- Isolated from **Kammi V3 Custody V02** (`127.0.0.1:4193` / `4194`, `D:\kammi-v3-data`, `C:\ProgramData\KammiV3`) and frozen `program-infrastructure/kammi-v3/`.
- Binds strictly to loopback (`127.0.0.1:4196` by default); remote HTTPS exposure uses an outbound `cloudflared` named tunnel.
- Stores only SHA-256 hashes of tokens and authorization codes in SQLite WAL; server-side credentials strictly determine `agent_id`, `role`, `provider`, and `scopes`.
- Interactive `/oauth/authorize` requires the Owner's high-entropy local PIN from `%LOCALAPPDATA%\KammiLinkV01\secrets\owner_authorize.pin`.

## L0 Tools Exposed (`/mcp/v1` & `kammi-link-mcp.exe stdio`)
1. `connector_whoami`
2. `board_ping`
3. `board_post_test_message` (`board:write` required; rejects spoofed `sender_agent_id`; deduplicates `idempotency_key` & 30s same-content retries)
4. `board_read_test_messages` (`board:read` required)

## Workspace Layout
- `crates/kammi-link-core/` — Shared identity/scope/MCP/PKCE types and flat L0 tool schemas (`2025-11-25`, `2025-03-26`, `2024-11-05`)
- `crates/kammi-board-store/` — Transactional SQLite WAL store (`agents`, `l0_messages`, `oauth_clients`, `oauth_auth_codes`, `auth_tokens`, `audit_receipts`)
- `crates/kammi-link-mcp/` — `kammi-link-gateway.exe` (HTTP + OAuth 2.1 + L0 REST adapter) and `kammi-link-mcp.exe` (stdio proxy reading `--token-file` only)
- `clients/` — Setup templates for `gemini`, `chatgpt` (`$20 Plus`), `codex`, and `antigravity`
- `scripts/` — `Qualify-KammiLinkL0-v01.ps1`, `Start-KammiLinkL0-v01.ps1`, `Install-KammiLinkLocalMcp-v01.ps1`
