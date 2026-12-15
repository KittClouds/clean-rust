"""Scoped stdio adapter for the ORRÆNIX Workbench R02 native worker."""

import argparse
import json
from pathlib import Path
import queue
import subprocess
import sys
import threading


NAME = "orraenix-workbench-r02"
PREFIX = "orraenix_"
MAX_FRAME = 262144
MAX_RESUME = 12000
VERSIONS = {"2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"}
WRITES = {
    "document_publish", "document_patch", "annotation_publish", "working_observation",
    "lifeboat_create", "lifeboat_update", "lifeboat_checkpoint", "lifeboat_prune",
    "lifeboat_fork", "lifeboat_merge", "lifeboat_archive", "view_refresh",
}
EXCLUDED = {"research_publish", "agent_message", "capability_invoke", "maintenance_tick"}
DESTRUCTIVE = {"document_patch", "document_publish", "lifeboat_prune", "lifeboat_merge", "lifeboat_archive"}
LIFEBOAT_REQUESTS = {
    "lifeboat_create": ("key", "revision_id", "access_tier", "title", "document", "commit_id", "idempotency_key"),
    "lifeboat_update": ("key", "expected_current_revision_id", "revision_id", "add_collaborators",
                        "remove_collaborators", "upsert_items", "session_updates", "commit_id", "idempotency_key"),
    "lifeboat_checkpoint": ("key", "expected_current_revision_id", "revision_id", "checkpoint_id", "label",
                            "summary", "commit_id", "idempotency_key"),
    "lifeboat_prune": ("key", "expected_current_revision_id", "revision_id", "condense_items", "retire_items",
                       "drop_transient_ids", "commit_id", "idempotency_key"),
    "lifeboat_fork": ("source", "target_key", "target_revision_id", "rationale", "commit_id", "idempotency_key"),
    "lifeboat_merge": ("target_key", "expected_target_revision_id", "new_target_revision_id", "source_capsule",
                       "conflict_resolutions", "rationale", "commit_id", "idempotency_key"),
    "lifeboat_archive": ("key", "expected_current_revision_id", "revision_id", "rationale", "commit_id", "idempotency_key"),
}
CAPSULE_KEY = {"type": "object", "required": ["domain_id", "local_id"], "properties": {
    "domain_id": {"const": "notebook"}, "local_id": {"type": "string"},
}}
CAPSULE_REF = {"type": "object", "required": ["key", "revision_id"], "properties": {
    "key": CAPSULE_KEY, "revision_id": {"type": "string"},
}}
ARRAY_FIELDS = {"add_collaborators", "remove_collaborators", "upsert_items", "session_updates",
                "condense_items", "retire_items", "drop_transient_ids", "conflict_resolutions", "include_item_ids"}
NOTE_OPTIONAL = {
    "expected_revision": {"type": "string", "description": "Pin the current revision to revise an existing note."},
    "shared": {"type": "boolean", "description": "Explicitly choose visibility to members of the Notebook domain."},
    "start": {"type": "integer", "minimum": 0, "description": "UTF-8 byte offset. Omit to append."},
    "end": {"type": "integer", "minimum": 0, "description": "Exclusive byte offset. Omit for insertion."},
}


def request(method, request_id, params):
    return dict(jsonrpc="2.0", id=request_id, method=method, params=params)


def parse_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate field")
        result[key] = value
    return result


