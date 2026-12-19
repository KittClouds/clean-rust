#!/usr/bin/env python3
"""Mirror shared ORRAENIX evidence into Odin and publish searchable Odin projections."""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import logging
import os
import queue
import re
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any


REPO = Path(__file__).resolve().parents[3]
ODIN_ROOT = REPO / "Orraea-Odin"
TARGET_ROOT = Path(r"D:\orraenix-r08-live\odin-library-mirror")
PAYLOAD_ROOT = TARGET_ROOT / "payloads"
STATE_ROOT = TARGET_ROOT / "state"
LOG_ROOT = TARGET_ROOT / "logs"
MIRROR_EXE = TARGET_ROOT / "bin" / "orraenix-mirror.exe"
WORKSPACE_EXE = Path(r"D:\orraenix-workbench-r02\orraenix-workspace.exe")
WORKBENCH_CONFIG = Path(r"D:\orraenix-workbench-r02\website-agent.json")
FOUNDRY_CLEAN_RUST = Path(r"C:\Users\shuga\.codex\worktrees\clean-rust-20261215\clean-rust")
FOUNDRY_PROJECTION_ROOT = FOUNDRY_CLEAN_RUST / "program-infrastructure" / "orraenix-r08-live"
FOUNDRY_BRANCH = "codex/odin-foundry-exposure-20261219"
ODIN_STORE_ROOT = TARGET_ROOT / "store"
BATCH_PATH = TARGET_ROOT / "state" / "current-batch.json"
STATE_PATH = STATE_ROOT / "mirror-state-v1.json"
PROJECTION_MANIFEST = FOUNDRY_PROJECTION_ROOT / "odin-search-projection-manifest.json"
MAX_SOURCE_READ = 16_384
PAGE_SIZE = 128
BATCH_SIZE = 32
PROJECTION_REFRESH_SECONDS = 300
MAX_FRAME = 8 * 1024 * 1024
PROC_DECL = re.compile(r"^\s*([A-Za-z_]\w*)\s*::\s*proc\b")
TYPE_DECL = re.compile(r"^\s*([A-Za-z_]\w*)\s*::\s*struct\b")


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def atomic_json(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    raw = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    with tmp.open("wb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, path)


def path_within(path: Path, root: Path) -> bool:
    try:
        path.resolve().relative_to(root.resolve())
        return True
    except ValueError:
        return False


@contextlib.contextmanager
def worker_lock():
    import msvcrt

    STATE_ROOT.mkdir(parents=True, exist_ok=True)
    lock_path = STATE_ROOT / "worker.lock"
    with lock_path.open("a+b") as lock_file:
        lock_file.seek(0, os.SEEK_END)
        if lock_file.tell() == 0:
            lock_file.write(b"\0")
            lock_file.flush()
        lock_file.seek(0)
        try:
            msvcrt.locking(lock_file.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            yield False
            return
        try:
            yield True
        finally:
            lock_file.seek(0)
            msvcrt.locking(lock_file.fileno(), msvcrt.LK_UNLCK, 1)


def projection_source(data: bytes, source_path: str, source_hash: str) -> bytes:
    text = data.decode("utf-8")
    lines = text.splitlines(keepends=True)
    trailing_newline = data.endswith((bytes((10,)), bytes((13,))))
    out = [
        '"""Search-only projection of Odin source. Do not execute these generated aliases."""\n',
        f'SOURCE_PATH = {json.dumps(source_path, ensure_ascii=True)}\n',
        f'SOURCE_SHA256 = {json.dumps(source_hash)}\n',
        f"SOURCE_BYTES = {len(data)}\n",
        f"SOURCE_TRAILING_NEWLINE = {trailing_newline!r}\n",
        "\n",
    ]
    for line_number, line in enumerate(lines, 1):
        proc = PROC_DECL.match(line)
        typ = TYPE_DECL.match(line)
        match = proc or typ
        if match:
            name = match.group(1)
            kind = "proc" if proc else "type"
            out.append(f"# Search alias for Odin {kind} at {source_path}:{line_number}\n")
            if kind == "proc":
                out.append(f"def {name}(*args, **kwargs):\n")
                out.append('    """Search projection only; see exact Odin source comments below."""\n')
                out.append('    raise NotImplementedError("Odin search projection")\n\n')
            else:
                out.append(f"class {name}:\n")
                out.append('    """Search projection only; see exact Odin source comments below."""\n\n')
    out.append("# BEGIN_EXACT_ODIN_SOURCE_LINES; remove the leading '#| ' from each line to recover source bytes.\n")
    for line in lines:
        if line.endswith("\r\n"):
            out.append("#| " + line)
        elif line.endswith("\n") or line.endswith("\r"):
            out.append("#| " + line)
        else:
            out.append("#| " + line + "\n")
    if not lines:
        out.append("#|\n")
    out.append("# END_EXACT_ODIN_SOURCE_LINES\n")
    return "".join(out).encode("utf-8")


def commit_projection(current_paths: list[str], stale_paths: list[str]) -> str | None:
    def git(*args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(["git", "-C", str(FOUNDRY_CLEAN_RUST), *args], capture_output=True, text=True, encoding="utf-8")

    branch = git("branch", "--show-current")
    if branch.returncode != 0 or branch.stdout.strip() != FOUNDRY_BRANCH:
        logging.warning("Foundry projection commit skipped: active exposure branch does not match")
        return None
    staged_before = git("diff", "--cached", "--name-only")
    if staged_before.returncode != 0 or staged_before.stdout.strip():
        logging.warning("Foundry projection commit skipped: pre-existing staged changes detected")
        return None
    projection_dir = FOUNDRY_PROJECTION_ROOT.relative_to(FOUNDRY_CLEAN_RUST).as_posix()
    manifest_rel = PROJECTION_MANIFEST.relative_to(FOUNDRY_CLEAN_RUST).as_posix()
    current_git_paths = {f"{projection_dir}/{path}" for path in current_paths}
    stale_git_paths = {f"{projection_dir}/{path}" for path in stale_paths}
    allowed = current_git_paths | stale_git_paths | {manifest_rel}
    additions = sorted(current_git_paths | {manifest_rel})
    for start in range(0, len(additions), 64):
        result = git("add", "--", *additions[start : start + 64])
        if result.returncode != 0:
            raise RuntimeError("Could not stage the generated Odin projection")
    deletions = sorted(stale_git_paths - current_git_paths)
    for start in range(0, len(deletions), 64):
        paths = deletions[start : start + 64]
        tracked_paths = []
        for path in paths:
            tracked = git("ls-files", "--error-unmatch", "--", path)
            if tracked.returncode == 0:
                tracked_paths.append(path)
        if not tracked_paths:
            continue
        result = git("add", "-u", "--", *tracked_paths)
        if result.returncode != 0:
            raise RuntimeError("Could not stage stale generated projections")
    staged = git("diff", "--cached", "--name-only")
    if staged.returncode != 0:
        raise RuntimeError("Could not verify staged Odin projection paths")
    staged_paths = {line for line in staged.stdout.splitlines() if line}
    if not staged_paths:
        return git("rev-parse", "HEAD").stdout.strip()
    if not staged_paths.issubset(allowed):
        raise RuntimeError("Generated Odin commit contains a path outside its projection manifest")
    commit = git("-c", "user.name=ORRAENIX Odin mirror", "-c", "user.email=orraenix-odin-mirror@localhost", "-c", "commit.gpgsign=false", "commit", "-m", "Refresh searchable Odin source projection")
    if commit.returncode != 0:
        detail = commit.stderr.strip() or commit.stdout.strip() or f"exit code {commit.returncode}"
        raise RuntimeError(f"Generated Odin projection commit failed: {detail}")
    head = git("rev-parse", "HEAD")
    if head.returncode != 0:
        raise RuntimeError("Generated Odin projection commit could not be read back")
    return head.stdout.strip()


def refresh_projection(limit: int | None = None) -> dict[str, int | str]:
    if not ODIN_ROOT.is_dir():
        raise RuntimeError(f"Odin source root unavailable: {ODIN_ROOT}")
    FOUNDRY_PROJECTION_ROOT.mkdir(parents=True, exist_ok=True)
    previous: dict[str, Any] = {}
    if PROJECTION_MANIFEST.exists():
        previous = json.loads(PROJECTION_MANIFEST.read_text(encoding="utf-8"))
    old_paths = {item["projection_path"] for item in previous.get("sources", [])}
    sources: list[dict[str, Any]] = []
    written = 0
    for source in sorted(ODIN_ROOT.rglob("*.odin")):
        if limit is not None and len(sources) >= limit:
            break
        if any(part.lower() in {"target", "node_modules", ".git"} for part in source.parts):
            continue
        data = source.read_bytes()
        source_hash = sha256(data)
        relative = source.relative_to(REPO).as_posix()
        slug = re.sub(r"[^A-Za-z0-9._-]+", "_", relative)
        projection_rel = f"odin-search__{slug}__{source_hash[:12]}.py"
        target = FOUNDRY_PROJECTION_ROOT / projection_rel
        if not path_within(target, FOUNDRY_PROJECTION_ROOT):
            raise RuntimeError("projection path escaped its authorized root")
        projected = projection_source(data, relative, source_hash)
        projection_hash = sha256(projected)
        if not target.exists() or sha256(target.read_bytes()) != projection_hash:
            target.parent.mkdir(parents=True, exist_ok=True)
            tmp = target.with_suffix(target.suffix + ".tmp")
            tmp.write_bytes(projected)
            os.replace(tmp, target)
            written += 1
        sources.append({
            "source_path": relative,
            "source_bytes": len(data),
            "source_sha256": source_hash,
            "projection_path": projection_rel,
            "projection_bytes": len(projected),
            "projection_sha256": projection_hash,
        })
    current = {item["projection_path"] for item in sources}
    removed = 0
    for stale in sorted(old_paths - current):
        target = FOUNDRY_PROJECTION_ROOT / stale
        if target.suffix == ".py" and path_within(target, FOUNDRY_PROJECTION_ROOT) and target.is_file():
            target.unlink()
            removed += 1
    manifest = {
        "schema": "orraenix.odin-search-projection/v1",
        "source_root": "Orraea-Odin",
        "projection_root": "program-infrastructure/orraenix-r08-live (flat generated odin-search__*.py files)",
        "encoding": "UTF-8 source lines prefixed with '#| '; strip each prefix and restore the trailing newline flag from each projection header",
        "source_count": len(sources),
        "sources": sources,
    }
    atomic_json(PROJECTION_MANIFEST, manifest)
    current_paths = [item["projection_path"] for item in sources]
    foundry_commit = commit_projection(current_paths, sorted(old_paths - current))
    return {"source_count": len(sources), "written": written, "removed": removed, "manifest_sha256": sha256(PROJECTION_MANIFEST.read_bytes()), "foundry_commit": foundry_commit or "deferred"}


class NativeMcp:
    """One persistent, credential-silent stdio session to the authorized R02 read profile."""

    def __init__(self) -> None:
        for path in (WORKSPACE_EXE, WORKBENCH_CONFIG):
            if not path.is_file():
                raise RuntimeError(f"Workbench adapter input is missing: {path.name}")
        self.proc = subprocess.Popen(
            [str(WORKSPACE_EXE), "serve", str(WORKBENCH_CONFIG)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self.responses: queue.Queue[dict[str, Any] | BaseException] = queue.Queue()
        threading.Thread(target=self._read_stdout, daemon=True).start()
        self.next_id = 1
        self.request("initialize", {"protocolVersion": "2024-11-05"})
        listed = self.request("tools/list", {})
        tools = listed.get("result", {}).get("tools", [])
        names = {tool.get("name") for tool in tools}
        if not {"records_list", "record_inspect", "source_read"}.issubset(names):
            raise RuntimeError("Workbench read catalog lacks the three mirror tools")

    def _read_stdout(self) -> None:
        assert self.proc.stdout is not None
        try:
            while True:
                line = self.proc.stdout.readline(MAX_FRAME + 1)
                if not line:
                    self.responses.put(RuntimeError("Workbench MCP process closed its output"))
                    return
                if len(line.encode("utf-8")) > MAX_FRAME:
                    self.responses.put(RuntimeError("Workbench MCP response exceeded frame limit"))
                    return
                self.responses.put(json.loads(line))
        except BaseException as exc:
            self.responses.put(exc)

    def request(self, method: str, params: dict[str, Any]) -> dict[str, Any]:
        if self.proc.poll() is not None:
            raise RuntimeError("Workbench MCP process exited")
        request_id = self.next_id
        self.next_id += 1
        assert self.proc.stdin is not None
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": request_id, "method": method, "params": params}, separators=(",", ":")) + "\n")
        self.proc.stdin.flush()
        response = self.responses.get(timeout=60)
        if isinstance(response, BaseException):
            raise RuntimeError("Workbench MCP response reader failed") from response
        if response.get("id") != request_id:
            raise RuntimeError("Workbench MCP response ID mismatch")
        if "error" in response:
            raise RuntimeError(f"Workbench MCP error {response['error'].get('code')}")
        return response

    def call(self, name: str, args: dict[str, Any]) -> Any:
        response = self.request("tools/call", {"name": name, "arguments": args})
        result = response.get("result", {})
        if result.get("isError"):
            raise RuntimeError(f"Workbench tool {name} returned an error")
        content = result.get("content", [])
        text = next((item.get("text") for item in content if item.get("type") == "text"), None)
        if text is None:
            raise RuntimeError(f"Workbench tool {name} returned no text payload")
        try:
            return json.loads(text)
        except json.JSONDecodeError as exc:
            raise RuntimeError(f"Workbench tool {name} returned non-JSON data") from exc

    def close(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=3)


def reference_key(ref: dict[str, str]) -> str:
    return "\x1f".join((ref["domain"], ref["local_id"], ref["revision_id"]))


def list_all(client: NativeMcp, domain: str) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    after: str | None = None
    while True:
        args: dict[str, Any] = {"domain": domain, "limit": PAGE_SIZE}
        if after is not None:
            args["after_local_id"] = after
        page = client.call("records_list", args)
        if not isinstance(page, list):
            raise RuntimeError(f"Unexpected {domain} listing shape")
        if not page:
            break
        rows.extend(page)
        new_after = page[-1].get("key", {}).get("local_id")
        if not isinstance(new_after, str) or new_after == after:
            raise RuntimeError(f"{domain} listing cursor failed to advance")
        after = new_after
        if len(page) < PAGE_SIZE:
            break
    return rows


def candidate_ref(domain: str, row: dict[str, Any]) -> dict[str, str]:
    return {
        "domain": domain,
        "local_id": str(row["key"]["local_id"]),
        "revision_id": str(row["revision_id"]),
    }


def current_candidates(client: NativeMcp) -> list[dict[str, str]]:
    out: dict[str, dict[str, str]] = {}
    for row in list_all(client, "notebook"):
        if row.get("access_tier") == "domain_shared":
            ref = candidate_ref("notebook", row)
            out[reference_key(ref)] = ref
    for row in list_all(client, "library"):
        local_id = row.get("key", {}).get("local_id", "")
        if row.get("access_tier") == "domain_shared" and (local_id.startswith("research:run:") or local_id.startswith("research:artifact:")):
            ref = candidate_ref("library", row)
            out[reference_key(ref)] = ref
    return list(out.values())


def linked_notebook_refs(value: Any) -> list[dict[str, str]]:
    found: dict[str, dict[str, str]] = {}
    stack = [value]
    while stack:
        item = stack.pop()
        if isinstance(item, dict):
            key = item.get("key")
            revision = item.get("revision_id")
            if isinstance(key, dict) and key.get("domain_id") == "notebook" and isinstance(key.get("local_id"), str) and isinstance(revision, str):
                ref = {"domain": "notebook", "local_id": key["local_id"], "revision_id": revision}
                found[reference_key(ref)] = ref
            stack.extend(item.values())
        elif isinstance(item, list):
            stack.extend(item)
    return list(found.values())


def fetch_record(client: NativeMcp, ref: dict[str, str]) -> tuple[dict[str, Any], bytes]:
    reference = {"key": {"domain_id": ref["domain"], "local_id": ref["local_id"]}, "revision_id": ref["revision_id"]}
    meta = client.call("record_inspect", {"domain": ref["domain"], "reference": reference})
    if meta.get("key", {}).get("local_id") != ref["local_id"] or meta.get("revision_id") != ref["revision_id"]:
        raise RuntimeError("Pinned source identity did not match inspect response")
    if meta.get("access_tier") != "domain_shared":
        raise PermissionError("Pinned source is not shared")
    length = meta.get("payload_length")
    digest = str(meta.get("payload_digest", "")).lower()
    if type(length) is not int or length < 0 or not re.fullmatch(r"[0-9a-f]{64}", digest):
        raise RuntimeError("Pinned source has invalid length or SHA-256 metadata")
    payload = bytearray()
    for offset in range(0, length, MAX_SOURCE_READ):
        amount = min(MAX_SOURCE_READ, length - offset)
        part = client.call("source_read", {"domain": ref["domain"], "reference": reference, "offset": offset, "length": amount, "binary": True})
        if part.get("offset") != offset or part.get("length") != amount or not isinstance(part.get("data"), list):
            raise RuntimeError("Exact source range response did not match request")
        chunk = bytes(part["data"])
        if len(chunk) != amount:
            raise RuntimeError("Exact source range was short")
        payload.extend(chunk)
    raw = bytes(payload)
    if len(raw) != length or sha256(raw) != digest:
        raise RuntimeError("Source payload failed exact length/SHA-256 verification")
    return meta, raw


def write_payload(raw: bytes, digest: str) -> str:
    PAYLOAD_ROOT.mkdir(parents=True, exist_ok=True)
    relative = f"{digest}.bin"
    path = PAYLOAD_ROOT / relative
    if path.exists():
        if sha256(path.read_bytes()) != digest:
            raise RuntimeError("Content-addressed payload file failed SHA-256 verification")
    else:
        tmp = path.with_suffix(".bin.tmp")
        tmp.write_bytes(raw)
        os.replace(tmp, path)
    return relative


def load_state() -> dict[str, Any]:
    if STATE_PATH.exists():
        state = json.loads(STATE_PATH.read_text(encoding="utf-8"))
        if state.get("schema") != "orraenix.odin-mirror-state/v1":
            raise RuntimeError("Unsupported mirror state schema")
        return state
    return {"schema": "orraenix.odin-mirror-state/v1", "records": {}, "linked_refs": {}, "pending": [], "skipped_restricted": 0}


def enqueue_pending(state: dict[str, Any], refs: list[dict[str, str]]) -> None:
    pending = {reference_key(item) for item in state["pending"]}
    processed = set(state["records"])
    for ref in refs:
        key = reference_key(ref)
        if key not in pending and key not in processed:
            state["pending"].append(ref)
            pending.add(key)


def run_odin(batch_items: list[dict[str, Any]]) -> dict[str, int]:
    atomic_json(BATCH_PATH, {"schema": "orraenix.odin-mirror-batch/v1", "records": batch_items})
    completed = subprocess.run(
        [str(MIRROR_EXE), "apply", str(BATCH_PATH), str(PAYLOAD_ROOT), str(ODIN_STORE_ROOT)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        timeout=300,
    )
    if completed.returncode != 0:
        raise RuntimeError(f"Odin mirror writer exited {completed.returncode}: {completed.stderr[-500:]}")
    receipt = json.loads(completed.stdout)
    if receipt.get("schema") != "orraenix.odin-mirror-receipt/v1" or receipt.get("records") != len(batch_items):
        raise RuntimeError("Odin mirror writer returned an incomplete receipt")
    return {"imported": int(receipt["imported"]), "unchanged": int(receipt["unchanged"])}


def process_batch(client: NativeMcp, state: dict[str, Any], limit: int) -> dict[str, int]:
    work = state["pending"][:limit]
    if not work:
        return {"imported": 0, "unchanged": 0, "records": 0, "links": 0}
    prepared: list[dict[str, Any]] = []
    verified: list[tuple[str, dict[str, Any], str, int]] = []
    discovered_links: dict[str, list[dict[str, str]]] = {}
    restricted = 0
    for ref in work:
        key = reference_key(ref)
        try:
            meta, payload = fetch_record(client, ref)
        except PermissionError:
            restricted += 1
            verified.append((key, {}, "", 0))
            continue
        digest = sha256(payload)
        relative = write_payload(payload, digest)
        item = {
            "domain": ref["domain"],
            "source_local_id": ref["local_id"],
            "source_revision_id": ref["revision_id"],
            "source_digest": digest,
            "payload_length": len(payload),
            "payload_file": relative,
            "title": meta.get("title", ref["local_id"]),
            "family": meta.get("family", "source"),
            "record_kind": meta.get("record_kind", "document"),
            "lifecycle": meta.get("lifecycle", "unknown"),
            "access_tier": meta["access_tier"],
            "source_owner": meta.get("owner_principal_id", "unavailable"),
        }
        prepared.append(item)
        verified.append((key, meta, digest, len(payload)))
        if ref["domain"] == "library":
            try:
                parsed = json.loads(payload.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                parsed = None
            if parsed is not None:
                linked = linked_notebook_refs(parsed)
                discovered_links[key] = linked
    receipt = run_odin(prepared) if prepared else {"imported": 0, "unchanged": 0}
    if receipt["imported"] + receipt["unchanged"] != len(prepared):
        raise RuntimeError("Odin mirror counts did not cover every prepared source")
    processed_now = {reference_key(ref) for ref in work}
    state["pending"] = [ref for ref in state["pending"] if reference_key(ref) not in processed_now]
    for key, meta, digest, length in verified:
        if not meta:
            state["skipped_restricted"] += 1
            state.setdefault("restricted_refs", []).append(key)
            continue
        state["records"][key] = {
            "domain": meta["key"]["domain_id"],
            "local_id": meta["key"]["local_id"],
            "revision_id": meta["revision_id"],
            "payload_digest": digest,
            "payload_length": length,
            "verified": True,
        }
        if key in discovered_links:
            state["linked_refs"][key] = discovered_links[key]
    linked_count = 0
    for refs in discovered_links.values():
        linked_count += len(refs)
        enqueue_pending(state, refs)
    atomic_json(STATE_PATH, state)
    return {"imported": receipt["imported"], "unchanged": receipt["unchanged"], "records": len(prepared), "links": linked_count, "restricted": restricted}


def scan_and_queue(client: NativeMcp, state: dict[str, Any]) -> dict[str, int | str]:
    candidates = current_candidates(client)
    enqueue_pending(state, candidates)
    for refs in state["linked_refs"].values():
        enqueue_pending(state, refs)
    atomic_json(STATE_PATH, state)
    return {"current_shared_and_linked_candidates": len(candidates), "pending": len(state["pending"])}


def configure_logging() -> None:
    LOG_ROOT.mkdir(parents=True, exist_ok=True)
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        handlers=[logging.FileHandler(LOG_ROOT / "mirror-worker.log", encoding="utf-8"), logging.StreamHandler(sys.stdout)],
    )


def run(args: argparse.Namespace) -> int:
    configure_logging()
    for path in (TARGET_ROOT, PAYLOAD_ROOT, STATE_ROOT, LOG_ROOT, ODIN_STORE_ROOT):
        path.mkdir(parents=True, exist_ok=True)
    with worker_lock() as locked:
        if not locked:
            logging.info("Another mirror worker holds the exclusive lock; this invocation exits")
            return 0
        if args.project_only:
            logging.info("Odin projection refreshed: %s", refresh_projection(args.projection_limit))
            return 0
        if not MIRROR_EXE.is_file():
            raise RuntimeError("Odin mirror executable is not built")
        state = load_state()
        max_records = args.max_records
        client: NativeMcp | None = None
        failures = 0
        last_projection_refresh = 0.0
        while True:
            try:
                now = time.monotonic()
                if not state["pending"] or now - last_projection_refresh >= PROJECTION_REFRESH_SECONDS:
                    projection = refresh_projection()
                    last_projection_refresh = time.monotonic()
                    if projection["written"] or projection["removed"]:
                        logging.info("Odin projection refreshed: %s", json.dumps(projection, separators=(",", ":")))
                if client is None:
                    client = NativeMcp()
                    failures = 0
            except Exception:
                if not args.watch:
                    raise
                failures += 1
                logging.exception("Mirror connection/setup failed; retrying")
                if client is not None:
                    client.close()
                    client = None
                time.sleep(min(args.poll_seconds, 5 * (2 ** min(failures, 6))))
                continue
            try:
                if not state["pending"]:
                    scan = scan_and_queue(client, state)
                    logging.info("ORRAENIX scan complete: %s", json.dumps(scan, separators=(",", ":")))
                if not state["pending"]:
                    if not args.watch:
                        client.close()
                        return 0
                    time.sleep(args.poll_seconds)
                    continue
                limit = min(BATCH_SIZE, max_records) if max_records else BATCH_SIZE
                outcome = process_batch(client, state, limit)
                logging.info("Mirror batch complete: %s pending=%d", json.dumps(outcome, separators=(",", ":")), len(state["pending"]))
                if max_records is not None:
                    max_records -= outcome["records"]
                    if max_records <= 0 or not state["pending"]:
                        client.close()
                        return 0
            except Exception:
                if not args.watch:
                    raise
                failures += 1
                logging.exception("Mirror cycle failed safely; retrying")
                if client is not None:
                    client.close()
                    client = None
                time.sleep(min(args.poll_seconds, 5 * (2 ** min(failures, 6))))
        if client is not None:
            client.close()
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--watch", action="store_true", help="run continuously and poll for new ORRAENIX heads")
    parser.add_argument("--project-only", action="store_true", help="refresh the searchable Odin source projection only")
    parser.add_argument("--projection-limit", type=int, default=None, help=argparse.SUPPRESS)
    parser.add_argument("--max-records", type=int, default=None, help="limit this run to this many mirrored source records")
    parser.add_argument("--poll-seconds", type=int, default=300)
    args = parser.parse_args()
    if args.poll_seconds < 30:
        parser.error("--poll-seconds must be at least 30")
    if args.max_records is not None and args.max_records < 1:
        parser.error("--max-records must be positive")
    if args.projection_limit is not None and args.projection_limit < 1:
        parser.error("--projection-limit must be positive")
    try:
        return run(args)
    except Exception as exc:
        configure_logging()
        logging.exception("Mirror worker stopped safely: %s", type(exc).__name__)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
