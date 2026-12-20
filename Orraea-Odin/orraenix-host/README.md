# ORRAENIX Host Bridge

This package exposes the R08 host through stateless MCP Streamable HTTP on the configured WireGuard address and sends `workspace_exec` to the lab over verified SSH.

## Build and run

Run `build.ps1` to execute the package tests and build `orraenix_host_server.exe`. The listener requires explicit `--token-file` and `--ssh-key` arguments. The deployed instance binds to `10.77.0.1:8787`, uses a local host-state directory, and loads the runtime bearer token from a local ACL-restricted file. Do not put token contents in command arguments or logs.

The HTTP endpoints are `/health` and `/mcp`. Both require a registered bearer token. `/mcp` accepts one JSON-RPC message per HTTP POST and returns JSON; GET `/mcp` returns 405 because this host does not emit unsolicited server events. An `Origin` header is checked against the lab hostname and local development origins.

## Lab-side client

`deploy/orraenix` is installed at `/workspace/scripts/orraenix`. It reads `/workspace/scripts/.host_token` and sends the bearer header through curl's stdin configuration, keeping the token out of process arguments. Use `GET /health` for connectivity. For MCP POST requests:

```bash
ORRAENIX_METHOD=POST \
ORRAENIX_BODY='{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}' \
/workspace/scripts/orraenix /mcp
```

The script defaults to `http://10.77.0.1:8787`; the URL can be changed with `ORRAENIX_HOST_URL`.

## Workspace execution boundary

`workspace_exec` accepts paths beneath `/workspace`, a command up to 8,192 characters, and a fixed 120-second timeout. Each invocation uses a systemd user sandbox with `ProtectSystem=strict`, `ReadWritePaths=/workspace`, `ProtectHome=read-only`, and a private `/tmp`. Persistent filesystem writes are confined to `/workspace`; system paths are read-only. The command still has read access to system files required by normal Linux tools.

`workspace_cancel` preserves the queued-job cancellation contract: a job ID marked cancelled before execution is rejected. It does not terminate a command already running.

## Cutover boundary

The listener uses the LAN bridge at `10.77.0.1:8787`. The public lab hostname remains behind Cloudflare Access and continues to serve the existing ttyd shell; this package does not change tunnel ingress or retire legacy MCP/daemon routes.

## 24-hour bridge soak

`soak/host_soak_supervisor.py` runs an observation-only soak against the LAN listener. It checks authenticated health every 60 seconds and, every 5 minutes, validates MCP initialization, the seven-tool catalog, and one read-only `workspace_exec` probe. It checks authorization, queued cancellation, and path rejection on the first cycle. Samples include latency and host process memory/CPU at five-minute intervals; bearer values are never written to receipts. Only intervals bounded by successful probes count toward the 24-hour target, so downtime or failed checks extend the wall-clock finish time. The supervisor can resume from its status files after a process or Windows restart. It leaves the listener and legacy routes running at completion.
