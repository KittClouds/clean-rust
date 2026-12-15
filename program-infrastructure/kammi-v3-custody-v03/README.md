# Kammi V3 Custody V03 (`kammi-v3-custody-v03`): Worker write route candidate

This is a successor candidate to the live `kammi-v3-custody-v02`. **It is not deployed.** V02 remains the live daemon on `127.0.0.1:4193`, and its source, binaries, data and tokens are unchanged.

V03 keeps every V02 control and adds a least-privilege research write route for agents. The design is in `../kammi-v3-worker-route-v01/WORKER_WRITE_ROUTE_DESIGN_R2.md`.

## What V03 adds

- **Create-only research runs:**
  - `research_register_run` writes `research:run:<campaign>:<slug>:aNNN`, with the attempt number assigned by the server.
  - `research_set_run_status` allows only forward status changes, and terminal runs are immutable.
  - `research_get_run` reads a run back.
  - Reserved `research:run:*` / `research:artifact:*` keys cannot be touched by generic upsert.
- **Server-hashed artifacts:**
  - `research_register_artifact` hashes allowlisted files in place and stores metadata only.
  - The content-addressed node is `research:artifact:sha256:<hash>`, linked to its run with `Produced`.
- **Exclusions:** sealed/held-out material, custody paths and credential files are refused before any byte is read. Operators can add exclusions with `--artifact-deny-component`; they cannot remove the built-in ones.
- **Writer attribution:**
  - `--worker-token-dir <dir>` loads `<actor>.token` files as per-writer Worker principals.
  - `--worker-actor <id>` names the legacy single Worker token.
  - The server stamps `written_by` / `written_ms`.
  - A writer cannot modify another writer's records.
- **Uniform denials:** JSON-RPC `-32003` with `error.data.code = "ACCESS_DENIED"` (plus `rule` and `reason`).
- **Durable write receipts:** storage and graph are checkpointed before every research write replies.
- **Tightened Worker scope:** `phoenix_sync_workspace` and `research_submit_signed_grant` are no longer Worker tools (they are Custody / Scorer only).
- **Shim fix:** `kammi-mcp` strips a leading UTF-8 BOM, which Windows UTF-8 consoles and pipes prepend.

## Build and verify (offline)

```powershell
cargo clippy --manifest-path "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v03\Cargo.toml" --workspace --all-targets --offline -- -D warnings
cargo test --manifest-path "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v03\Cargo.toml" --workspace --offline
cargo build --manifest-path "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v03\Cargo.toml" --release --offline
```

## Side-by-side qualification

`scripts/Qualify-KammiV3WorkerRouteV03-v01.ps1 -ScratchDir <dir> -Port <free loopback port>` does the following:

- runs V03 against a scratch data directory with synthetic tokens;
- drives the owner acceptance check through the V03 `kammi-mcp`;
- hard-restarts the daemon to prove durability;
- writes a metadata-only receipt to `receipts/` (create-new only);
- stops the daemon by PID;
- removes its probe files and tokens.

It refuses to start if the port is in use (`4193` = live V02, `4194` = reader gateway, `4196` = kammi-link).

The r1 receipt (`KAMMI-V3-WORKER-ROUTE-V03-QUALIFICATION-r1.json`) is **PASS** for every check.

## Cutover

Cutover is not part of this package. It needs a separate owner decision and a Custody-run deployment following the v02 pattern: backup, ACLs, launcher, per-agent token files, and rollback.
