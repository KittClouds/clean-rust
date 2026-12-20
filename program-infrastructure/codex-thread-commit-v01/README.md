# Codex Thread Commit v01

This local helper gives each top-level Codex thread a separate Git worktree and records the Codex `session_id` against that worktree. A trusted `Stop` lifecycle hook commits changed files as a checkpoint and, by default, pushes only that task branch to `origin` so remote agents can fetch it. It never updates the shared branch.

## Install

From the repository root:

```powershell
py -3 .\program-infrastructure\codex-thread-commit-v01\thread_commit.py install
```

The installer merges three user-level hooks into `%USERPROFILE%\.codex\hooks.json` and copies the runtime to `%USERPROFILE%\.codex\thread-commit\thread_commit.py`. Existing unrelated hooks are preserved. Codex requires a one-time trust review for the new hook definitions in **Settings > Hooks** or `/hooks`; until trusted, no commits are made.

## Start a thread with automatic checkpoints

Create one isolated checkout per task/thread:

```powershell
py -3 .\program-infrastructure\codex-thread-commit-v01\thread_commit.py new <task-slug> --base codex/labs-rollup-20261217
```

Open a Codex thread using the printed worktree path. On `SessionStart`, the hook binds that exact Codex session ID. Each `Stop` commits changes in that worktree with `Codex-Thread-ID` and `Codex-Worktree` trailers, then pushes the task branch to `origin`. A clean turn does not create a commit. To commit without pushing, add `--local-only`; to disable both, add `--manual`.

The default base is the current `HEAD`; `--base` can name any locally available commit or ref. Worktrees are created below `%USERPROFILE%\.codex\worktrees\<task-and-id>\<repository>` on a `codex/<task>-<date>-<id>` branch.

## Inspect and remove

```powershell
py -3 .\program-infrastructure\codex-thread-commit-v01\thread_commit.py status
py -3 .\program-infrastructure\codex-thread-commit-v01\thread_commit.py list
py -3 .\program-infrastructure\codex-thread-commit-v01\thread_commit.py uninstall
```

Uninstall removes only this helper's hook entries and installed runtime copy. It leaves branches, worktrees, commits, and unrelated hook definitions alone.

## Guardrails

- The ordinary shared checkout is never eligible. Only a worktree explicitly created and registered by `new` is eligible.
- One active Codex session owns a managed worktree. If another thread opens it, the hook declines to bind.
- The hook checks the registered worktree path and branch, and skips commits during merge, rebase, cherry-pick, or unresolved conflicts.
- Git identity/signing failures leave changes in place and report a warning.
- The hook does not merge, reset, clean up, or delete worktrees. Pushes are limited to the registered task branch.
- Auto-push updates only the unique `codex/<task>-<date>-<id>` task branch. It never pushes to or merges into the shared branch.
- Hook registration records IDs, paths, task slugs, branch names, timestamps, and commit SHAs only; it does not read the transcript.
