# Kammi Local Agent Permissions — Build V01

**Date:** 2026-12-02  
**Status:** isolated V03 candidate built and scratch-qualified; not deployed  
**Design basis:** `LOCAL_AGENT_PERMISSIONS_DESIGN_R1.md` from the owner-provided architecture

## Result

The first implementation establishes a credential-free local contribution route for programs running under the configured Windows owner account. The V03 daemon admits the caller through a local named pipe, verifies its Windows SID, assigns server-issued session and connection IDs, observes a bounded process ancestry chain, and stamps the resulting attribution onto proposed research runs. A single `kammi` executable provides CLI commands and a stdio MCP entry point for local agent hosts.

This is a **candidate build**, not a machine-wide install or production cutover. The live V02 daemon, permanent Library gateway, current MCP registrations, Custody V02 and research stores were not changed.

The V03 candidate and worker-route directories are untracked in this checkout, so Git does not provide a clean pre-build diff baseline for those trees. The artifact manifest pins the current source bytes; no commit or merge was made.

## Implemented

- Optional Windows named-pipe listener inside the V03 `kammid` process. Remote clients are rejected; the pipe ACL is restricted to the configured owner SID and the service/system owner. Client SID impersonation is reverted immediately after verification.
- One non-secret installation ID per daemon data directory, plus fresh daemon-issued session and connection IDs.
- Bounded client/parent process observation with PID creation-time checks, executable hashes and a small host-family rule table. The host label is provenance only; it does not grant access.
- Local read and write policy enforced by the daemon, not by the caller's `kammi` command. The local surface is confined to `research:` and excludes custody/grants, Phoenix operations, generic graph mutation, externally submitted artifact bodies and unfiltered graph queries that could cross namespaces.
- Server-stamped `registered_by` provenance. Client-supplied registrar identity is rejected. Manifest-declared producer information remains separate from the observed registering application.
- `kammi library whoami`, `doctor`, `search`, `receipt`, `register`, and `mcp` commands. `register` uses a local request sidecar, unique attempts, explicit retry links, replay for unchanged requests, conflict on changed content under the same request ID, server-side file hashing, artifact readback and durable receipts.
- Concurrent request-sidecar updates use a create-new lock and atomic replacement. A file that changes between pre-hash and registration stops finalization rather than producing a false successful receipt.
- HTTP principals cannot impersonate the local owner principal. Local traversal is restricted to the research-only induced graph, preventing a path through a custody node from being used to reach another research node.

## Current functional boundary

The local `search` command performs **V3 research-record metadata search**. It does not search the permanent Library's full-text/hybrid artifact index. The candidate also does not yet expose artifact-body reading through the local pipe. Existing permanent Library tools continue to provide full-text search and eligible artifact reads through their separately authorized read route.

Accordingly, the build solves local identity attribution and routine proposed-research writes without per-agent credentials, but does not yet make one local command a full replacement for every existing Library read tool. That read integration needs a bounded local adapter to the existing authorized reader implementation; it must remain read-only and must not forward the local writer principal over HTTP.

## Attribution meaning

The tested chain resolved this Codex-launched process as `codex`, based on launcher ancestry and executable names. Confidence is explicitly `inferred_name_only`. Codex, Claude Code, OpenCode, Antigravity and T3 Code names are recognized by rules, but only Codex was observed in this run. No signer/package-identity qualification exists yet for the other hosts. Generic, ambiguous or inaccessible chains remain valid `application_unknown` / `unresolved` outcomes.

The Windows account SID is the authorization principal. Any process running as that same account can use the route and can access user-readable files. App fingerprints improve attribution; they cannot distinguish a trusted agent from a hostile program running as the same user. This design therefore supports shared workstation research, not confidentiality between same-account processes.

## Build and verification

