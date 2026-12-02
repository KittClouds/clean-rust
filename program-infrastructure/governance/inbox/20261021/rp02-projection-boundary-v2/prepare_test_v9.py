"""Create the test/replay operation bound to the completed synthetic build; no execution."""
from __future__ import annotations
import hashlib,importlib.util,json,os
from pathlib import Path
REPO=Path(r"C:\code land\clean-rust")
GOV=REPO/"program-infrastructure/governance"
INBOX=GOV/"inbox/20261021/rp02-projection-boundary-v2"
HERE=GOV/"rp02_projection_test_stage_v1"
ALIAS_ADAPTER=HERE/"manifest_alias_compat_v1.py"
BUILD_OP=INBOX/"RUST-V3-BUILD-OPERATION-v3.json"
BUILD_REG=INBOX/"rust-v3-build-v4"
BUILD_OUT=Path(r"C:\rp02-v3-build-evidence-20261021-v4")
RESOLVE=Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
ROOT_CLOSURE=INBOX/"RUST-V3-SOURCE-CLOSURE-v6.json"
ROOT_SNAPSHOT=INBOX/"RUST-V3-SOURCE-SNAPSHOT-v6.zip"
OPERATION=INBOX/"RUST-V3-TEST-OPERATION-v9.json"
REGISTRATION=INBOX/"rust-v3-test-v9"
OUTPUT=Path(r"C:\rp02-v3-test-evidence-20261021-v9")
PREPARE_FAILURE=INBOX/"TEST-PREPARE-FAILURE-v1.json"
TEST_V7_OPERATION=INBOX/"RUST-V3-TEST-OPERATION-v7.json"
TEST_V7_REGISTRATION=INBOX/"rust-v3-test-v7"
TEST_V7_FAILURE=INBOX/"TEST-EXECUTION-FAILURE-v7.json"
TEST_V8_OPERATION=INBOX/"RUST-V3-TEST-OPERATION-v8.json"
TEST_V8_REGISTRATION=INBOX/"rust-v3-test-v8"
TEST_V8_FAILURE=INBOX/"TEST-EXECUTION-FAILURE-v8.json"
EXPECTED_BUILD_OP="sha256:54da04f3e98c0f7791f2ba9bfd9c50663b15f044def3fcdeb930ec085b6d3d88"

def require(ok,code):
 if not ok: raise RuntimeError(code)
def no_reparse(path):
 info=path.lstat()
 if path.is_symlink() or getattr(info,"st_file_attributes",0)&0x400: raise RuntimeError("REPARSE_SOURCE")
def file_id(path):
 original=path.absolute(); no_reparse(original); resolved=original.resolve(strict=True)
 require(resolved==original,"SOURCE_PATH_ALIAS")
 with resolved.open("rb") as f:digest=hashlib.file_digest(f,"sha256").hexdigest()
 return {"path":str(resolved),"bytes":resolved.stat().st_size,"sha256":"sha256:"+digest}
def strict(path):
 def pairs(items):
  d={}
  for k,v in items:
   if k in d: raise RuntimeError("DUPLICATE_KEY")
   d[k]=v
  return d
 return json.loads(path.read_bytes(),object_pairs_hook=pairs,parse_constant=lambda _: (_ for _ in ()).throw(RuntimeError("NONFINITE")))
def canonical(value):return json.dumps(value,sort_keys=True,separators=(",",":"),ensure_ascii=False,allow_nan=False).encode("utf-8")
def tree(root):
 no_reparse(root); found=[]
 for current,dirs,names in os.walk(root,followlinks=False):
  current=Path(current); kept=[]
  for name in sorted(dirs):
   p=current/name; no_reparse(p)
   if name not in {".git","target","__pycache__"}:kept.append(name)
  dirs[:]=kept
  for name in sorted(names):
   p=current/name; no_reparse(p)
   if not p.is_file():raise RuntimeError("NONFILE_SOURCE")
   found.append(p.resolve(strict=True))
 return found
