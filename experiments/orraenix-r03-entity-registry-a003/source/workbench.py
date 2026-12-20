"""Persistent stdio bridge for the ORRÆNIX R03 Observatory over native workers."""

import argparse
import json
from pathlib import Path
import queue
import subprocess
import sys
import threading

from legacy_schemas import schema_for_legacy


NAME = "orraenix-workbench-r03"
PREFIX = "orraenix_"
MAX_FRAME = 262144
MAX_RESUME = 12000
MAX_EVIDENCE_BYTES = 16384
VERSIONS = {"2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"}
WRITES = {
    "document_publish", "document_patch", "annotation_publish", "working_observation",
    "lifeboat_create", "lifeboat_update", "lifeboat_checkpoint", "lifeboat_prune",
    "lifeboat_fork", "lifeboat_merge", "lifeboat_archive", "view_refresh", "connection_propose",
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
                "condense_items", "retire_items", "drop_transient_ids", "conflict_resolutions", "include_item_ids",
                "expand_item_ids"}
NOTE_OPTIONAL = {
    "expected_revision": {"type": "string", "description": "Pin the current revision to revise an existing note."},
    "shared": {"type": "boolean", "description": "Explicitly choose visibility to members of the Notebook domain."},
    "start": {"type": "integer", "minimum": 0, "description": "UTF-8 byte offset. Omit to append."},
    "end": {"type": "integer", "minimum": 0, "description": "Exclusive byte offset. Omit for insertion."},
}
R03_TOOL_SCHEMAS = {
    "lexical_lookup": {
        "description": "Exact Chrysalis lookup on a pinned generation and revision; returns only authorized current source references.",
        "schema": {"type":"object","required":["domain","generation","snapshot_sha256","key"],"additionalProperties":False,
            "properties":{"domain":{"type":"string","minLength":1},"generation":{"type":"object","required":["generation_id","revision_id"],"additionalProperties":False,
                    "properties":{"generation_id":{"type":"string","minLength":1,"maxLength":256},"revision_id":{"type":"string","minLength":1,"maxLength":256}}},
                "snapshot_sha256":{"type":"string","pattern":"^[0-9a-f]{64}$"},
                "key":{"type":"string","minLength":1,"maxLength":256}}},
    },
    "recall": {
        "description": "Native Context Weaver Recall with explicit lanes. First Breath uses the exact host-admitted generation per domain and returns that generation binding; it never falls back to the legacy Plug.",
        "schema": {"type":"object","required":["domains","query","lanes"],"additionalProperties":False,
            "properties":{"domains":{"type":"array","items":{"type":"string","minLength":1},"minItems":1,"maxItems":4},
                "query":{"type":"string","minLength":1,"maxLength":4096},
                "lanes":{"type":"array","items":{"type":"string","enum":["lexical","temporal","graph","first_breath"]},"minItems":1,"maxItems":4},
                "limit":{"type":"integer","minimum":1,"maximum":32},"max_bytes":{"type":"integer","minimum":1,"maximum":16384},
                "max_graph_hops":{"type":"integer","minimum":0,"maximum":3},"include_context":{"type":"boolean"},
                "include_trace":{"type":"boolean"},"families":{"type":"array","maxItems":32,"items":{"type":"string"}},
                "identities":{"type":"array","maxItems":32,"items":{"type":"string"}},"branch":{"type":"string"},
                "temporal":{"type":"object"},"continuation":{"type":["object","null"]}}},
    },
    "graph_explore": {
        "description": "Bounded traversal of recorded typed relations. Connectivity is not entailment.",
        "schema": {"type":"object","required":["domain","roots","direction","hops","max_nodes","max_edges"],"additionalProperties":False,
            "properties":{"domain":{"type":"string","minLength":1},"roots":{"type":"array","minItems":1,"maxItems":32,"items":{"$ref":"#/$defs/record_ref"}},
                "direction":{"type":"string","enum":["both","outgoing","incoming"]},"hops":{"type":"integer","minimum":0,"maximum":3},
                "max_nodes":{"type":"integer","minimum":1,"maximum":96},"max_edges":{"type":"integer","minimum":1,"maximum":384},
                "kinds":{"type":"array","maxItems":32,"items":{"type":"string","maxLength":128}}},
            "$defs":{"record_ref":{"type":"object","required":["key","revision_id"],"additionalProperties":False,
                "properties":{"key":{"type":"object","required":["domain_id","local_id"],"additionalProperties":False,
                    "properties":{"domain_id":{"type":"string","minLength":1},"local_id":{"type":"string","minLength":1,"maxLength":256}}},
                    "revision_id":{"type":"string","minLength":1,"maxLength":256}}}}},
    },
    "evidence_collect": {
        "description": "Read up to 16 exact source bindings, under a 16 KiB aggregate byte cap.",
        "schema": {"type":"object","required":["domain","items","max_bytes"],"additionalProperties":False,
            "properties":{"domain":{"type":"string","minLength":1},"max_bytes":{"type":"integer","minimum":1,"maximum":16384},
                "items":{"type":"array","minItems":1,"maxItems":16,"items":{"type":"object","required":["reference","binding_id"],
                    "additionalProperties":False,"properties":{"reference":{"$ref":"#/$defs/record_ref"},"binding_id":{"type":"string","minLength":1,"maxLength":256}}}}},
            "$defs":{"record_ref":{"type":"object","required":["key","revision_id"],"additionalProperties":False,
                "properties":{"key":{"type":"object","required":["domain_id","local_id"],"additionalProperties":False,
                    "properties":{"domain_id":{"type":"string","minLength":1},"local_id":{"type":"string","minLength":1,"maxLength":256}}},
                    "revision_id":{"type":"string","minLength":1,"maxLength":256}}}}},
    },
    "connection_propose": {
        "description": "Create a scientist-authored, evidence-bound Notebook proposal. It remains working/proposed and does not alter canonical graph knowledge.",
        "schema": {"type":"object","required":["domain","request"],"additionalProperties":False,
            "properties":{"domain":{"const":"notebook"},"request":{"type":"object","required":["local_id","title","operation_id","relation_kind","rationale","from","to","evidence","shared"],
                "additionalProperties":False,"properties":{"local_id":{"type":"string","minLength":1,"maxLength":128},"title":{"type":"string","minLength":1,"maxLength":256},
                    "operation_id":{"type":"string","minLength":1,"maxLength":128},"relation_kind":{"type":"string","minLength":1,"maxLength":64},
                    "rationale":{"type":"string","maxLength":4096},"from":{"$ref":"#/$defs/record_ref"},"to":{"$ref":"#/$defs/record_ref"},
                    "evidence":{"type":"array","minItems":1,"maxItems":16,"items":{"type":"object","required":["reference","binding_id"],"additionalProperties":False,
                        "properties":{"reference":{"$ref":"#/$defs/record_ref"},"binding_id":{"type":"string","minLength":1,"maxLength":256}}}},"shared":{"type":"boolean"}}}},
            "$defs":{"record_ref":{"type":"object","required":["key","revision_id"],"additionalProperties":False,
                "properties":{"key":{"type":"object","required":["domain_id","local_id"],"additionalProperties":False,
                    "properties":{"domain_id":{"type":"string","minLength":1},"local_id":{"type":"string","minLength":1,"maxLength":256}}},
                    "revision_id":{"type":"string","minLength":1,"maxLength":256}}}}},
    },
    "numerical_search": {
        "description": "One bounded First Breath operation: verify the pinned generation, embed the query in its declared numerical space, derive source permissions from the authenticated actor, search, resolve exact source intervals and release. It never falls back to the legacy Plug.",
        "schema": {"type":"object","required":["domain","generation","query","top_k","mode"],"additionalProperties":False,
            "properties":{"domain":{"type":"string","minLength":1,"maxLength":128},"generation":{"type":"object","required":["resource_id","revision_id","generation_id"],"additionalProperties":False,
                    "properties":{"resource_id":{"type":"string","minLength":1,"maxLength":512},"revision_id":{"type":"string","minLength":1,"maxLength":512},"generation_id":{"type":"string","minLength":1,"maxLength":256}}},
                "query":{"type":"string","minLength":1,"maxLength":4096},
                "top_k":{"type":"integer","minimum":1,"maximum":128},"mode":{"type":"string","enum":["approximate","shortlist_exact_refined"]},
                "depth":{"type":"integer","minimum":1,"maximum":512},"include_source":{"type":"boolean"},
                "max_source_bytes":{"type":"integer","minimum":1,"maximum":16384,"default":4096}}},
    },
    "ner_extract": {
        "description": "Source-bound extraction request for the fixed Phoenix story-boundary 11-label schema. Currently unavailable: R06 exposes a full analysis producer, not a safe extraction-only remote operation.",
        "schema": {"type":"object","required":["domain","reference","start_byte","end_byte","content_digest","schema_id"],"additionalProperties":False,
            "properties":{"domain":{"type":"string","minLength":1},"reference":{"$ref":"#/$defs/record_ref"},
                "start_byte":{"type":"integer","minimum":0,"maximum":4294967295},"end_byte":{"type":"integer","minimum":1,"maximum":4294967295},
                "content_digest":{"type":"string","pattern":"^[0-9a-f]{64}$"},"schema_id":{"const":"phoenix-story-boundary-shadow-v1"}},
            "$defs":{"record_ref":{"type":"object","required":["key","revision_id"],"additionalProperties":False,
                "properties":{"key":{"type":"object","required":["domain_id","local_id"],"additionalProperties":False,
                    "properties":{"domain_id":{"type":"string","minLength":1},"local_id":{"type":"string","minLength":1,"maxLength":256}}},
                    "revision_id":{"type":"string","minLength":1,"maxLength":256}}}}},
    },
}
R03_NATIVE_TOOLS = {"recall", "graph_explore", "evidence_collect", "connection_propose", "numerical_search"}


