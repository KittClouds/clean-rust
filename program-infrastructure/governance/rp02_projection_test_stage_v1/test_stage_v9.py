"""Exact-grant Rust tests with build replay and explicit SUBST identity handling."""
from __future__ import annotations
import hashlib, importlib.util, json, os, sys, zipfile
from pathlib import Path
REPO=Path(r"C:\code land\clean-rust")
GOV=REPO/"program-infrastructure/governance"
INBOX=GOV/"inbox/20261021/rp02-projection-boundary-v2"
HERE=GOV/"rp02_projection_test_stage_v1"
ALIAS_ADAPTER=HERE/"manifest_alias_compat_v1.py"
COMPLETION=GOV/"rp02_projection_completion_v1"
ENGINEERING_V1=GOV/"rp02_projection_engineering_v1"
RUNTIME_BINDING=GOV/"rp02_projection_boundary_v2/python_runtime_binding_v3.py"
BUILD_OP=INBOX/"RUST-V3-BUILD-OPERATION-v3.json"
BUILD_REG=INBOX/"rust-v3-build-v4"
BUILD_OUT=Path(r"C:\rp02-v3-build-evidence-20261021-v4")
RESOLVE=Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
TEST_V7_REG=INBOX/"rust-v3-test-v7"
TEST_V7_OPERATION=INBOX/"RUST-V3-TEST-OPERATION-v7.json"
TEST_V7_FAILURE=INBOX/"TEST-EXECUTION-FAILURE-v7.json"
TEST_V8_REG=INBOX/"rust-v3-test-v8"
TEST_V8_OPERATION=INBOX/"RUST-V3-TEST-OPERATION-v8.json"
TEST_V8_FAILURE=INBOX/"TEST-EXECUTION-FAILURE-v8.json"
ROOT_CLOSURE=INBOX/"RUST-V3-SOURCE-CLOSURE-v6.json"
ROOT_SNAPSHOT=INBOX/"RUST-V3-SOURCE-SNAPSHOT-v6.zip"
EXPECTED_BUILD_OP="sha256:54da04f3e98c0f7791f2ba9bfd9c50663b15f044def3fcdeb930ec085b6d3d88"
EXPECTED_RESOLVE_DEP="sha256:97b7b28f633f6f60b17095f903a499ae846713079df65de19d517a6c90e2284e"
TEST_OUT=Path(r"C:\rp02-v3-test-evidence-20261021-v9")
TEST_SCRATCH=Path(r"C:\rp02-v3-build-scratch-20261021-test-v9")
FIXTURE_ROOT=Path(r"C:\rp02-v3-fixtures-20261021-v9")
EXPECTED_ROOTS=(
 REPO/"program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
 GOV/"rp02_projection_engineering_v1", GOV/"rp02_projection_audit_control_v1",
 GOV/"rp02_projection_boundary_v2", GOV/"rp02_projection_completion_v1",
 GOV/"rp02_projection_engineering_v2", GOV/"rp02_projection_engineering_v3",
 GOV/"rp02_projection_engineering_v4")

def load_exact(name,path):
 spec=importlib.util.spec_from_file_location(name,path.resolve(strict=True))
 if spec is None or spec.loader is None: raise RuntimeError("EXACT_MODULE_LOAD")
 module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module); return module

def no_reparse(path):
 absolute=path.absolute(); current=Path(absolute.anchor)
 for part in absolute.parts[1:]:
  current=current/part
  try: info=current.lstat()
  except FileNotFoundError: break
  if current.is_symlink() or getattr(info,"st_file_attributes",0)&0x400: raise RuntimeError("REPARSE_PATH")

def ident(path):
 no_reparse(path); resolved=path.absolute().resolve(strict=True)
 if resolved!=path.absolute(): raise RuntimeError("PATH_ALIAS")
 with resolved.open("rb") as f: digest=hashlib.file_digest(f,"sha256").hexdigest()
 return {"path":str(resolved),"bytes":resolved.stat().st_size,"sha256":"sha256:"+digest}

