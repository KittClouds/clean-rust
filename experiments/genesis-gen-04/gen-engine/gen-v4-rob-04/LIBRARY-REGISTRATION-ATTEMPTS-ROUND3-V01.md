# Round-3 Library registration · attempt log V01

Manifest: `LIBRARY-REGISTRATION-MANIFEST-ROUND3-V01.json` (26 artifacts, metadata only, ai_only, exploratory; sha256 not recorded here because the Library computes hashes server-side).

| Time (approximate, local) | Command | Result |
|---|---|---|
| 2026-12-03 ~21:43 | `kammi.exe library register --manifest LIBRARY-REGISTRATION-MANIFEST-ROUND3-V01.json` | `kammi: local Library pipe response timed out` (exit 2 under the bounded timeout) |
| 2026-12-03 ~21:44 | `kammi.exe library doctor` (connectivity check) | `kammi: local Library pipe closed before returning a response` |
| 2026-12-03 ~21:45 | retry of `library register --manifest …` (single retry, 300 s bound) | `kammi: local Library pipe response timed out` (exit 2) |

Status: **Round-3 registration NOT completed.** No run key was returned, so no read-back was possible. Nothing in this log claims that registration happened.

Not attempted: the legacy Worker MCP route (`kammi_v3_worker`), because the directive asks for the local CLI route first; the project memory records that the legacy V02 hash allowlist rejects experiments paths. Not attempted: any restart or termination of the Library daemon.

Next step if the owner wants it: restore the local Library connection, then re-run the single register command and read back with `kammi.exe library receipt <run-key>`.
