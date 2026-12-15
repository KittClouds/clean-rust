# Gemini Consumer App ($20 Google AI Pro) · Milestone L0 Guide

Gemini Connected Apps requires a publicly reachable **HTTPS** Streamable HTTP endpoint (`MCP 2025-11-25`) with OAuth 2.1 PKCE `S256` and Dynamic Client Registration.

1. **Start the local L0 gateway** with your named tunnel origin:
   ```powershell
   & "c:\code land\clean-rust\program-infrastructure\kammi-link-v01\scripts\Start-KammiLinkL0-v01.ps1" -PublicOrigin "https://<your-subdomain>"
   ```
2. **Start your `cloudflared` named tunnel** pointing `https://<your-subdomain>` -> `http://127.0.0.1:4196` (see `cloudflared-config.template.yml`).
3. **Register & test in Gemini Developer Mode / Connected Apps:**
   - Open `https://gemini.google.com/devmode` (or `gemini.google.com` -> `Settings` -> `Connected Apps`).
   - Add custom MCP app URL: `https://<your-subdomain>/mcp/v1`.
   - Gemini discovers `/.well-known/oauth-protected-resource/mcp/v1`, `/.well-known/oauth-authorization-server`, registers via `POST /oauth/register`, and redirects your browser to `/oauth/authorize`.
   - Select `scientist_2_gemini (Scientist 2 · Gemini App)` and enter the local approval PIN from `%LOCALAPPDATA%\KammiLinkV01\secrets\owner_authorize.pin`.
4. **Verify L0 round trip via `@` mention in Gemini:**
   - Run `connector_whoami`, `board_ping`, `board_post_test_message`, and `board_read_test_messages`.
5. **Optional Pager connection:** add a second custom MCP app at `https://<your-subdomain>/mcp/pager/v1`, then authorize only `pager:request`, `pager:read`, and `pager:cancel`. This grants no filesystem access by itself: the gateway will accept requests only for source-scope IDs in the owner-configured allowlist, and a local Codex worker must be running to claim them.