class Workbench:
    def __init__(self, worker, config):
        self.worker = worker.resolve(strict=True)
        self.config = config.resolve(strict=True)
        host = json.loads(self.config.read_bytes(), object_pairs_hook=parse_object)
        self.writable = set(host.get("writable", [])) & {"notebook"}
        self.lexical_worker = None
        self.lexical_replies = None
        if host.get("allow_functional_execution", False):
            raise ValueError("This adapter requires a host without capability execution")
        listed = self.native("tools/list", {})["result"]["tools"]
        self.tools = {
            PREFIX + item["name"]: self.describe(item)
            for item in listed
            if item["name"] not in EXCLUDED and (item["name"] not in WRITES or self.writable)
        }

    def native(self, method, args):
        messages = [request("initialize", 1, {"protocolVersion": "2024-11-05"}), request(method, 2, args)]
        ran = subprocess.run(
            [str(self.worker), "serve", str(self.config)],
            input="".join(json.dumps(m) + "\n" for m in messages),
            capture_output=True, encoding="utf-8", check=True, timeout=15,
        )
        replies = [json.loads(line) for line in ran.stdout.splitlines()]
        if [reply.get("id") for reply in replies] != [1, 2] or "error" in replies[0]:
            raise ValueError("Native workspace response incomplete")
        return replies[1]

    def close_lexical_worker(self):
        child, self.lexical_worker = self.lexical_worker, None
        self.lexical_replies = None
        if child is not None:
            child.kill()
            child.wait()
            child.stdin.close()
            child.stdout.close()

    def native_lexical(self, args):
        if self.lexical_worker is None:
            child = subprocess.Popen(
                [str(self.worker), "serve", str(self.config)],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            )
            replies = queue.Queue(maxsize=1)
            self.lexical_worker, self.lexical_replies = child, replies

            def read_replies():
                try:
                    while line := child.stdout.readline(MAX_FRAME + 1):
                        if len(line) > MAX_FRAME:
                            break
                        replies.put_nowait(json.loads(line))
                except (OSError, ValueError, queue.Full):
                    pass

            threading.Thread(target=read_replies, daemon=True).start()
            initialized = self.lexical_exchange(
                request("initialize", 1, {"protocolVersion": "2024-11-05"})
            )
            if "error" in initialized:
                raise ValueError("Lexical worker initialization failed")
        return self.lexical_exchange(
            request("tools/call", 2, {"name": "lexical_lookup", "arguments": args})
        )

    def lexical_exchange(self, message):
        # Only the lexical snapshot is retained. Other calls keep their existing worker path.
        frame = (json.dumps(message, ensure_ascii=False) + "\n").encode("utf-8")
        if len(frame) > 4096:
            raise ValueError("Lexical request exceeds frame budget")
        self.lexical_worker.stdin.write(frame)
        self.lexical_worker.stdin.flush()
        reply = self.lexical_replies.get(timeout=15)
        if not isinstance(reply, dict) or reply.get("id") != message["id"]:
            raise ValueError("Incomplete lexical worker response")
        return reply

    @staticmethod
    def describe(item):
        native_name = item["name"]
        item["name"] = PREFIX + native_name
        item["annotations"] = {"readOnlyHint": native_name not in WRITES, "openWorldHint": False}
        if native_name in WRITES:
            item["annotations"]["destructiveHint"] = native_name in DESTRUCTIVE
            item["inputSchema"]["properties"]["domain"] = {"type": "string", "enum": ["notebook"]}
        props = item["inputSchema"]["properties"]
        if native_name == "document_publish":
            props.update({k: NOTE_OPTIONAL[k] for k in ("expected_revision", "shared")})
        elif native_name == "document_patch":
            props.update({k: NOTE_OPTIONAL[k] for k in ("start", "end")})
        if native_name in LIFEBOAT_REQUESTS:
            fields = LIFEBOAT_REQUESTS[native_name]
            shape = {k: {"type": "array"} if k in ARRAY_FIELDS else {"type": "string"} for k in fields}
            for k in set(fields) & {"key", "target_key"}:
                shape[k] = CAPSULE_KEY
            for k in set(fields) & {"source", "source_capsule"}:
                shape[k] = CAPSULE_REF
            if native_name == "lifeboat_create":
                shape["document"] = {"type": "object", "description": "CapsuleDocument with schema_version 1, project and "
                                    "capsule IDs, curator, active status, persona, orientation, execution state, "
                                    "retention policy, sessions, items, merge lineage and checkpoints."}
                shape["access_tier"] = {"type": "string", "enum": ["private", "domain_shared"]}
            elif native_name == "lifeboat_merge":
                shape["include_item_ids"] = {"type": "array", "items": {"type": "string"}}
            props["request"].update(required=list(fields), properties=shape,
                                   description="Native capsule operation. Use exact pinned revision IDs.")
        return item

    def dispatch(self, method, params):
        if method == "initialize":
            version = params.get("protocolVersion")
            version = version if isinstance(version, str) and version in VERSIONS else "2025-11-25"
            return {"result": {"protocolVersion": version,
                               "serverInfo": {"name": NAME, "version": "0.2.0"}, "capabilities": {"tools": {}}}}
        if method == "ping":
            return {"result": {}}
        if method == "tools/list":
            return {"result": {"tools": list(self.tools.values())}}
        if method != "tools/call":
            return problem(-32601, "Operation unavailable")
        public = params.get("name")
        args = params.get("arguments", {})
        if not isinstance(public, str) or public not in self.tools or not isinstance(args, dict):
            return problem(-32602, "Unknown tool or invalid arguments")
        name = public.removeprefix(PREFIX)
        if name in WRITES and (not isinstance(args.get("domain"), str) or args["domain"] not in self.writable):
            return problem(-32602, "This host grants writes in the Notebook domain only")
        if name == "lifeboat_resume" and isinstance(args.get("request"), dict):
            limit = args["request"].get("max_bytes")
            if limit is not None and (type(limit) is not int or not 1 <= limit <= MAX_RESUME):
                return problem(-32602, "Resume budget must be between 1 and 12000 bytes")
            args["request"]["max_bytes"] = limit or MAX_RESUME
        try:
            if name == "lexical_lookup":
                reply = self.native_lexical(args)
            else:
                reply = self.native("tools/call", {"name": name, "arguments": args})
        except (OSError, ValueError, subprocess.SubprocessError, queue.Empty):
            if name == "lexical_lookup":
                self.close_lexical_worker()
            return problem(-32000, "Native workspace unavailable. Reuse the same operation ID on retry.")
        return {k: reply[k] for k in ("result", "error") if k in reply}


def problem(code, message):
    return {"error": {"code": code, "message": message}}


def serve(adapter):
    sys.stdout.reconfigure(encoding="utf-8")
    while line := sys.stdin.buffer.readline(MAX_FRAME + 1):
        if len(line) > MAX_FRAME:
            raise SystemExit("Workspace request exceeds frame budget")
        try:
            call = json.loads(line, object_pairs_hook=parse_object)
        except (ValueError, RecursionError):
            call = None
        reply = problem(-32600, "Invalid request")
        response_id = None
        if isinstance(call, dict) and call.get("jsonrpc") == "2.0" and isinstance(call.get("method"), str):
            if "id" not in call:
                continue
            response_id = call["id"]
            params = call.get("params", {})
            if isinstance(params, dict):
                reply = adapter.dispatch(call["method"], params)
        print(json.dumps(dict(jsonrpc="2.0", id=response_id, **reply), ensure_ascii=False, separators=(",", ":")), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worker", type=Path)
    parser.add_argument("config", type=Path)
    parsed = parser.parse_args()
    workbench = Workbench(parsed.worker, parsed.config)
    try:
        serve(workbench)
    finally:
        workbench.close_lexical_worker()
