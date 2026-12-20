# ORRÆNIX to ORRÆA Odin mirror

This sidecar copies shared ORRÆNIX R02 Notebook heads and Library research run/artifact heads into an isolated `orraea-memory` store. It also follows their pinned Notebook references, including older shared revisions.

Each source revision is read in bounded 16,384-byte ranges, checked against ORRÆNIX's payload length and SHA-256, imported under a deterministic immutable Odin key, and read back from Odin for byte and digest equality. A replay of the same revision is a no-op. Source lifecycle and owner are retained as origin metadata; mirrored Odin records stay `Proposed`. Restricted/private source revisions are skipped and counted.

The worker polls every five minutes while idle, drains an initial backlog in batches, and reconnects with bounded backoff after a transport failure. It refreshes the Odin search projection at startup, when the backlog empties, and at most once per five minutes while draining, so a changing source tree does not trigger a full Foundry refresh for every record batch. State and payloads live under `D:\orraenix-r08-live\odin-library-mirror`, outside the frozen host package and its soak manifest. No host binary, host configuration, or host-state file is modified.

## Foundry exposure

The live agent Foundry catalog currently admits Rust and Python, not `.odin`, and its shared-root policy admits `program-infrastructure/orraenix-*`. The worker therefore creates one Python search projection per Odin source in the active Foundry worktree, under `program-infrastructure/orraenix-r08-live/odin-search__*.py`.

The projection is explicitly non-executable. It exports searchable procedure/type aliases and includes every original source line with a `#| ` prefix. The adjacent `odin-search-projection-manifest.json` pins the source path, byte count and SHA-256. Strip each `#| ` prefix to reconstruct the UTF-8 text; use `SOURCE_TRAILING_NEWLINE` to restore the final newline exactly, then verify against `SOURCE_SHA256`. Generated projections are committed on the dedicated `codex/odin-foundry-exposure-20261219` branch so the current agent profile can read them under its committed-source policy. Future source changes create a new narrowly scoped projection commit on that branch.

This is a reversible compatibility projection, not native Odin parsing. Foundry search finds Odin names/content and `codebase_read` returns the projection; agents should follow `SOURCE_PATH` and `SOURCE_SHA256` when interpreting a result.

## Build and run

```powershell
& '.\Orraea-Odin\orraenix-mirror\build.ps1'
python -I -B '.\Orraea-Odin\orraenix-mirror\scripts\mirror_worker.py' --max-records 1
python -I -B '.\Orraea-Odin\orraenix-mirror\scripts\mirror_worker.py' --watch --poll-seconds 300
```

Run the watcher through `scripts\install_task.ps1` for a hidden, single-instance logon task. Logs contain counters and error classes, not payloads or credentials. The local mirror is an evidence replica only; it does not promote Library authority, change source permissions, or perform a production cutover.