def strict_bytes(raw):
 def pairs(items):
  out={}
  for k,v in items:
   if k in out: raise RuntimeError("DUPLICATE_JSON_KEY")
   out[k]=v
  return out
 return json.loads(raw,object_pairs_hook=pairs,parse_constant=lambda _: (_ for _ in ()).throw(RuntimeError("NONFINITE_JSON")))

def strict(path): return strict_bytes(path.read_bytes())
def canonical(value): return json.dumps(value,sort_keys=True,separators=(",",":"),ensure_ascii=False,allow_nan=False).encode("utf-8")

def files_under(root,excluded=()):
 no_reparse(root); found=[]; ignored=set(excluded)
 for current,dirs,names in os.walk(root,followlinks=False):
  current=Path(current); kept=[]
  for name in sorted(dirs):
   p=current/name; no_reparse(p)
   if name not in ignored: kept.append(name)
  dirs[:]=kept
  for name in sorted(names):
   p=current/name; no_reparse(p)
   if not p.is_file(): raise RuntimeError("NONFILE_TREE_MEMBER")
   found.append(p.resolve(strict=True))
 return found

def replay_prior_test_failure():
 failure_id=ident(TEST_V7_FAILURE)
 if failure_id["sha256"]!="sha256:3e212190c625431e4e5a1c8f0c49c89626650971b777c846dc8bd0f2e3d19a4e": raise RuntimeError("TEST_V7_FAILURE_IDENTITY")
 failure=strict(TEST_V7_FAILURE)
 operation_id=ident(TEST_V7_OPERATION)
 if (operation_id["sha256"]!="sha256:97c055e7d8a5bd83366cd5c6a5819e6dca4ad830a430764a8ace0bb99c0c9de6"
     or failure.get("schema")!="RP02_SYNTHETIC_TEST_EXECUTION_FAILURE_V1"
     or failure.get("status")!="STOPPED_BEFORE_TEST_OR_BUILD_REPLAY"
     or failure.get("operation_sha256")!=operation_id["sha256"]
     or failure.get("stage_id")!="RP02_SYNTHETIC_RUST_V3_TEST_V7"
     or failure.get("attempt_id")!="rp02.synthetic.rust-v3-test.v7"
     or failure.get("failure_code")!="TEST_STAGE_ENTRYPOINT_MISMATCH"
     or failure.get("rust_tests_started") is not False
     or failure.get("build_replay_started") is not False
     or failure.get("historical_access") is not False
     or failure.get("model_execution") is not False): raise RuntimeError("TEST_V7_FAILURE_SCOPE")
 result_path=TEST_V7_REG/"worker-receipts/RESULT.json"
 finish_path=TEST_V7_REG/"worker-receipts/FINISH.json"
 release_path=TEST_V7_REG/"worker-receipts/RELEASE.json"
 stderr_path=TEST_V7_REG/"worker-receipts/stderr.log"
 if (ident(result_path)!=failure.get("result") or ident(finish_path)!=failure.get("finish")
     or ident(release_path)!=failure.get("release") or ident(stderr_path)!=failure.get("stderr")):
  raise RuntimeError("TEST_V7_FAILURE_RECEIPT_BINDING")
 result=strict(result_path); finish=strict(finish_path)
 if (result.get("status")!="STOPPED" or result.get("exit_code")!=1
     or result.get("outputs")!={} or result.get("stage_id")!=failure["stage_id"]
     or result.get("attempt_id")!=failure["attempt_id"] or finish.get("outcome")!="STOPPED"
     or Path(result.get("output_root","")).exists() or failure.get("output_root_created") is not False):
  raise RuntimeError("TEST_V7_FAILURE_TERMINAL_STATE")
 error=stderr_path.read_text(encoding="utf-8",errors="strict")
 if "dispatch_guard_v6.py" not in error or "TEST_STAGE_ENTRYPOINT_MISMATCH" not in error:
  raise RuntimeError("TEST_V7_FAILURE_DIAGNOSTIC")
 return {"schema":"RP02_SYNTHETIC_TEST_FAILURE_REPLAY_V1","status":"PRESERVED",
  "failure_receipt":failure_id,"operation":operation_id,"result":ident(result_path),
  "finish":ident(finish_path),"release":ident(release_path),"tests_started":False,
  "historical_access":False,"model_execution":False}

