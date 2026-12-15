# ORRÆNIX Gemini through Kammi Link

This pilot uses Kammi Link's native OAuth 2.1 PKCE and local owner-PIN approval flow for the Gemini connection. It runs a separate ORRÆNIX-only gateway on loopback port `4197`; the existing Kammi Link gateway on `4196` is unchanged.

## Gemini endpoint

`https://gemini-orraenix.kittcloudworx.dpdns.org/mcp/orraenix/v1`

The existing Cloudflare hostname remains routed to `127.0.0.1:4197`. Gemini will register its own OAuth client in the bridge's isolated database and receive an ORRÆNIX-specific token. The local owner PIN is read from the established Kammi Link secret file at runtime; it is never copied into this workspace or printed by the launcher.

## Access contract

- Read: ORRÆNIX Library/research, Notebook, Foxglove, and Agent Memory as allowed by the ORRÆNIX Gemini host profile.
- Write: Notebook notes and Lifeboats only.
- Omitted: research publication, arbitrary agent messages, capability execution, and maintenance execution.
- The bridge exposes only OAuth discovery/registration/authorization/token routes and `/mcp/orraenix/v1`; it does not expose Kammi Notebook, Foxglove, Library, Pager, or admin routes.
- The authoritative data remains `D:\orraenix-workbench-r02\orraenix.sqlite`.

## Runtime

Start the bridge after the Cloudflare named tunnel is running:

```powershell
& 'C:\code land\clean-rust\experiments\orraenix-gemini-r01\Start-KammiAuth-Bridge.ps1'
```

The bridge stores only its OAuth client/token state under `%LOCALAPPDATA%\OrraenixGeminiKammiBridgeR01`. The owner PIN remains in Kammi Link's existing local secret location. Gemini must connect to the endpoint above and approve `ORRÆNIX Workbench (Gemini)` with the local PIN once.

## Synthetic verification

Run `smoke_kammi_bridge.py` against a disposable bridge instance configured with the synthetic ORRÆNIX fixture. The test covers OAuth PKCE, the PIN approval form, tool discovery, Library/research reads, Foxglove reads, Notebook writes, Lifeboat create/checkpoint, denied read-only writes, denied cross-domain writes, and isolation from Kammi MCP surfaces.

Do not point the smoke harness at the production ORRÆNIX database; the script uses only its configured synthetic host profile.