Build output directory: `D:\kammi-local-agent-target\release\` (the repository's `G:` target-drive convention maps to `D:` on this machine).

- `cargo fmt --all --check` — PASS.
- `cargo test --workspace --offline` — PASS, 42 tests total across unit, integration and documentation test groups.
- `cargo clippy --workspace --all-targets --offline -- -D warnings` — PASS.
- `cargo build --workspace --bins --release --offline` — PASS.
- Release-binary scratch acceptance — PASS. The test used a unique temporary V03 store, pipe, loopback port and artifact allowlist; it removed that scratch root on completion.
- Rust toolchain: `rustc 1.96.0 (ac68faa20 2026-05-25)`, host `x86_64-pc-windows-msvc`; Cargo `1.96.0`.

Release binary SHA-256:

| Binary | SHA-256 |
|---|---|
| `kammid.exe` | `62580f35d9bb49a6816d6d3655c0b9b6a777438ed281515d12141d6ed5d3cb53` |
| `kammi-local-mcp.exe` | `d82a98eb0e18ec2dc0a4204b57319b42e5ab56b2619004af3b76c860178a554c` |
| `kammi.exe` | `fd7b0dae2477da8e6911f64d1ea8cf861716487601b92c58fba2ca5cddc03d3a` |

Scratch acceptance confirmed:

- Two simultaneous MCP clients got distinct connection IDs and the same stable installation ID.
- The tested process chain was attributed to Codex with inferred-name-only confidence.
- The `kammi library mcp` wrapper initialized and returned the same daemon-authenticated identity as the direct MCP adapter.
- A synthetic run and allowlisted synthetic receipt were registered, server-hashed, read back and durably receipted.
- Identical request replay returned the original attempt; changed content under that request ID returned conflict; an explicit retry created `a002` without replacing `a001`.
- Two concurrent identical CLI submissions converged on one idempotent request.
- Generic graph mutation and custody promotion were denied; restricted tools were absent from `tools/list`.
- The synthetic artifact SHA-256 was `6f7cb76020b1bcefe3e74444e1a1b46a53f33fc3bc063b1e7491c5fe14599de4`.

The scratch test did not use any real research text or register to the live Library.
Its machine-readable record is `receipts/LOCAL_AGENT_PERMISSIONS_SCRATCH_ACCEPTANCE_V01.json`; selected source and binary hashes are in `LOCAL_AGENT_PERMISSIONS_ARTIFACT_MANIFEST_V01.json`.

`scripts/Register-LocalAgentPermissionsBuild.ps1` assembles a metadata-only registration plan by default and verifies every manifest hash. Its optional `-Apply` path uses only a process-environment Worker token through the existing V02 route; it is a temporary build-evidence fallback, not the new no-credential local route. Only the dry run was executed here; no Library write was attempted.

## Still required before workstation rollout

1. Add a narrow, local read-only bridge to the existing full-text/library artifact reader and qualify freshness/readback without exposing a write path over HTTP.
2. Test separate Windows-account denial and remote-client denial on the actual deployment configuration.
3. Test process interruption/restart during a multi-artifact registration and prove replay produces one complete durable receipt. Store-level V03 crash tests exist, but this new local CLI path has not passed that end-to-end interruption test.
4. Exercise fresh sessions of installed Claude Code, OpenCode, Antigravity and T3 Code. Verify actual ancestry/signature evidence and accept `unknown` when evidence is insufficient. Do not infer their identities from fixture names alone.
5. Prepare a V03 service configuration with explicit owner/service SIDs and an owner-controlled disable switch; rehearse rollback against a backup.
6. Install the release binaries and one shared MCP command definition only after the V03 deployment/cutover is separately approved. No user PATH or host configuration was changed in this build.
7. Register this build receipt to the live Library when an authorized Worker write route is available. The session had read-only Library tools only, so registration remains pending.

## Local commands

The built executable is not on `PATH`; use its full path until installation is approved:

```powershell
$kammi = 'D:\kammi-local-agent-target\release\kammi.exe'
& $kammi library whoami
& $kammi library doctor
& $kammi library search 'FPI second pass'
& $kammi library register --manifest .\run.json
& $kammi library receipt 'research:run:campaign:slug:a001'
```

`search` is metadata-only in this build. For an MCP host, launch the same executable with `library mcp`; do not create a separate per-agent token entry. The local daemon must be running with the optional owner-SID pipe enabled.

See `examples/LOCAL_AGENT_RUN_MANIFEST_EXAMPLE_V01.json` for the metadata-only manifest shape. Artifact paths are resolved from the manifest folder and then checked by the server's configured allowlist. File contents are hashed in place and are not copied into the Library.
