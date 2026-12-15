# Kammi V3: Standalone `mentedb` Graph + MCP Daemon (with Read-Only Phoenix Native Bridge)

Standalone single-owner daemon (`kammid`) backed by `mentedb-storage 0.48.1` (WAL + LZ4 record extents + exclusive `LOCK`) and `mentedb-graph 0.48.1` (CSR/CSC knowledge graph, multi-hop traversal, supersession, contradictions, and `AntiPattern` pain signals) with zero heavy model dependencies at startup.

## Build

```powershell
cargo build --release --manifest-path "C:\code land\clean-rust\program-infrastructure\kammi-v3\Cargo.toml"
```

Binaries produced:
- `kammid.exe` — Single-owner daemon holding the `mentedb` `LOCK` and serving MCP over Streamable HTTP (`http://127.0.0.1:4193/mcp`) + health (`GET /health`).
- `kammi-mcp.exe` — Thin MCP `stdio` shim forwarding JSON-RPC 2.0 lines to `kammid` so multiple clients (Antigravity, Codex, Claude Code, custom agents) share one live graph with zero `LOCK` contention.

## Run `kammid`

Standalone mode:
```powershell
.\target\release\kammid.exe --data-dir "D:\kammi-v3-data" --bind 127.0.0.1:4193
```

Plugged read-only into a running Phoenix Native workspace (never mutates Phoenix):
```powershell
.\target\release\kammid.exe `
  --data-dir "D:\kammi-v3-data" `
  --bind 127.0.0.1:4193 `
  --phoenix-workspace "<path-to-your-phoenix-workspace>"
```

Optional role-scoped Bearer tokens (`--reader-token`, `--worker-token`, `--reviewer-token`, `--custody-token`).

---

## MCP Client Configurations

### 1. Antigravity (`mcp_config.json`)
```json
{
  "mcpServers": {
    "kammi-v3": {
      "command": "C:\\code land\\clean-rust\\program-infrastructure\\kammi-v3\\target\\release\\kammi-mcp.exe",
      "args": ["--addr", "127.0.0.1:4193"]
    }
  }
}
```

### 2. Codex (`~/.codex/config.toml`)
```toml
[mcp_servers.kammi_v3]
command = "C:\\code land\\clean-rust\\program-infrastructure\\kammi-v3\\target\\release\\kammi-mcp.exe"
args = ["--addr", "127.0.0.1:4193"]
```

### 3. Claude Code (`.mcp.json` or CLI)
```powershell
claude mcp add --transport stdio kammi-v3 -- "C:\code land\clean-rust\program-infrastructure\kammi-v3\target\release\kammi-mcp.exe" --addr 127.0.0.1:4193
```
Or over Streamable HTTP directly:
```powershell
claude mcp add --transport http kammi-v3 http://127.0.0.1:4193/mcp
```

### 4. Custom Agent / Phoenix Native Integration
- Direct HTTP JSON-RPC 2.0 (`MCP 2025-03-26`): `POST http://127.0.0.1:4193/mcp`
- Live Phoenix WGPU graph projection: call MCP tool `graph_export_phoenix_snapshot` or read resource `kammi://graph/phoenix-snapshot` (emits `GraphSnapshot` JSON matching `phoenix-native/crates/graph-model`).
