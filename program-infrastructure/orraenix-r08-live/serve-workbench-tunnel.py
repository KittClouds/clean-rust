import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(r"D:\orraenix-workbench-r02")
ROLLOUT = Path(r"D:\orraenix-hall-v01")
PHOENIX = Path(r"C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06\FREEZE-01-SMALL-HYBRID-ARMD")


def verify_pins():
    pins = {
        Path(r"D:\orraenix-hall-sync-v01\hall_source_r08.py"): "62b60a037a214ffa22247028257e1cb8c515a50f8125dfa81483e52548db7535",
        Path(r"D:\orraenix-hall-sync-v01\hall_build.py"): "b8f23108cd9612c2f37cb5921a52255b3c72c91a5ead6ff80236904f11093fb6",
        Path(r"D:\orraenix-hall-sync-v01\hall_runtime.py"): "f5ab4316920f5322cf99230e9dadb0200f0f4f12730ab3fdbac86298b7d77026",
        Path(r"D:\orraenix-hall-sync-v01\orraenix-workspace.exe"): "b70c8f9a70a99dd4bd063b1ae768ff889a69ae033cc4fc9623f2da5140492db0",
        Path(r"D:\orraenix-hall-sync-v01\import_hall.exe"): "65f31e5db21908ec97e38df9fcd915d9cedafafaa94cb732c61cea86e5e6e16e",
        Path(r"D:\orraenix-hall-sync-v01\index_hall.exe"): "562affe96d92f23166be4329b77d350a44370df6af645bd0443bcd3706fe5a72",
        Path(r"D:\orraenix-hall-sync-v01\prepare_r03_store.exe"): "a444ae3c38a47f1cefae536c10a1f6a8448db125c48bf20c927a7a3a1405bec9",
        Path(r"D:\orraenix-hall-v01\keys.json"): "3a7435427ea51aa3d76760eb5367592931fbf3406175187897e1787ebfe5cc7b",
        ROLLOUT / "workbench.py": "80d2e733ab580ffa5df75f54a212c81310ef78e8858c3d2d25ab5303395b0c33",
        ROLLOUT / "legacy_schemas.py": "6d4bf4eec8ddbf5af952e7833559571dcf09f4d06e88a0af9833fcea47f3f027",
        ROLLOUT / "w0_telemetry.py": "3d13a94106cd1f4b4b3bb0f8e9fc9cb439504e486cd446f6c53a3875ba0c08af",
        ROLLOUT / "live_instruments.py": "87c4aed77faf75f05a7b9dd9031c39a37eb2c26946c19138ff51bb28b2fdcf9b",
        ROLLOUT / "orraenix-workspace.exe": "279f61cfffe63bcdebf100a7094f0c5d005f42f1f0206ef36e1dba5b9e57022f",
        ROLLOUT / "serve-live.json": "4f4960ae0e6695ea0ac28d928b7f3fc426ec1467fad5888ab59bb0af43b8f338",
        ROLLOUT / "entity-registry-admission.json": "ef72056f9a11ab46f6a5bfb5000a1f93c58e4f1848153c1a33625f66365121e1",
        ROLLOUT / "instrument-admissions.json": "b7ee5bb99fee1773defd86f13508f324f74a7c163166c4cd5dc1479fe8aa8885",
        ROOT / "website-agent.json": "6fb3e771d0026365c86e2c7f477dc6bc3ceb75b42042a13cd8abe3f19aa654f5",
        ROOT / "orraenix-workspace.exe": "a0fc622beb791ff89922f7653d2c02db938413cbd16e6a5a9b916476738f43b9",
        PHOENIX / "armd.json": "3ac12e7e86f806ec3f0b82bc0a4d9bcb2526a575cf9feaa6af3b8ee098a28c7a",
        ROLLOUT / "Start-LiveEncoder.ps1": "ee7b3070771fe021a78c253bb3db25046c1f533b9d79d844b655e66d9dc2e147",
        Path(r"C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\entity-registry-v1.json"): "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7",
    }
    for path, expected in pins.items():
        with path.open("rb") as file:
            actual = hashlib.file_digest(file, "sha256").hexdigest()
        if actual != expected:
            raise SystemExit(f"Pinned Workbench artifact changed: {path.name}")


def main():
    for name in ("CONTROL_PLANE_API_KEY", "OPENAI_API_KEY", "OPENAI_ADMIN_KEY"):
        os.environ.pop(name, None)
    verify_pins()
    try:
        subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-File",
             str(ROLLOUT / "Start-LiveEncoder.ps1")],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=12, check=True, creationflags=subprocess.CREATE_NO_WINDOW,
        )
    except (OSError, subprocess.SubprocessError):
        print("First Breath encoder startup unavailable", file=sys.stderr)

    sys.path.insert(0, str(ROLLOUT))
    from live_instruments import FrozenNer, LiveWorkbench
    from workbench import serve

    admissions = json.loads((ROLLOUT / "instrument-admissions.json").read_bytes())
    live_config = json.loads((ROLLOUT / "serve-live.json").read_bytes())
    registry_config = json.loads((ROLLOUT / "entity-registry-admission.json").read_bytes())
    try:
        ner = FrozenNer(
            PHOENIX,
            "8a336417009d02f701e3e2ad7cbfc1b610b5366f3d5ea773a08c326f0f3c324b",
            registry_config,
        )
    except (OSError, ValueError, KeyError):
        ner = None
        admissions["ner_extract"] = {}

    sync=Path("D:/orraenix-hall-sync-v01")
    sys.path.insert(0,str(sync))
    import hall_source_r08
    sys.modules["hall_source"]=hall_source_r08
    from hall_runtime import Runtime,Builder
    adapter=Runtime(Builder(), ROOT/"website-agent.json", ner)
    if Path(__file__).resolve()==ROOT/"serve-workbench-tunnel.py":
        adapter.thread.start()
    try:
        if len(adapter.tools) != 44:
            raise SystemExit("Unexpected R03 tool catalog")
        code=(ROOT / "liber-e2fea3be4348f741e74c4451a1459c4cedbd0573c3a6c316d7b45994be8f8a3b.py").read_bytes()
        if hashlib.sha256(code).hexdigest() != "e2fea3be4348f741e74c4451a1459c4cedbd0573c3a6c316d7b45994be8f8a3b":
            raise SystemExit("Liber module changed")
        namespace={"__name__":"orraenix_liber"}
        exec(compile(code,"liber.py","exec"),namespace)
        desk=namespace["Liber"](adapter)
        desk=Governed(desk)
        if len(desk.tools)!=52:
            raise SystemExit("Unexpected Liber catalog")
        desk=r08(desk,"tunnel")
        if Path(__file__).resolve() == ROOT / "serve-workbench-tunnel.py":
            marker = sync / f"startup-{os.getpid()}.tmp"
            marker.write_text(json.dumps({
                "pid": os.getpid(),
                "tunnel_parent_pid": os.getppid(),
                "tool_count": len(desk.tools), "r08_owner_segments": True,
                "ner_assets_verified": ner is not None,
                "entity_registry": None if ner is None else {
                    "revision": ner.registry_revision,
                    "sha256": ner.registry_sha256,
                    "entities": ner.registry_entity_count,
                    "surfaces": ner.registry_surface_count,
                    "domains": sorted(ner.registry_domains),
                },
            }) + "\n")
            marker.replace(sync / "worker-startup.json")
        serve(desk)
    finally:
        adapter.close()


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
    main()