def request(method, request_id, params):
    return dict(jsonrpc="2.0", id=request_id, method=method, params=params)


def parse_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate field")
        result[key] = value
    return result


class NativeClient:
    """Keep one native workspace alive so activation and snapshot loading are reused."""

    def __init__(self, worker, config):
        self.process = subprocess.Popen(
            [str(worker), "serve", str(config)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        self.replies = queue.Queue(maxsize=1)
        self.next_id = 1

        def read_replies():
            try:
                while line := self.process.stdout.readline(MAX_FRAME + 1):
                    if len(line) > MAX_FRAME:
                        self.replies.put_nowait(ValueError("Native response exceeds frame budget"))
                        break
                    self.replies.put_nowait(json.loads(line, object_pairs_hook=parse_object))
            except (OSError, ValueError, queue.Full):
                pass

        self.reader = threading.Thread(target=read_replies, daemon=True)
        self.reader.start()
        initialized = self.call("initialize", {"protocolVersion": "2024-11-05"})
        if "error" in initialized:
            self.close()
            raise ValueError("Native workspace initialization failed")

    def call(self, method, params):
        request_id = self.next_id
        self.next_id += 1
        frame = (json.dumps(request(method, request_id, params), ensure_ascii=False) + "\n").encode("utf-8")
        if len(frame) > MAX_FRAME:
            raise ValueError("Native request exceeds frame budget")
        if self.process.poll() is not None:
            raise ValueError("Native workspace exited")
        self.process.stdin.write(frame)
        self.process.stdin.flush()
        # Live Context Weaver recall may exceed the ordinary worker deadline.
        is_recall = method == "tools/call" and params.get("name") == "recall"
        reply = self.replies.get(timeout=35 if is_recall else 15)
        if isinstance(reply, Exception):
            raise reply
        if not isinstance(reply, dict) or reply.get("id") != request_id:
            raise ValueError("Native workspace response does not match request")
        return reply

    def close(self):
        child, self.process = self.process, None
        if child is not None and child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=2)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
        if child is not None:
            for stream in (child.stdin, child.stdout):
                if stream is not None:
                    stream.close()


class Workbench:
    def __init__(self, worker, config, *, legacy_worker=None, legacy_config=None):
        self.worker = worker.resolve(strict=True)
        self.config = config.resolve(strict=True)
        self.legacy_worker = (legacy_worker or worker).resolve(strict=True)
        self.legacy_config = (legacy_config or config).resolve(strict=True)
        host = json.loads(self.config.read_bytes(), object_pairs_hook=parse_object)
        self.domains = set(host.get("domains", []))
        self.writable = set(host.get("writable", [])) & {"notebook"}
        self.r03_enabled = host.get("r03_enabled") is True
        self._r03_client = None
        self._legacy_client = None
        chrysalis = host.get("chrysalis")
        self.chrysalis = chrysalis if isinstance(chrysalis, dict) else None
        self.chrysalis_enabled = bool(self.chrysalis) and all(
            isinstance(self.chrysalis.get(field), str) and self.chrysalis[field]
            for field in ("path", "sha256", "generation_id", "revision_id", "source_manifest_sha256")
        )
        first_breath = host.get("first_breath")
        self.first_breath_enabled = (
            isinstance(first_breath, dict)
            and isinstance(first_breath.get("store_path"), str)
            and isinstance(first_breath.get("generations"), dict)
            and isinstance(host.get("numerical_pipe"), str)
            and bool(host["numerical_pipe"])
        )
        if host.get("allow_functional_execution", False):
            raise ValueError("This adapter requires a host without capability execution")
        listed = self.native("tools/list", {}, r03=False)["result"]["tools"]
        self.tools = {
            PREFIX + item["name"]: self.describe(item)
            for item in listed
            if item["name"] not in EXCLUDED and (item["name"] not in WRITES or self.writable)
        }
        if self.r03_enabled:
            r03_listed = self.native("tools/list", {}, r03=True)["result"]["tools"]
            for item in r03_listed:
                if item["name"] in R03_NATIVE_TOOLS:
                    native_name = item["name"]
                    self.tools[PREFIX + native_name] = self.describe(item)
            for name in ("lexical_lookup", "numerical_search", "ner_extract"):
                public = PREFIX + name
                if public not in self.tools:
                    self.tools[public] = self.describe_r03(name)

    def native(self, method, args, *, r03=False):
        attr = "_r03_client" if r03 else "_legacy_client"
        client = getattr(self, attr)
        if client is None:
            worker = self.worker if r03 else self.legacy_worker
            config = self.config if r03 else self.legacy_config
            client = NativeClient(worker, config)
            setattr(self, attr, client)
        return client.call(method, args)

    def close_r03_worker(self):
        if self._r03_client is not None:
            self._r03_client.close()
            self._r03_client = None

    def native_lexical(self, args):
        return self.native("tools/call", {"name": "lexical_lookup", "arguments": args}, r03=True)

    def close(self):
        for name in ("_r03_client", "_legacy_client"):
            client = getattr(self, name)
            if client is not None:
                client.close()
                setattr(self, name, None)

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
        if native_name == "lifeboat_resume":
            item["inputSchema"]["properties"]["request"] = {
                "type":"object","additionalProperties":False,
                "required":["capsule","expand_item_ids","expand_references","reference_excerpt_bytes"],
                "description":"Resume one exact capsule revision. Referenced sources are acquired separately with evidence/source tools.",
                "properties":{"capsule":CAPSULE_REF,
                    "max_bytes":{"type":"integer","minimum":1,"maximum":MAX_RESUME,"default":MAX_RESUME},
                    "expand_item_ids":{"type":"array","maxItems":64,"items":{"type":"string","minLength":1,"maxLength":256}},
                    "expand_references":{"const":False,"description":"Reference expansion is unavailable in resume; use explicit source tools."},
                    "reference_excerpt_bytes":{"type":"integer","minimum":0,"maximum":2048}},
            }
        if native_name in R03_TOOL_SCHEMAS:
            item["description"] = R03_TOOL_SCHEMAS[native_name]["description"]
            item["inputSchema"] = R03_TOOL_SCHEMAS[native_name]["schema"]
        else:
            item["inputSchema"] = schema_for_legacy(native_name, item["inputSchema"])
        return item

    @staticmethod
    def describe_r03(name):
        definition = R03_TOOL_SCHEMAS[name]
        return {"name":PREFIX + name,"description":definition["description"],
                "inputSchema":definition["schema"],
                "annotations":{"readOnlyHint":True,"openWorldHint":False}}

    def dispatch(self, method, params):
        if method == "initialize":
            version = params.get("protocolVersion")
            version = version if isinstance(version, str) and version in VERSIONS else "2025-11-25"
            return {"result": {"protocolVersion": version,
                               "serverInfo": {"name": NAME, "version": "0.3.0" if self.r03_enabled else "0.2.0"}, "capabilities": {"tools": {}}}}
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
            if args["request"].get("expand_references", False) is not False:
                return problem(-32602, "Reference expansion is unavailable during resume; use explicit source tools")
            excerpt = args["request"].get("reference_excerpt_bytes", 0)
            if type(excerpt) is not int or not 0 <= excerpt <= 2048:
                return problem(-32602, "Reference excerpt budget must be between 0 and 2048 bytes")
            args["request"]["max_bytes"] = MAX_RESUME if limit is None else limit
        if name == "lexical_lookup" and not self.chrysalis_enabled:
            invalid = validate_deferred_request(name, args, self.domains)
            if invalid:
                return problem(-32602, invalid)
            return instrument_unavailable(name, "No admitted Chrysalis snapshot is configured for this host.")
        if name == "numerical_search":
            invalid = validate_deferred_request(name, args, self.domains)
            if invalid:
                return problem(-32602, invalid)
            if not self.first_breath_enabled:
                return instrument_unavailable(name, "No approved First Breath generation or matching query encoder is configured.")
        if name == "ner_extract":
            invalid = validate_deferred_request(name, args, self.domains)
            if invalid:
                return problem(-32602, invalid)
            return instrument_unavailable(name, "Phoenix R06 does not expose the frozen producer through a source-bound extraction-only remote request contract.")
        try:
            if name == "lexical_lookup":
                reply = self.native_lexical(args)
            else:
                reply = self.native(
                    "tools/call", {"name": name, "arguments": args},
                    r03=name in R03_NATIVE_TOOLS,
                )
        except (OSError, ValueError, subprocess.SubprocessError, queue.Empty):
            client_name = "_r03_client" if name == "lexical_lookup" or name in R03_NATIVE_TOOLS else "_legacy_client"
            client = getattr(self, client_name)
            if client is not None:
                client.close()
                setattr(self, client_name, None)
            return problem(-32000, "Native workspace unavailable. Reuse the same operation ID on retry.")
        return {k: reply[k] for k in ("result", "error") if k in reply}


def problem(code, message):
    return {"error": {"code": code, "message": message}}


def instrument_unavailable(name, reason):
    result = {"schema":"orraenix.instrument-status/v1","instrument":name,
              "status":"unavailable","complete":False,"reason":reason}
    return {"result":{"content":[{"type":"text","text":json.dumps(result,separators=(",",":"))}],
            "isError":False}}


def validate_deferred_request(name, args, domains):
    domain = args.get("domain")
    if not isinstance(domain, str) or domain not in domains:
        return "Domain is not available to this host."
    if name == "lexical_lookup":
        key, digest = args.get("key"), args.get("snapshot_sha256")
        generation = args.get("generation")
        if not isinstance(key, str) or not 1 <= len(key.encode("utf-8")) <= 256:
            return "key must contain 1 to 256 UTF-8 bytes."
        if not isinstance(digest, str) or len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
            return "snapshot_sha256 must be a lowercase SHA-256 digest."
        if not isinstance(generation, dict) or any(
            not isinstance(generation.get(field), str) or not 1 <= len(generation[field]) <= 256
            for field in ("generation_id", "revision_id")
        ):
            return "generation must pin generation_id and revision_id."
    elif name == "numerical_search":
        generation, query = args.get("generation"), args.get("query")
        top_k, mode, depth = args.get("top_k"), args.get("mode"), args.get("depth")
        if not isinstance(query, str) or not 1 <= len(query.encode("utf-8")) <= 4096:
            return "query must contain 1 to 4096 UTF-8 bytes."
        if not isinstance(generation, dict) or any(not isinstance(generation.get(k), str) or not 1 <= len(generation[k]) <= limit
                                                   for k, limit in (("resource_id",512),("revision_id",512),("generation_id",256))):
            return "generation must pin resource_id, revision_id and generation_id."
        if type(top_k) is not int or not 1 <= top_k <= 128:
            return "top_k must be between 1 and 128."
        if mode not in ("approximate", "shortlist_exact_refined"):
            return "mode is unsupported."
        if mode == "shortlist_exact_refined" and (type(depth) is not int or not top_k <= depth <= 512):
            return "depth must be between 1 and 512."
        if mode == "approximate" and depth is not None:
            return "depth is supported only for shortlist_exact_refined."
        if "include_source" in args and type(args["include_source"]) is not bool:
            return "include_source must be a boolean."
        cap = args.get("max_source_bytes", 4096)
        if type(cap) is not int or not 1 <= cap <= 16384:
            return "max_source_bytes must be between 1 and 16384."
    elif name == "ner_extract":
        reference, start, end = args.get("reference"), args.get("start_byte"), args.get("end_byte")
        digest, schema_id = args.get("content_digest"), args.get("schema_id")
        if (not isinstance(reference, dict) or not isinstance(reference.get("key"), dict)
                or not isinstance(reference.get("revision_id"), str)
                or not isinstance(reference["key"].get("domain_id"), str)
                or not isinstance(reference["key"].get("local_id"), str)):
            return "reference must identify an exact record revision."
        if type(start) is not int or type(end) is not int or not 0 <= start < end or end - start > 16_384:
            return "source byte range must be nonempty and at most 16384 bytes."
        if not isinstance(digest, str) or len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
            return "content_digest must be a lowercase SHA-256 digest."
        if schema_id != "phoenix-story-boundary-shadow-v1":
            return "schema_id is not currently supported."
    return None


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
    parser.add_argument("--legacy-worker", type=Path)
    parser.add_argument("--legacy-config", type=Path)
    parsed = parser.parse_args()
    if bool(parsed.legacy_worker) != bool(parsed.legacy_config):
        parser.error("--legacy-worker and --legacy-config must be supplied together")
    workbench = Workbench(parsed.worker, parsed.config, legacy_worker=parsed.legacy_worker,
                          legacy_config=parsed.legacy_config)
    try:
        serve(workbench)
    finally:
        workbench.close()
