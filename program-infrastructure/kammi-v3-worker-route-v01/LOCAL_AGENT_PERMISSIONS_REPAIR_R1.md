# Local Library permission cutover repair R1

## What the screenshot established

The attempted cutover reached the installed local-owner identity probe but it did not return. The rollback then failed because it passed an unavailable process image path to `GetFullPath`. The V03 daemon was recovered and remains healthy; no graph or gateway data was changed by the repair work.

## Root cause found in the code path

The server inspected the named-pipe client's process chain after reverting its thread from the client's Windows security context. The restricted daemon account could not reliably inspect the owner process, so the pipe rejected the probe. The stdio adapter then treated a closed pipe as an empty response and could wait indefinitely for another response. The rollback path also assumed CIM always returned a non-empty executable path.

## Repairs made

- Keep pipe-client impersonation active during SID and process-fingerprint inspection, and revert with an RAII guard on every return path.
- Turn pipe EOF into an explicit error and bound MCP response waiting to 15 seconds.
- Bound the deployment's CLI identity probes to 20 seconds and stop only those probe processes on timeout.
- Guard missing rollback image paths and preserve a listener whose identity cannot be established.
- Keep the scheduled task definition unchanged, so the previous `Set-ScheduledTask` credential error is avoided.
- Print cutover stages so the elevated console does not appear idle.

## Validation

- `cargo test --offline --workspace`: 43 passed, 0 failed.
- `cargo fmt --all -- --check`: passed.
- PowerShell parser and deployment safeguard checks: passed.
- Release binaries built under `D:\phoenix-target-overgraph\kammi-v3-custody-v03\release`; hashes are pinned in `receipts/LOCAL_AGENT_PERMISSIONS_REPAIR_PREFLIGHT_R01.json` and embedded in the deployment script.
- Live V03 daemon, local gateway, and public gateway health checks passed. Graph identity remained `7b02a2e5caada03245d8aed3acf7b8e65923c82701bd07e9c252bbcf3fd7e957`.

## Remaining live acceptance

The next deployment run must pass the compatibility-copy identity probe before switching the scheduled task, then pass live `connector_whoami` as `local-owner`. Only that response qualifies the local fingerprint route. No credential values are included in the receipt.