def replay_v8_failure():
 failure_id=ident(TEST_V8_FAILURE)
 if failure_id["sha256"]!="sha256:4b76783d9635637b593c694fb7c83757f62c55e9e3a9a9ab8e083b2e0601e441": raise RuntimeError("TEST_V8_FAILURE_IDENTITY")
 failure=strict(TEST_V8_FAILURE); operation_id=ident(TEST_V8_OPERATION)
 if (operation_id["sha256"]!="sha256:a420e8bc34fcb52cef3e0d68cdf789912ccf79632b6583e2241340cc35dc38c5"
     or failure.get("schema")!="RP02_SYNTHETIC_TEST_EXECUTION_FAILURE_V1"
     or failure.get("status")!="STOPPED_AFTER_BUILD_REPLAY_BEFORE_RUST_TESTS"
     or failure.get("operation_sha256")!=operation_id["sha256"]
     or failure.get("stage_id")!="RP02_SYNTHETIC_RUST_V3_TEST_V8"
     or failure.get("attempt_id")!="rp02.synthetic.rust-v3-test.v8"
     or failure.get("failure_code")!="CHIEF_EXECUTOR_PASS_MISSING"
     or failure.get("rust_tests_started") is not False
     or failure.get("build_output_replay_artifact_written") is not False
     or failure.get("historical_access") is not False
     or failure.get("model_execution") is not False): raise RuntimeError("TEST_V8_FAILURE_SCOPE")
 result_path=TEST_V8_REG/"worker-receipts/RESULT.json"
 finish_path=TEST_V8_REG/"worker-receipts/FINISH.json"
 release_path=TEST_V8_REG/"worker-receipts/RELEASE.json"
 stderr_path=TEST_V8_REG/"worker-receipts/stderr.log"
 if (ident(result_path)!=failure.get("result") or ident(finish_path)!=failure.get("finish")
     or ident(release_path)!=failure.get("release") or ident(stderr_path)!=failure.get("stderr")):
  raise RuntimeError("TEST_V8_FAILURE_RECEIPT_BINDING")
 result=strict(result_path); finish=strict(finish_path)
 if (result.get("status")!="STOPPED" or result.get("exit_code")!=1
     or result.get("outputs")!={} or result.get("stage_id")!=failure["stage_id"]
     or result.get("attempt_id")!=failure["attempt_id"] or finish.get("outcome")!="STOPPED"
     or Path(result.get("output_root","")).exists() or failure.get("output_root_created") is not False):
  raise RuntimeError("TEST_V8_FAILURE_TERMINAL_STATE")
 error=stderr_path.read_text(encoding="utf-8",errors="strict")
 if "CHIEF_EXECUTOR_PASS_MISSING" not in error: raise RuntimeError("TEST_V8_FAILURE_DIAGNOSTIC")
 return {"schema":"RP02_SYNTHETIC_TEST_FAILURE_REPLAY_V1","status":"PRESERVED",
  "failure_receipt":failure_id,"operation":operation_id,"result":ident(result_path),
  "finish":ident(finish_path),"release":ident(release_path),"tests_started":False,
  "historical_access":False,"model_execution":False}

