# ORRÆNIX Gemini Connector R01

Isolated OAuth-protected Streamable HTTP MCP connector for Workbench R02. It uses a
separate `orraenix-gemini-agent` principal and the existing authoritative R02 SQLite
database. The existing ChatGPT tunnel client, website principal, and Kammi Link host
are not reused or changed.

## Intended access

- Read: Library (research), Notebook, Foxglove, and Agent Memory.
- Write: Notebook only, including notes, observations, annotations, and Lifeboats.
- Excluded: research publication, Foxglove writes, agent messaging, capability execution,
  and maintenance actions.
- OAuth: authorization code + PKCE, short-lived access tokens, rotating refresh tokens,
  and local-owner approval on this machine.

The Gemini hostname is `gemini-orraenix.kittcloudworx.dpdns.org`; MCP path is `/mcp`.
It is intended as a second public hostname on the existing `kammi-link-l0` Cloudflare
tunnel, routed to `http://127.0.0.1:4197`. The current `kammi-link` hostname remains
unchanged.

## Runtime

The isolated Python environment is `D:\orraenix-gemini-r01\venv`. Its pinned package
set is in `requirements.lock`. OAuth signing and client-registration state are protected
with Windows DPAPI under the current Windows account. The server binds only to loopback.

Start the local service with `Start-Gemini.ps1`. The owner approval page is available
only from this computer at `http://127.0.0.1:4197/owner/requests`. Start Gemini's
connection flow first; then approve the pending request on the local page. Do not expose
the owner page through Cloudflare.

## Native principal provisioning

`provisioner` uses ORRÆA Foundation's native membership API. It has a synthetic fixture
mode and an explicit `--apply` switch for a supplied database path. The live profile is
`D:\orraenix-gemini-r01\gemini-agent.json`; it grants all four domain names and limits
writes to Notebook. A DB membership is required for each domain before live calls work.

Build using the installed Rust toolchain and a task-owned target directory. Run the
`--fixture` mode against a disposable SQLite file before applying grants to the live
database. Never edit membership tables directly.

## Integration evidence

`receipts` contains local smoke evidence. Synthetic fixtures stay local. The measured
Cloudflare route and actual Gemini authorization still need live endpoint verification
after route configuration.
