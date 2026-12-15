"""Scoped stdio adapter for the ORRÃ†NIX Workbench R02 native worker."""

import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

try:
    if r"D:\orraenix-hall-v01" not in sys.path:
        sys.path.insert(0, r"D:\orraenix-hall-v01")
    from w0_telemetry import record_read_trace as _record_read_trace
except Exception:
    def _record_read_trace(*_args, **_kwargs):
        return None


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
        raw_db = host.get("database")
        self.database_path = raw_db.removeprefix("\\\\?\\") if isinstance(raw_db, str) else None
        self.writable = set(host.get("writable", [])) & {"notebook"}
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
        t0 = time.perf_counter()
        try:
            reply = self.native("tools/call", {"name": name, "arguments": args})
        except (OSError, ValueError, subprocess.SubprocessError):
            msg = (
                "Native workspace unavailable. Reuse the same operation ID on retry."
                if name in WRITES
                else "Native workspace unavailable. Retry the request."
            )
            out_err = problem(-32000, msg)
            _record_read_trace("r02-local", self.database_path, name, args, out_err, (time.perf_counter() - t0) * 1000.0)
            return out_err
        result = {k: reply[k] for k in ("result", "error") if k in reply}
        _record_read_trace("r02-local", self.database_path, name, args, result, (time.perf_counter() - t0) * 1000.0)
        return result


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


"""Workbench adapter for the native Library submission contract."""
import json
import subprocess
import queue

REGISTRATION_NAME='orraenix_library_register'
SLUG={'type':'string','pattern':'^[a-zA-Z0-9_.-]{1,64}$','maxLength':64,'minLength':1}
ID={'type':'string','minLength':1,'maxLength':256}
def obj(properties):
    return dict(type='object',required=list(properties),properties=properties,additionalProperties=False)
SCHEMA=obj(dict(operation_id=SLUG,campaign=SLUG,attempt=SLUG,
    status=dict(type='string',enum=['completed','failed','partial','null','aborted','superseded']),
    sources=dict(type='array',minItems=1,maxItems=15,items=obj(dict(local_id=ID,revision_id=ID)))))
TOOL=dict(name=REGISTRATION_NAME,description=(
    'Register proposed scientific run metadata from 1–15 current shared Notebook revisions. '
    'Creates a shared Notebook request and a Library run with linked metadata only. '
    'No promotion or file upload. Keep request JSON within 4096 UTF-8 bytes. '
    'Use a unique operation_id for each batch. Retry identical inputs after uncertain delivery. '
    'Queued means pending automatic retry, never successful registration. Replay identical inputs for status. '
    'Check verified, commit_id, records and sha256. Private or stale inputs are rejected.'),
    inputSchema=SCHEMA,annotations=dict(readOnlyHint=False,destructiveHint=False,openWorldHint=False))
def submit(a):
    if not isinstance(a,dict) or set(a)!=set(SCHEMA['required']) or not isinstance(a.get('operation_id'),str):
        raise ValueError()
    op=a['operation_id']
    text=json.dumps({k:v for k,v in a.items() if k!='operation_id'},ensure_ascii=False,sort_keys=True,separators=(',',':'))
    return dict(name='orraenix_document_publish',arguments=dict(domain='notebook',
        title='Library registration',local_id='library-request-'+op,text=text,
        operation_id=op,shared=True,library_registration=True))

class Governed:
    def __init__(self,base):
        self.base=base
    @property
    def tools(self):
        return {**self.base.tools,REGISTRATION_NAME:TOOL} if 'orraenix_document_publish' in self.base.tools else self.base.tools
    def dispatch(self,method,params):
        if method=='tools/list':
            return {'result':{'tools':list(self.tools.values())}}
        if method!='tools/call':
            return self.base.dispatch(method,params)
        name=params.get('name')
        if name==REGISTRATION_NAME:
            try:
                params=submit(params.get('arguments'))
            except (ValueError,TypeError,RecursionError):
                return {'error':{'code':-32602,'message':'Invalid Library submission'}}
            name=params['name']
        a=params.get('arguments')
        if name not in ('orraenix_document_publish','orraenix_document_patch','orraenix_working_observation','orraenix_annotation_publish') or not isinstance(a,dict) or not a.get('operation_id'):
            return self.base.dispatch(method,params)
        # Only replay the identical native operation. Never infer success from the current head.
        for attempt in range(2):
            try:
                reply=self.base.dispatch(method,params)
            except (OSError,subprocess.SubprocessError,queue.Empty):
                continue
            if reply.get('error',{}).get('code')!=-32000:
                if a.get('library_registration') and not reply.get('error') and not reply.get('result',{}).get('isError'):
                    try:
                        receipt=json.loads(reply['result']['content'][0]['text'])
                        if (receipt.get('state')=='queued' and receipt.get('operation_id')==a['operation_id']
                            and receipt.get('automatic_retry') is True and receipt.get('verified') is False):
                            return reply
                        if receipt['verified'] is not True:
                            raise ValueError()
                    except (ValueError,TypeError,KeyError,IndexError,AttributeError):
                        return {'error':{'code':-32000,'message':'Library commit unconfirmed. Retry the same operation_id.'}}
                return reply
        return {'error':{'code':-32000,'message':'Commit outcome unknown. Retry identical arguments with the same operation_id.'}}


def r08(base,channel):
    import hashlib,importlib.util
    root=Path('C:/phoenix-bin/orraenix-r08-live')
    for file,pin in {'instruments.py': '0a0fb7fb1a1bd1d8fce94a741bab2495d9527fb69a4cea4791807530abd5a22e', 'composed_workbench_loom.py': 'b785b1383beec72f9fc97d768d01534d57409b3a5b607d267246fe8cfb480412', 'workbench_fdr11_rc.py': '18a0e2f3f0c45c1d47028a955a0f1944ae1989b6898ac93ca52c1fc669e067c4', 'raw-tool-descriptors.json': 'd710cccf189f64c6da9eb45f7a2958bac2eaabe6132dbd572df111f9cb4053b1', 'loom_mcp_server.exe': '89c6a4434f62b233a7855bbefa7cf154469dd476acd35496d936ad67d7b153c3'}.items():
        if hashlib.sha256((root/file).read_bytes()).hexdigest()!=pin:raise RuntimeError('Instrument pin changed')
    spec=importlib.util.spec_from_file_location("r08_instruments",root/'instruments.py')
    mod=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.Instruments(base,channel)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worker", type=Path)
    parser.add_argument("config", type=Path)
    parsed = parser.parse_args()
    base=Governed(Workbench(parsed.worker,parsed.config))
    if parsed.config.resolve()==Path('D:/orraenix-workbench-r02/website-agent.json').resolve() and parsed.worker.resolve()==Path('D:/orraenix-workbench-r02/orraenix-workspace.exe').resolve():
        base=r08(base,'stdio')
    serve(base)