def replay_build_outputs():
 checks=[]
 op_raw=BUILD_OP.read_bytes()
 if "sha256:"+hashlib.sha256(op_raw).hexdigest()!=EXPECTED_BUILD_OP: raise RuntimeError("BUILD_OPERATION_HASH")
 op=strict_bytes(op_raw)
 if (op.get("stage_id")!="RP02_SYNTHETIC_RUST_V3_BUILD_V2" or op.get("attempt_id")!="rp02.synthetic.rust-v3-build.v4"
     or op.get("synthetic_only") is not True or op.get("historical_access") is not False
     or op.get("model_execution") is not False): raise RuntimeError("BUILD_SCOPE")
 checks.append("exact frozen build operation and synthetic-only scope")
 closure_id=ident(ROOT_CLOSURE); snapshot_id=ident(ROOT_SNAPSHOT)
 if op["operation_limits"].get("source_closure")!=closure_id["sha256"]: raise RuntimeError("BUILD_SOURCE_CLOSURE_BINDING")
 source_map={Path(p).resolve(strict=True).as_posix().casefold():ident(Path(p)) for p in op["source_files"]}
 if source_map.get(closure_id["path"].replace("\\","/").casefold())!=closure_id: raise RuntimeError("CLOSURE_NOT_IN_BUILD_SOURCES")
 if source_map.get(snapshot_id["path"].replace("\\","/").casefold())!=snapshot_id: raise RuntimeError("SNAPSHOT_NOT_IN_BUILD_SOURCES")
 closure=strict(ROOT_CLOSURE)
 if set(closure)!={"schema","roots"} or closure.get("schema")!="RP02_ROOT_SOURCE_CLOSURE_V2" or len(closure["roots"])!=len(EXPECTED_ROOTS): raise RuntimeError("SOURCE_CLOSURE_SCHEMA")
 all_archive={}
 for index,(record,expected) in enumerate(zip(closure["roots"],EXPECTED_ROOTS,strict=True)):
  root=expected.resolve(strict=True)
  if Path(record["path"]).resolve(strict=True)!=root or record["path"]!=str(root): raise RuntimeError("SOURCE_ROOT_BINDING")
  expected_files={}
  for row in record["files"]:
   if row["path"].casefold() in expected_files: raise RuntimeError("SOURCE_CLOSURE_DUPLICATE")
   actual=ident(Path(row["path"]))
   if actual!=row: raise RuntimeError("SOURCE_CLOSURE_MEMBER_HASH")
   expected_files[row["path"].casefold()]=row
  actual_paths={str(p.resolve(strict=True)).casefold() for p in files_under(root,(".git","target","__pycache__"))}
  if actual_paths!=set(expected_files): raise RuntimeError("SOURCE_CLOSURE_MEMBERSHIP")
  for row in record["files"]:
   name=f"root-{index}/"+Path(row["path"]).relative_to(root).as_posix()
   if name in all_archive: raise RuntimeError("SNAPSHOT_DUPLICATE_PATH")
   all_archive[name]=row
 for row in (r for root in closure["roots"] for r in root["files"]):
  key=Path(row["path"]).as_posix().casefold()
  if source_map.get(key)!=row: raise RuntimeError("SOURCE_MEMBER_UNBOUND")
 with zipfile.ZipFile(ROOT_SNAPSHOT,"r") as archive:
  names=archive.namelist()
  if len(names)!=len(set(names)) or set(names)!=set(all_archive): raise RuntimeError("SNAPSHOT_MEMBERSHIP")
  for name,row in all_archive.items():
   raw=archive.read(name)
   if len(raw)!=row["bytes"] or "sha256:"+hashlib.sha256(raw).hexdigest()!=row["sha256"]: raise RuntimeError("SNAPSHOT_CONTENT")
 checks.append("complete source closure, file membership, identities, and snapshot replay")
 dependency=RESOLVE/"DEPENDENCY-CLOSURE.json"; dependency_id=ident(dependency)
 if dependency_id["sha256"]!=EXPECTED_RESOLVE_DEP or op["operation_limits"].get("dependency_closure")!=dependency_id["sha256"]: raise RuntimeError("DEPENDENCY_CLOSURE_IDENTITY")
 checks.append("resolver dependency closure identity")
 expected=set(op["expected_outputs"])
 actual={p.relative_to(BUILD_OUT).as_posix() for p in files_under(BUILD_OUT)}
 if actual!=expected: raise RuntimeError("BUILD_OUTPUT_INVENTORY")
 inventory=strict(BUILD_OUT/"FILE-INVENTORY.json")
 if inventory.get("inventory_excludes_self") is not True: raise RuntimeError("BUILD_INVENTORY_SCHEMA")
 records=inventory.get("files")
 if not isinstance(records,list) or len({r["path"].casefold() for r in records})!=len(records): raise RuntimeError("BUILD_INVENTORY_DUPLICATE")
 expected_records={}
 for row in records:
  path=Path(row["path"])
  actual_id=ident(path)
  if actual_id!=row: raise RuntimeError("BUILD_INVENTORY_HASH")
  expected_records[path.relative_to(BUILD_OUT).as_posix()]=row
 if set(expected_records)!=expected-{"FILE-INVENTORY.json"}: raise RuntimeError("BUILD_INVENTORY_MEMBERSHIP")
 checks.append("exact 19-file output inventory and every byte hash")
 root_binding=strict(BUILD_OUT/"ROOT-SOURCE-BINDING.json")
 dep_binding=strict(BUILD_OUT/"DEPENDENCY-SOURCE-BINDING.json")
 if root_binding!=closure_id or dep_binding!=dependency_id: raise RuntimeError("BUILD_ROOT_OR_DEPENDENCY_BINDING")
 run=strict(BUILD_OUT/"RUN-RECEIPT.json"); steps=strict(BUILD_OUT/"STEP-RECEIPTS.json")
 if run.get("mode")!="build" or run.get("code")!="COMPLETE" or run.get("synthetic_only") is not True or run.get("historical_access") is not False: raise RuntimeError("BUILD_RUN_RECEIPT")
 expected_steps={"cargo-build-default-roles","cargo-build-signer-role","cargo-build-fixture-role"}
 step_rows=steps.get("steps")
 if not isinstance(step_rows,list) or {r.get("name") for r in step_rows}!=expected_steps or any(r.get("status")!="COMPLETE" or r.get("returncode")!=0 for r in step_rows): raise RuntimeError("BUILD_STEP_RECEIPTS")
 checks.append("three offline cargo build receipts completed with exit zero")
 manifest=strict(BUILD_OUT/"BINARY-MANIFEST.json")
 if (set(manifest)!={"schema","binaries","dependency_closure","root_source_closure","synthetic_only"}
     or manifest.get("schema")!="RP02_ROLE_SEPARATED_BINARIES_V1"
     or manifest.get("dependency_closure")!=dependency_id or manifest.get("root_source_closure")!=closure_id
     or manifest.get("synthetic_only") is not True): raise RuntimeError("BINARY_MANIFEST_BINDING")
 contract=load_exact("rp02_binary_contract_replay_v1",GOV/"rp02_projection_boundary_v2"/"binary_manifest_contract_v1.py")
 alias=load_exact("rp02_target_alias_replay_v1",ALIAS_ADAPTER)
 _,alias_audit=alias.validate_manifest(contract,manifest,
  target_mapping=op["operation_limits"].get("target_drive_mapping"),
  bins_directory=BUILD_OUT/"bins",dependency_closure=dependency_id,
  root_source_closure=closure_id,digest_file=ident)
 expected_features={"collector":[],"verifier":[],"boundary":[],"consumer-probe":[],"signer":["synthetic-signing"],"synthetic-fixtures":["synthetic-fixtures"]}
 binaries=manifest.get("binaries")
 if not isinstance(binaries,list) or {r.get("name") for r in binaries}!=set(expected_features) or len(binaries)!=6: raise RuntimeError("BINARY_MANIFEST_MEMBERSHIP")
 binary_ids=[]
 target=Path(r"D:\codex-runs\rp02-projection-20261021-v1-target\debug")
 if Path("G:"+chr(92)).resolve(strict=True)!=Path("D:"+chr(92)).resolve(strict=True): raise RuntimeError("TARGET_ALIAS")
 for row in binaries:
  name=row["name"]; path=Path(row["path"]); actual_id=ident(path)
  if (path!=BUILD_OUT/"bins"/(name+".exe") or {k:row[k] for k in ("path","bytes","sha256")}!=actual_id
      or row.get("features")!=expected_features[name] or row.get("default_features") is not False): raise RuntimeError("STAGED_BINARY_IDENTITY")
  source=row.get("source_target_identity")
  if type(source)is not dict or set(source)!={"path","bytes","sha256"} or Path(source["path"])!=target/(name+".exe"): raise RuntimeError("BINARY_SOURCE_TARGET_BINDING")
  if Path(source["path"]).resolve(strict=True)!=(Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")/"debug"/(name+".exe")).resolve(strict=True): raise RuntimeError("BINARY_SOURCE_ALIAS_BINDING")
  binary_ids.append(actual_id)
 checks.append("six C-staged binaries match manifest identities and role feature sets")
 for group in expected_steps:
  log=BUILD_OUT/(group+".stderr.txt")
  text=log.read_text(encoding="utf-8",errors="replace")
  if "Finished `dev` profile" not in text: raise RuntimeError("CARGO_FINISH_MISSING")
 checks.append("all cargo stderr logs contain successful finish markers; warnings retained")
 result=strict(BUILD_REG/"worker-receipts/RESULT.json")
 finish=strict(BUILD_REG/"worker-receipts/FINISH.json")
 release=strict(BUILD_REG/"worker-receipts/RELEASE.json")
 custody=strict(BUILD_REG/"CHIEF-CUSTODY-CHECK.json")
 if (result.get("status")!="OUTPUTS_REGISTERED" or result.get("exit_code")!=0
     or result.get("stage_id")!=op["stage_id"] or result.get("attempt_id")!=op["attempt_id"]
     or finish.get("outcome")!="COMPLETE" or custody.get("original_outputs_verified") is not True
     or custody.get("exact_inventory") is not True or custody.get("released_fence_invalid") is not True
     or custody.get("historical_access") is not False or custody.get("model_execution") is not False
     or custody.get("result")!=result or custody.get("finish")!=finish or custody.get("release")!=release): raise RuntimeError("LIBRARY_CUSTODY_RECEIPTS")
 output_receipts=result.get("outputs")
 if not isinstance(output_receipts,dict) or set(output_receipts)!=expected: raise RuntimeError("LIBRARY_OUTPUT_RECEIPTS")
 for name,record in output_receipts.items():
  local=ident(BUILD_OUT/name)
  if record.get("artifact_id")!=local["sha256"] or record.get("bytes")!=local["bytes"]: raise RuntimeError("REGISTERED_OUTPUT_HASH")
 bindings=strict(BUILD_REG/"GRANTS-AND-BINDINGS.json")
 if (set(bindings.get("grants",{}))!={"bind_spec","authorize_stage","acquire_lease","execute_local"}
     or bindings.get("authorization",{}).get("receipt",{}).get("decision")!="AUTHORIZED"
     or bindings.get("lease",{}).get("receipt",{}).get("decision")!="GRANTED"
     or bindings.get("library_acceptance")!=result.get("library_acceptance")): raise RuntimeError("BUILD_GRANT_BINDING")
 checks.append("Library result, finish, release, grants, and invalidated lease receipts agree")
 for name in ("stdout.log","stderr.log"):
  p=BUILD_REG/"worker-receipts"/name
  if not p.is_file(): raise RuntimeError("WORKER_LOG_MISSING")
 supervisor_result=strict(BUILD_REG/"supervisor.stdout.log")
 if supervisor_result!=result: raise RuntimeError("BUILD_SUPERVISOR_RESULT_MISMATCH")
 if "STAGE_COMPLETE" not in (BUILD_REG/"worker-receipts/stdout.log").read_text(encoding="utf-8",errors="strict"): raise RuntimeError("BUILD_WORKER_COMPLETION_MARKER")
 warnings={name:(BUILD_OUT/(name+".stderr.txt")).read_text(encoding="utf-8",errors="replace").count("warning:") for name in ("cargo-build-default-roles","cargo-build-signer-role","cargo-build-fixture-role")}
 checks.append("gateway supervisor completed successfully")
 return {"schema":"RP02_SYNTHETIC_BUILD_OUTPUT_REPLAY_V1","status":"PASS","build_stage_id":op["stage_id"],"build_attempt_id":op["attempt_id"],"build_operation_sha256":EXPECTED_BUILD_OP,"root_source_closure":closure_id,"dependency_closure":dependency_id,"binary_count":len(binary_ids),"binary_identities":sorted(binary_ids,key=lambda x:x["path"]),"output_file_count":len(expected),"registered_output_count":len(output_receipts),"cargo_warning_counts":warnings,"target_alias_audit":alias_audit,"checks":checks,"historical_access":False,"model_execution":False}

def main()->int:
 if len(sys.argv)!=3 or sys.argv[1]!="test": raise SystemExit("STAGE_REFUSED")
 mode,registration=sys.argv[1:]
 runtime=load_exact("rp02_test_runtime_binding_v3",RUNTIME_BINDING)
 dispatch=load_exact("rp02_test_dispatch_v9",HERE/"dispatch_guard_v9.py")
 runtime.verify_current_runtime()
 dispatch.verify_dispatch(mode,registration,Path(__file__))
 prior_failure=replay_prior_test_failure()
 prior_failure["v8_attempt"]=replay_v8_failure()
 replay=replay_build_outputs()
 replay["prior_test_attempt"]=prior_failure
 sys.path.insert(0,str(COMPLETION.resolve(strict=True)))
 import stage_rust_v2 as stage
 allowed=(GOV/"rp02_projection_audit_control_v1",ENGINEERING_V1,COMPLETION)
 runtime.normalize_approved_import_paths(allowed_import_roots=allowed)
 runtime.verify_current_runtime(allowed_import_roots=allowed)
 stage.CRATE=REPO/"program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3"
 stage.INBOX=INBOX; stage.RESOLVE=RESOLVE; stage.BUILD=BUILD_OUT; stage.TESTS=TEST_OUT
 stage.FIXTURE_EVIDENCE=Path(r"C:\rp02-v3-fixture-evidence-20261021-v9")
 stage.h.CRATE=stage.CRATE; stage.h.RESOLVE_ROOT=RESOLVE
 stage.h.TARGET=Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")
 stage.h.SCRATCH=TEST_SCRATCH; stage.h.FIXTURES=FIXTURE_ROOT
 stage.v.BUILD_ROOT=BUILD_OUT; stage.v.SOURCE_CLOSURE=ROOT_CLOSURE
 stage.staged_tests.OUTPUT=TEST_OUT
 sys.argv=[sys.argv[0],mode]
 result=stage.main()
 if not TEST_OUT.exists(): raise RuntimeError("TEST_OUTPUT_ROOT_MISSING")
 replay_path=TEST_OUT/"BUILD-OUTPUT-REPLAY.json"
 with replay_path.open("xb") as f:f.write(canonical(replay))
 steps=strict(TEST_OUT/"STEP-RECEIPTS.json")
 rows=steps.get("steps")
 if not isinstance(rows,list): raise RuntimeError("TEST_STEP_SCHEMA")
 rows.append({"name":"independent-build-output-replay","status":"PASS","checks":len(replay["checks"]),"build_operation_sha256":EXPECTED_BUILD_OP})
 (TEST_OUT/"STEP-RECEIPTS.json").write_bytes(canonical(steps))
 files=[ident(p) for p in sorted(files_under(TEST_OUT),key=lambda p:str(p).casefold()) if p.name!="FILE-INVENTORY.json"]
 inventory={"schema":"RP02_RUST_V2_INVENTORY_V1","files":files,"inventory_excludes_self":True}
 (TEST_OUT/"FILE-INVENTORY.json").write_bytes(canonical(inventory))
 actual={p.relative_to(TEST_OUT).as_posix() for p in files_under(TEST_OUT)}
 if actual!=set(dispatch.expected_outputs("test")): raise RuntimeError("TEST_OUTPUT_INVENTORY")
 print("TEST_STAGE_COMPLETE" if result==0 else "TEST_STAGE_PRESERVED_FAILURE",flush=True)
 return result
if __name__=="__main__": raise SystemExit(main())
