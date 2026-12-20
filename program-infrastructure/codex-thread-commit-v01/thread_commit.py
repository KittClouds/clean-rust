#!/usr/bin/env python3
"""Thread-aware Codex worktree checkpoints and task-branch publishing."""

from __future__ import annotations

import argparse
import contextlib
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid


def codex_home() -> Path:
    return Path(os.environ.get("CODEX_HOME") or (Path.home() / ".codex")).expanduser().resolve()


def state_home() -> Path:
    return codex_home() / "thread-commit"


def canonical(path: str | Path) -> str:
    return os.path.normcase(os.path.realpath(os.fspath(path)))


def key(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def run_git(root: str | Path, *args: str, check: bool = True, input_text: str | None = None) -> str:
    result = subprocess.run(
        ["git", *args],
        cwd=os.fspath(root),
        input=input_text,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if check and result.returncode:
        raise RuntimeError(result.stderr.strip() or f"git {' '.join(args)} failed ({result.returncode})")
    return result.stdout.strip()


def git_root(cwd: str | Path) -> Path:
    return Path(run_git(cwd, "rev-parse", "--show-toplevel")).resolve()


def registry_path(worktree: str | Path) -> Path:
    return state_home() / "managed" / (key(canonical(worktree)) + ".json")


def session_path(session_id: str) -> Path:
    return state_home() / "sessions" / (key(session_id) + ".json")


def read_json(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as stream:
        value = json.load(stream)
    if not isinstance(value, dict):
        raise RuntimeError(f"Expected a JSON object in {path}")
    return value


def atomic_json(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + ".tmp-" + uuid.uuid4().hex)
    with temp.open("w", encoding="utf-8", newline="\n") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2, sort_keys=True)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(temp, path)


@contextlib.contextmanager
def file_lock(path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+b") as stream:
        if os.name == "nt":
            import msvcrt

            stream.seek(0, os.SEEK_END)
            if stream.tell() == 0:
                stream.write(b"\0")
                stream.flush()
            stream.seek(0)
            locked = False
            deadline = time.monotonic() + 20
            while not locked:
                try:
                    msvcrt.locking(stream.fileno(), msvcrt.LK_NBLCK, 1)
                    locked = True
                except OSError:
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Timed out waiting for this thread's commit lock")
                    time.sleep(0.1)
            try:
                yield
            finally:
                stream.seek(0)
                msvcrt.locking(stream.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            import fcntl

            fcntl.flock(stream.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(stream.fileno(), fcntl.LOCK_UN)


def emit_hook(message: str | None = None) -> None:
    payload = {"systemMessage": message} if message else {}
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")


def note(message: str) -> None:
    events = state_home() / "events.jsonl"
    events.parent.mkdir(parents=True, exist_ok=True)
    record = {"time_utc": dt.datetime.now(dt.timezone.utc).isoformat(), "message": message}
    with events.open("a", encoding="utf-8", newline="\n") as stream:
        stream.write(json.dumps(record, ensure_ascii=False, sort_keys=True) + "\n")


def status_text(root: Path, record: dict) -> str:
    branch = run_git(root, "branch", "--show-current")
    head = run_git(root, "rev-parse", "HEAD")
    dirty = bool(run_git(root, "status", "--porcelain=v1", "--untracked-files=all"))
    return "\n".join(
        [
            f"task: {record['task']}",
            f"worktree: {root}",
            f"branch: {branch}",
            f"thread auto-commit: {'enabled' if record.get('auto_commit') else 'disabled'}",
            f"thread auto-push: {'enabled' if record.get('auto_push') else 'disabled'}",
            f"worktree status: {'dirty' if dirty else 'clean'}",
            f"HEAD: {head}",
            f"active thread: {record.get('active_session_id') or '(none)'}",
        ]
    )


def new_worktree(task: str, base: str, auto_commit: bool, auto_push: bool) -> None:
    source = git_root(Path.cwd())
    safe = re.sub(r"[^a-z0-9]+", "-", task.lower()).strip("-")[:42] or "task"
    stamp = dt.datetime.now().strftime("%Y%m%d")
    nonce = uuid.uuid4().hex[:8]
    branch = f"codex/{safe}-{stamp}-{nonce}"
    worktree = codex_home() / "worktrees" / f"{safe}-{stamp}-{nonce}" / source.name
    worktree.parent.mkdir(parents=True, exist_ok=True)
    base_commit = run_git(source, "rev-parse", "--verify", f"{base}^{{commit}}")
    run_git(source, "worktree", "add", "-b", branch, str(worktree), base_commit)
    record = {
        "schema": "codex.thread-worktree/v1",
        "task": safe,
        "repository": str(source),
        "worktree": str(worktree.resolve()),
        "branch": branch,
        "base_commit": base_commit,
        "last_commit": base_commit,
        "auto_commit": auto_commit,
        "auto_push": auto_push,
        "active_session_id": None,
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
    }
    atomic_json(registry_path(worktree), record)
    print(f"Created isolated Codex worktree\n{status_text(worktree, record)}\n")
    print("Open a Codex thread with this worktree as its working directory.")
    print("The SessionStart hook binds that thread ID; Stop hooks checkpoint to this task branch.")
    if auto_push:
        print("Each checkpoint is pushed to origin on this task branch; the shared branch is never updated.")


def worktree_status(cwd: str | None = None) -> None:
    root = git_root(cwd or Path.cwd())
    path = registry_path(root)
    if not path.exists():
        print(f"Not registered for thread-aware auto-commit: {root}")
        return
    print(status_text(root, read_json(path)))


def list_worktrees() -> None:
    folder = state_home() / "managed"
    if not folder.exists():
        print("No managed worktrees.")
        return
    records = sorted(folder.glob("*.json"))
    if not records:
        print("No managed worktrees.")
        return
    for path in records:
        try:
            record = read_json(path)
            root = Path(record["worktree"])
            exists = root.is_dir()
            print(f"{record.get('task', '?')} | {record.get('branch', '?')} | {'present' if exists else 'missing'} | {root}")
        except Exception as exc:
            print(f"invalid registry {path}: {exc}")


def hook_start(payload: dict) -> None:
    session_id = payload.get("session_id")
    cwd = payload.get("cwd") or os.getcwd()
    if not isinstance(session_id, str) or not session_id:
        return
    try:
        try:
            root = git_root(cwd)
        except RuntimeError:
            return
        path = registry_path(root)
        if not path.exists():
            return
        with file_lock(state_home() / "locks" / (key(canonical(root)) + ".lock")):
            record = read_json(path)
            if canonical(record.get("worktree", "")) != canonical(root):
                return
            branch = run_git(root, "branch", "--show-current")
            if branch != record.get("branch"):
                emit_hook("Thread auto-commit is disabled: the worktree branch changed from its registered branch.")
                return
            active = record.get("active_session_id")
            if active and active != session_id:
                emit_hook("Thread auto-commit refused this checkout because another Codex thread already owns it. Create a separate worktree for each thread.")
                return
            if run_git(root, "status", "--porcelain=v1", "--untracked-files=all"):
                emit_hook("Thread auto-commit did not bind because this managed worktree was already dirty at thread start.")
                return
            record["active_session_id"] = session_id
            record["last_opened_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
            atomic_json(path, record)
            session = {
                "session_id": session_id,
                "worktree": str(root),
                "branch": branch,
                "state": "active",
                "started_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
            }
            atomic_json(session_path(session_id), session)
        note(f"bound session {session_id} to {root}")
        if record.get("auto_commit"):
            emit_hook(f"Thread-aware local commits are enabled for task '{record['task']}' on branch {branch}; this thread's Stop hook will checkpoint its changes.")
    except Exception as exc:
        emit_hook(f"Thread auto-commit binding failed safely: {exc}")


def hook_stop(payload: dict) -> str | None:
    session_id = payload.get("session_id")
    cwd = payload.get("cwd") or os.getcwd()
    if not isinstance(session_id, str) or not session_id:
        return None
    session_file = session_path(session_id)
    if not session_file.exists():
        return None
    try:
        session = read_json(session_file)
        root = git_root(cwd)
        if session.get("state") != "active" or canonical(session.get("worktree", "")) != canonical(root):
            return None
        managed_file = registry_path(root)
        if not managed_file.exists():
            return None
        with file_lock(state_home() / "locks" / (key(canonical(root)) + ".lock")):
            record = read_json(managed_file)
            if not record.get("auto_commit") or record.get("active_session_id") != session_id:
                return None
            branch = run_git(root, "branch", "--show-current")
            if branch != record.get("branch") or branch != session.get("branch"):
                return "Thread checkpoint skipped: branch identity changed. Changes remain in the worktree."
            changes = run_git(root, "status", "--porcelain=v1", "--untracked-files=all")
            commit = None
            unresolved = run_git(root, "diff", "--name-only", "--diff-filter=U")
            if changes and unresolved:
                return "Thread checkpoint skipped because the worktree has unresolved merge conflicts. Changes remain in place."
            git_dir = Path(run_git(root, "rev-parse", "--git-dir"))
            if not git_dir.is_absolute():
                git_dir = (root / git_dir).resolve()
            if changes and any((git_dir / marker).exists() for marker in ("MERGE_HEAD", "rebase-merge", "rebase-apply", "CHERRY_PICK_HEAD")):
                return "Thread checkpoint skipped because a Git merge, rebase, or cherry-pick is active. Changes remain in place."
            staged = ""
            if changes:
                run_git(root, "add", "-A", "--", ".")
                staged = run_git(root, "diff", "--cached", "--name-only")
                if staged:
                    message = (
                        f"Codex checkpoint: {record['task']}\n\n"
                        f"Codex-Thread-ID: {session_id}\n"
                        f"Codex-Worktree: {branch}\n"
                    )
                    run_git(root, "commit", "--file", "-", input_text=message)
                    commit = run_git(root, "rev-parse", "HEAD")
                    record["last_commit"] = commit
                    record["last_commit_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
                    record["last_commit_files"] = len(staged.splitlines())
                    atomic_json(managed_file, record)
        if record.get("auto_push"):
            try:
                run_git(root, "push", "--set-upstream", "origin", branch)
            except Exception:
                if commit:
                    note(f"committed {commit} locally; push failed for session {session_id}")
                    return f"Committed {commit[:12]} locally, but push to origin failed. The local commit is preserved; inspect Git output privately."
                return "Push retry failed; the local branch is preserved. Inspect Git output privately."
        if commit:
            note(f"committed {commit} for session {session_id} on {branch}")
            pushed = "; pushed to origin" if record.get("auto_push") else ""
            return f"Auto-committed {len(staged.splitlines())} changed paths as {commit[:12]} on {branch}{pushed}."
        return None
    except Exception as exc:
        return f"Thread checkpoint could not commit; changes remain in the worktree: {exc}"


def hook_end(payload: dict) -> None:
    session_id = payload.get("session_id")
    if not isinstance(session_id, str) or not session_id:
        return
    session_file = session_path(session_id)
    if not session_file.exists():
        return
    try:
        session = read_json(session_file)
        root = Path(session["worktree"]).resolve()
        managed_file = registry_path(root)
        with file_lock(state_home() / "locks" / (key(canonical(root)) + ".lock")):
            if managed_file.exists():
                record = read_json(managed_file)
                if record.get("active_session_id") == session_id:
                    record["active_session_id"] = None
                    atomic_json(managed_file, record)
            session["state"] = "ended"
            session["ended_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
            atomic_json(session_file, session)
        note(f"released session {session_id} from {root}")
    except Exception as exc:
        emit_hook(f"Thread worktree release failed safely: {exc}")


def hook_main() -> None:
    try:
        payload = json.load(sys.stdin)
        if not isinstance(payload, dict):
            return emit_hook()
        event = payload.get("hook_event_name")
        if event == "SessionStart":
            hook_start(payload)
        elif event == "Stop":
            emit_hook(hook_stop(payload))
        elif event == "SessionEnd":
            hook_end(payload)
        else:
            emit_hook()
    except Exception as exc:
        emit_hook(f"Thread auto-commit hook failed safely: {exc}")


def is_our_hook(handler: dict) -> bool:
    for item in handler.get("hooks", []) if isinstance(handler, dict) else []:
        if isinstance(item, dict) and "codex-thread-commit-v01" in str(item.get("statusMessage", "")):
            return True
    return False


def install_hooks() -> None:
    home = codex_home()
    runtime_dir = state_home()
    runtime_dir.mkdir(parents=True, exist_ok=True)
    runtime_script = runtime_dir / "thread_commit.py"
    source = Path(__file__).resolve()
    if source != runtime_script.resolve():
        shutil.copy2(source, runtime_script)
    hooks_path = home / "hooks.json"
    document = read_json(hooks_path) if hooks_path.exists() else {"hooks": {}}
    hooks = document.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        raise RuntimeError(f"The hooks field in {hooks_path} is not an object")
    command = f'"{sys.executable}" "{runtime_script}" hook'
    specs = {
        "SessionStart": ("Binding Codex thread to managed worktree [codex-thread-commit-v01]", 15),
        "Stop": ("Creating thread checkpoint [codex-thread-commit-v01]", 60),
        "SessionEnd": ("Releasing managed worktree thread [codex-thread-commit-v01]", 3),
    }
    matchers = {"SessionStart": "startup|resume|clear|compact|fork", "Stop": None, "SessionEnd": "other"}
    for event, (status_message, timeout) in specs.items():
        entries = hooks.setdefault(event, [])
        if not isinstance(entries, list):
            raise RuntimeError(f"The {event} hooks entry in {hooks_path} is not a list")
        entries[:] = [entry for entry in entries if not is_our_hook(entry)]
        hook_spec = {
            "type": "command",
            "command": command,
            "commandWindows": command,
            "timeout": timeout,
            "statusMessage": status_message,
        }
        handler = {"hooks": [hook_spec]}
        if matchers[event]:
            handler["matcher"] = matchers[event]
        entries.append(handler)
    atomic_json(hooks_path, document)
    print(f"Installed thread-aware lifecycle hooks in {hooks_path}")
    print(f"Runtime: {runtime_script}")
    print("Codex must review and trust the new hooks in Settings > Hooks or /hooks before they run.")
    print("Only worktrees created by this tool are eligible; pushes are limited to their task branches.")


def uninstall_hooks() -> None:
    hooks_path = codex_home() / "hooks.json"
    if not hooks_path.exists():
        print("No user hooks.json found.")
        return
    document = read_json(hooks_path)
    hooks = document.get("hooks", {})
    if isinstance(hooks, dict):
        for event, entries in list(hooks.items()):
            if isinstance(entries, list):
                hooks[event] = [entry for entry in entries if not is_our_hook(entry)]
                if not hooks[event]:
                    del hooks[event]
    atomic_json(hooks_path, document)
    runtime_script = state_home() / "thread_commit.py"
    if runtime_script.exists():
        runtime_script.unlink()
    print(f"Removed thread-aware hooks from {hooks_path}; managed worktrees and commits were left untouched.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    create = sub.add_parser("new", help="Create an isolated thread worktree and enable automatic checkpoints")
    create.add_argument("task", help="Short task slug")
    create.add_argument("--base", default="HEAD", help="Local commit or ref to branch from (default: HEAD)")
    create.add_argument("--manual", action="store_true", help="Create a managed worktree without automatic commits")
    create.add_argument("--local-only", action="store_true", help="Commit locally without pushing the task branch to origin")
    show = sub.add_parser("status", help="Show whether the current worktree is managed")
    show.add_argument("--cwd", help="Worktree directory; defaults to the current directory")
    sub.add_parser("list", help="List managed worktrees")
    sub.add_parser("install", help="Install Codex user-level lifecycle hooks")
    sub.add_parser("uninstall", help="Remove this utility's Codex hooks")
    sub.add_parser("hook", help=argparse.SUPPRESS)
    args = parser.parse_args()
    try:
        if args.command == "new":
            new_worktree(args.task, args.base, not args.manual, not args.manual and not args.local_only)
        elif args.command == "status":
            worktree_status(args.cwd)
        elif args.command == "list":
            list_worktrees()
        elif args.command == "install":
            install_hooks()
        elif args.command == "uninstall":
            uninstall_hooks()
        elif args.command == "hook":
            hook_main()
        return 0
    except Exception as exc:
        print(f"thread-commit: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