def load_module(name,path):
 spec=importlib.util.spec_from_file_location(name,path.resolve(strict=True))
 if spec is None or spec.loader is None:raise RuntimeError("MODULE_LOAD")
 m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m

def main():
 for p in (OPERATION,REGISTRATION,OUTPUT):
  require(not p.exists() and not p.is_symlink(),"CREATE_ONLY_SLOT_EXISTS")
 build_raw=BUILD_OP.read_bytes()
 require("sha256:"+hashlib.sha256(build_raw).hexdigest()==EXPECTED_BUILD_OP,"BUILD_OPERATION_CHANGED")
 build=strict(BUILD_OP)
 runtime=build["python_runtime_binding"]
 runtime_manifest=strict(Path(runtime["path"]))
 interpreter=runtime_manifest["executable"]["path"]
 cache_prefix=runtime_manifest["pycache_prefix"]
 dispatch=load_module("rp02_test_dispatch_v9",HERE/"dispatch_guard_v9.py")
 contract=load_module("rp02_binary_contract_v1",GOV/"rp02_projection_boundary_v2"/"binary_manifest_contract_v1.py")
 alias=load_module("rp02_target_alias_compat_v1",ALIAS_ADAPTER)
 closure_id=file_id(ROOT_CLOSURE)
 dependency_path=RESOLVE/"DEPENDENCY-CLOSURE.json"
 dependency_id=file_id(dependency_path)
 manifest_path=BUILD_OUT/"BINARY-MANIFEST.json"
 manifest=strict(manifest_path)
 records,_alias_audit=alias.validate_manifest(contract,manifest,
  target_mapping=build["operation_limits"].get("target_drive_mapping"),
  bins_directory=BUILD_OUT/"bins",dependency_closure=dependency_id,
  root_source_closure=closure_id,digest_file=file_id)
 result_path=BUILD_REG/"worker-receipts/RESULT.json"
 finish_path=BUILD_REG/"worker-receipts/FINISH.json"
 release_path=BUILD_REG/"worker-receipts/RELEASE.json"
 custody_path=BUILD_REG/"CHIEF-CUSTODY-CHECK.json"
 result,finish,release,custody=map(strict,(result_path,finish_path,release_path,custody_path))
 receipt_artifact=contract.validate_registered_build_result(result,finish,
  registration_root=BUILD_REG,output_root=BUILD_OUT,
  expected_outputs=dispatch.expected_outputs("build"),manifest=manifest,digest_file=file_id,
  canonical_id=lambda value:"sha256:"+hashlib.sha256(canonical(value)).hexdigest())
 contract.validate_build_custody_receipt(custody,release,result,finish,
  expected_stage_id=dispatch.STAGES["build"]["stage_id"])
 binding={"attempt_id":result["attempt_id"],"stage_id":result["stage_id"],
  "receipt_artifact_id":receipt_artifact,"result_file":file_id(result_path),
  "finish_file":file_id(finish_path),"release_file":file_id(release_path),
  "custody_file":file_id(custody_path)}
 require(custody.get("original_outputs_verified") is True and custody.get("exact_inventory") is True
  and custody.get("released_fence_invalid") is True,"BUILD_CUSTODY_NOT_CLOSED")
 sources={}
 def add(path):
  row=file_id(path); key=row["path"].casefold()
  if key in sources:require(sources[key]==row,"DUPLICATE_SOURCE_IDENTITY")
  sources[key]=row
 for path_text in build["source_files"]:add(Path(path_text))
 for path in (BUILD_OP,INBOX/"BUILD-REGISTRAR-POSTCOMMIT-ERROR-v1.json",PREPARE_FAILURE,
              TEST_V7_OPERATION,TEST_V7_FAILURE,TEST_V8_OPERATION,TEST_V8_FAILURE):
  add(path)
 for root in (BUILD_OUT,BUILD_REG):
  for path in tree(root):add(path)
 for path in tree(TEST_V7_REGISTRATION):add(path)
 for path in tree(TEST_V8_REGISTRATION):add(path)
 for path in (HERE/"dispatch_guard_v7.py",HERE/"test_stage_v7.py",
              HERE/"dispatch_guard_v8.py",HERE/"test_stage_v8.py",
              HERE/"dispatch_guard_v9.py",HERE/"test_stage_v9.py",ALIAS_ADAPTER,
              OPERATION.parent/"prepare_test_v7.py",OPERATION.parent/"prepare_test_v8.py",
              OPERATION.parent/"prepare_test_v9.py"):
  add(path)
 source_files=[row["path"] for _,row in sorted(sources.items())]
 command=[interpreter,"-I","-S","-B","-X",f"pycache_prefix={cache_prefix}",
  str((HERE/"test_stage_v9.py").resolve(strict=True)),"test",str(REGISTRATION.resolve(strict=False))]
 operation={"schema":"RP02_CHIEF_EXACT_SYNTHETIC_OPERATION_V1",
  "stage_id":"RP02_SYNTHETIC_RUST_V3_TEST_V9",
  "attempt_id":"rp02.synthetic.rust-v3-test.v9",
  "request_prefix":"chief-rp02-rust-v3-test-20261021-v9",
  "registration_root":str(REGISTRATION),"output_root":str(OUTPUT),
  "command":command,"cwd":str(GOV.parent/"kammi-ledger"),
  "expected_outputs":dispatch.expected_outputs("test"),
  "max_output_bytes":134217728,"timeout_seconds":1800,
  "scope":"One offline, synthetic-only test execution. Before tests, a separately authored output-only verifier replays the completed build's source closure, snapshot, 19-file inventory, six staged binary identities, three Cargo receipts and Library custody chain. Then compile the two test executables on the bound G target and run only the C-staged copies. No model, network, historical or protected data.",
  "synthetic_only":True,"historical_access":False,"model_execution":False,
  "source_files":source_files,"python_runtime_binding":runtime,
  "python_application_import_roots":[str((GOV/name).resolve(strict=True)) for name in
    ("rp02_projection_audit_control_v1","rp02_projection_engineering_v1","rp02_projection_completion_v1")],
  "chief_scope":{"run_id":"chief.rp02.metadata-projection.synthetic.v1",
    "actor_id":"chief-rp02-engineering-v1","resource_id":"cpu.library.local.rp02-synthetic.v1",
    "required_actions":["bind_spec","authorize_stage","acquire_lease","execute_local"]},
  "operation_limits":dict(build["operation_limits"])}
 limits=operation["operation_limits"]
 limits.update({"synthetic_only":True,"historical_access":False,"model_execution":False,
  "network":False,"role_launches":False,"role_process_execution":False,"cargo_jobs":2,
  "outer_job_memory_bytes":8589934592,"source_closure":closure_id["sha256"],
  "dependency_closure":dependency_id["sha256"],"build_predecessor":binding,
  "target_alias_compatibility":"Exact G: logical to D: physical SUBST mapping; in-memory path normalization only for frozen validator, persisted build manifest untouched."})
 operation["operation_limits"]=limits
 # Required local executor grammar includes the frozen release runtime's argv layout.
 operation["command"]=[interpreter,"-I","-S","-B","-X",f"pycache_prefix={cache_prefix}",
  str((HERE/"test_stage_v9.py").resolve(strict=True)),"test",str(REGISTRATION.resolve(strict=False))]
 raw=canonical(operation)
 with OPERATION.open("xb") as f:f.write(raw)
 print(json.dumps({"status":"TEST_V9_PREPARED","operation":str(OPERATION),
  "operation_sha256":"sha256:"+hashlib.sha256(raw).hexdigest(),"source_count":len(source_files),
  "output_count":len(operation["expected_outputs"]),"build_predecessor":binding,
  "historical_access":False,"model_execution":False},sort_keys=True))
if __name__=="__main__":main()
