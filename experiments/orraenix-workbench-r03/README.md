# ORRÆNIX Workbench R02

The new operational workspace is `D:\orraenix-workbench-r02\orraenix.sqlite`. It starts with four native domains and separate principals for the local owner and the Workbench agent. The local Codex connection is `orraenix-workbench-r02`. The separate proposed website plugin display name is `ORRÆNIX Workbench R02`.

The Workbench presents 36 operations. Its 12 write operations cover Notebook creation, revision, byte-range editing, annotation, working observations, maintained-view refresh, and Lifeboat create, update, checkpoint, prune, fork, merge and archive. The agent may read admitted Library, Notebook, Foxglove and Agent Memory records. Native ownership, domain roles, exact revisions and idempotency checks enforce the permissions. Mutation tools carry write annotations for ChatGPT.

The website launcher binds one private Personal workspace tunnel to a single ORRÆNIX agent identity. Distinct conversations on that connection use the same agent identity. Independent external scientists require independent authentication and native grants. The local owner profile stays on the machine.

## Verification

`WORKBENCH-R02-LOCAL-RECEIPT.json` exercises the adapter against a disposable database created by the same Rust bootstrap. It covers note creation, idempotent replay, edit, annotation and exact independent readback. It covers capsule lifecycle through merge, prune and archive, plus checkpoint and resume after reopen. The agent is refused a stale revision, an owner-private read, a cross-domain write, a principal override and capability invocation.

The first qualification attempt stopped in its test harness. It treated a UTF-8 source response as a byte array. The corrected attempt encoded the text before comparison and used a new disposable database. The original attempt is retained at `D:\orraenix-workbench-r02-qualification-a001`.

The website plugin is connected. The launch check committed a labeled Notebook note and Lifeboat checkpoint through the website. A separate local principal read the exact note bytes and checkpoint, and the website agent profile resumed from the checkpoint in a new native process. See `WORKBENCH-R02-WEBSITE-RECEIPT.json`.

Use regular Chat on the website for this Workbench. One regular Chat tool call independently retrieved the same current working Notebook revision. See `WORKBENCH-R02-REGULAR-CHAT-RECEIPT.json`.

Start `D:\orraenix-workbench-r02\START-ORRAENIX-WORKBENCH.cmd` to restart the connection. The runtime key goes to the OpenAI tunnel client for that process lifetime. Website requests require a running tunnel and a valid key.

Concurrent session initialization fix (`stdio_send_initialized_notification: true` / `--mcp.stdio-send-initialized-notification`) is enabled in `D:\orraenix-workbench-r02\profiles\orraenix-workbench-r02.yaml` and `Start-WorkbenchTunnel.ps1` so interleaved `initialize` + `tools/call` traffic does not trigger `409 MCP server is not initialized`. See `WORKBENCH-R02-CONCURRENCY-FIX-RECEIPT.json`.
