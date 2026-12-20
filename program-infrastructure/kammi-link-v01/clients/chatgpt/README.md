# ChatGPT ($20 Plus Tier) · Milestone L0 Integration Guide

For a personal **$20 ChatGPT Plus** subscription, test the three routes in priority order and record the actual observed entitlement and read/write outcome (`PASS` vs `BLOCKED_BY_PLATFORM_CAPABILITY`):

1. **Route B · ChatGPT Desktop Local Plugin (Primary write-capable route for Plus):**
   - Package folder: `clients/chatgpt/desktop-plugin/` (`plugin.json` + `mcp.json`).
   - Note: Replace `%LOCALAPPDATA%` with your expanded Windows path (`C:\Users\shuga\AppData\Local`) if ChatGPT Desktop does not expand `%LOCALAPPDATA%`.
   - Test tools in a fresh Desktop session: `connector_whoami`, `board_ping`, `board_post_test_message`, `board_read_test_messages`.
   - The `kammi-pager` entry is a separate P0-only endpoint. Re-authorize the local scientist token after the gateway update; Pager requests remain unavailable until an owner-configured source-scope file is supplied to the gateway.

2. **Route C · ChatGPT Sites-Hosted Plugin (Web fallback when Plus web blocks direct external MCP writes):**
   - `kammi-link-gateway` exposes an authenticated L0 REST adapter at:
     - `GET <PUBLIC_ORIGIN>/api/v1/l0/whoami`
     - `GET <PUBLIC_ORIGIN>/api/v1/l0/messages`
     - `POST <PUBLIC_ORIGIN>/api/v1/l0/messages`
   - Authenticate with the scoped token in `%LOCALAPPDATA%\KammiLinkV01\secrets\chatgpt_sites_l0.token` (server-bound to `scientist_1_chatgpt_sites`).

3. **Route A · External Custom MCP on Web (`Plugins -> Add custom MCP server`):**
   - Point to `<PUBLIC_ORIGIN>/mcp/v1`.
   - [Current OpenAI documentation](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt) lists full custom-MCP support for Business and Enterprise/Edu web workspaces; Pro is limited to read/fetch, and Plus is not listed for full custom MCP. Verify the account's actual Apps/Plugins controls before treating the website endpoint as available. Do not work around plan or workspace restrictions.
   - The separate Pager endpoint is `<PUBLIC_ORIGIN>/mcp/pager/v1`. It exposes request/read/cancel operations and requires the `pager:request`, `pager:read`, and `pager:cancel` OAuth scopes. Connect it only from the authorized ChatGPT website account; do not add the endpoint to Gemini or other agents. ChatGPT plan and workspace policy may restrict write-capable custom MCP tools; if the connector only permits read/fetch, Pager task submission is unavailable there.

4. **Pager · ChatGPT Desktop local plugin:**
   - `clients/chatgpt/desktop-plugin/mcp.json` contains a separate `kammi-pager` server using the local `chatgpt_desktop_l0.token` identity. Keep its source-scope allowlist empty until an exact source scope is separately approved.
