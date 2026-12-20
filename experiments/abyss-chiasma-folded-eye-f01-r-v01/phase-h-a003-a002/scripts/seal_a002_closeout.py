import hashlib,json,shutil
from datetime import datetime,timezone
from pathlib import Path
ROOT=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
A=ROOT/"phase-h-a003-a002"; R=A/"results"; RUNS=ROOT/"resource"/"runs"
TARGET=Path(r"D:\abyss-chiasma-folded-eye-f01-r-target")
def h(p):
 d=hashlib.sha256()
 with p.open("rb") as f:
  for b in iter(lambda:f.read(1<<20),b""): d.update(b)
 return d.hexdigest()
def size(p): return p.stat().st_size
def load(p): return json.loads(p.read_text(encoding="utf-8"))
def write(p,o):
 with p.open("x",encoding="utf-8",newline="\n") as f: json.dump(o,f,indent=2,sort_keys=True); f.write("\n")
# Preserve the execution journal byte-for-byte under its sealed successor name.
shutil.copyfile(R/"A002-USAGE-LEDGER-V01.jsonl",R/"A002-USAGE-LEDGER-V02.jsonl")
usage=[json.loads(x) for x in (R/"A002-USAGE-LEDGER-V02.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
runs=[x for x in usage if "run_id" in x]
local=load(R/"A002-RESOURCE-LEDGER-V01.json"); global_ledger=load(ROOT/"resource"/"RESOURCE-LEDGER-V01.json")
a_cpu=float(local["attempt_cpu_upper_seconds"]); a_wall=float(local["attempt_wall_upper_seconds"])
v3={
 "schema":"CHIASMA-F01R-A003-A002-RESOURCE-LEDGER-V03","campaign":local["campaign"],"attempt_id":local["attempt_id"],
 "status":"PARTIAL_EXPLICIT_BLOCKER","qualification":"HOLD","target_directory":local["target_directory"],
 "cpu_cap_seconds":local["cpu_cap_seconds"],"wall_cap_seconds":local["wall_cap_seconds"],
 "inherited_campaign_cpu_seconds":local["inherited_campaign_cpu_seconds"],"inherited_campaign_wall_seconds":local["inherited_campaign_wall_seconds"],
 "attempt_cpu_upper_seconds":a_cpu,"attempt_wall_upper_seconds":a_wall,
 "remaining_attempt_cpu_seconds":round(float(local["cpu_cap_seconds"])-a_cpu,3),
 "remaining_attempt_wall_seconds":round(float(local["wall_cap_seconds"])-a_wall,3),
 "global_campaign_cpu_upper_seconds":global_ledger["cumulative_cpu_upper_seconds"],
 "global_campaign_wall_upper_seconds":global_ledger["cumulative_wall_upper_seconds"],
 "global_campaign_cpu_remaining_seconds":global_ledger["remaining_cpu_seconds"],
 "global_campaign_wall_remaining_seconds":global_ledger["remaining_wall_seconds"],
 "global_attempt_reconciles":round(global_ledger["cumulative_cpu_upper_seconds"]-local["inherited_campaign_cpu_seconds"],3)==round(a_cpu,3) and round(global_ledger["cumulative_wall_upper_seconds"]-local["inherited_campaign_wall_seconds"],3)==round(a_wall,3),
 "usage_rows":len(runs),"failed_or_aborted_rows":sum(x.get("status") not in ("SUCCEEDED",) for x in runs),
 "host_memory_floor_bytes":global_ledger["host_floor_bytes"],"target_free_floor_bytes":global_ledger["target_free_floor_bytes"],
 "aggregate_rss_ceiling_bytes":global_ledger["aggregate_rss_ceiling_bytes"],"max_affinity_logical_processors":1,
 "cargo_jobs":1,"target_free_observed_before_final_build_bytes":390435131392,"g_drive_writes":"NONE_RECORDED",
 "timing_status":"REFUSED_BEFORE_CHILD_LAUNCH__QUIET_HOST_BACKGROUND_CPU_ABOVE_15_PERCENT",
 "source_usage_ledger":"results/A002-USAGE-LEDGER-V02.jsonl","source_guarded_ledger":"results/A002-RESOURCE-LEDGER-V01.json",
 "no_budget_reset":True}
write(R/"A002-RESOURCE-LEDGER-V03.json",v3)
# Source and dependency identity.
source_paths=[A/"Cargo.toml",A/"Cargo.lock"]
source_paths += sorted((A/"src").rglob("*"))
source_paths += sorted((A/"scripts").rglob("*"))
source_files=[]
for p in source_paths:
 if p.is_file():
  source_files.append({"path":p.relative_to(A).as_posix(),"bytes":size(p),"sha256":h(p)})
parent_paths=[ROOT/"src"/"fixed.rs",ROOT/"src"/"cert.rs",ROOT/"phase-h-a003"/"src"/"lib.rs",
 ROOT/"Cargo.toml",ROOT/"Cargo.lock",ROOT/"POPULATION-MANIFEST-V01.json"]
parent_refs=[{"path":str(p),"bytes":size(p),"sha256":h(p),"role":"frozen predecessor dependency or population contract"} for p in parent_paths]
binary=TARGET/"release"/"f01r-a003-observatory-a002.exe"
build=[x for x in runs if x.get("step","").startswith("a002-release-build-v11")]
source_manifest={
 "schema":"CHIASMA-F01R-A003-A002-SOURCE-MANIFEST-V01","campaign":local["campaign"],"attempt_id":local["attempt_id"],
 "workspace":str(A),"build_target":str(TARGET),"release_binary":{"path":str(binary),"bytes":size(binary),"sha256":h(binary)},
 "build_run_id":build[-1]["run_id"] if build else None,
 "cargo_arguments":build[-1].get("arguments") if build else None,
 "profile":{"opt_level":3,"lto":"thin","codegen_units":1,"panic":"abort","cargo_build_jobs":1,"offline":True,"locked":True},
 "dependencies":[{"name":"memmap2","version":"0.9.12"},{"name":"bytemuck","version":"1.25.2"},
 {"name":"hashbrown","version":"0.16.1"},{"name":"sha2","version":"0.10.9"},{"name":"smallvec","version":"1.15.2"}],
 "cargo_manifest_sha256":h(A/"Cargo.toml"),"cargo_lock_sha256":h(A/"Cargo.lock"),
 "files":source_files,"predecessor_source_references":parent_refs,
 "lineage_note":"A002 is an isolated successor. Root predecessor sources were read-only; the two shared resource-accounting files evolved through authorized append-only campaign usage."}
write(R/"A002-SOURCE-MANIFEST-V01.json",source_manifest)
# Frozen populations and derived physical slabs.
base_pop=load(ROOT/"POPULATION-MANIFEST-V01.json")
pops=[]
for item in base_pop["populations"]:
 name=item["population"]
 fixture=ROOT/item["native_fixture"]
 slab=TARGET/"slabs"/f"{name}-a002-v01.bin"
 dims=sorted({int(line.split("|")[2]) for line in fixture.read_text(encoding="utf-8").splitlines() if line})
 pops.append({"population":name,"cases":item["cases"],"dimensions":item["dimensions"],
  "frozen_jsonl":{"path":str(ROOT/item["file"]),"bytes":size(ROOT/item["file"]),"sha256":h(ROOT/item["file"])},
  "frozen_native_fixture":{"path":str(fixture),"bytes":size(fixture),"sha256":h(fixture)},
  "derived_slab":{"path":str(slab),"bytes":size(slab),"sha256":h(slab),"record_bytes":size(slab)//item["cases"]},
  "observed_fixture_dimensions":dims})
write(R/"A002-POPULATION-MANIFEST-V01.json",{
 "schema":"CHIASMA-F01R-A003-A002-POPULATION-AND-SLAB-MANIFEST-V01","campaign":local["campaign"],
 "predecessor_population_manifest":{"path":str(ROOT/"POPULATION-MANIFEST-V01.json"),"sha256":h(ROOT/"POPULATION-MANIFEST-V01.json"),"frozen_before_candidate_evaluation":base_pop["frozen_before_candidate_evaluation"]},
 "selection_policy":"unchanged frozen DEV, SELECT and STRESS; no regeneration",
 "populations":pops})
# Complete local artifact index plus linked immutable external measurements/build outputs.
excluded=[
 "results/ARTIFACT-SHA256-MANIFEST-V03.json",
 "results/ORRAENIX-REGISTRATION-READBACK-V01.json",
 "results/LIBRARY-REGISTRATION-READBACK-V01.json",
 "results/REGISTRATION-READBACK-V01.json"]
local_entries=[]
for p in sorted(A.rglob("*")):
 if not p.is_file(): continue
 rel=p.relative_to(A).as_posix()
 if rel in excluded: continue
 local_entries.append({"path":rel,"bytes":size(p),"sha256":h(p)})
external={}
def add(p,scope):
 if p.is_file():
  external[str(p)]={"path":str(p),"bytes":size(p),"sha256":h(p),"scope":scope}
# Both release binaries; the predecessor binary stays explicitly identified.
add(binary,"A002 current experimental release binary")
add(Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory.exe"),"frozen predecessor A003 binary; current build identity only")
# Frozen source populations and derived slabs.
for item in base_pop["populations"]:
 add(ROOT/item["file"],"frozen predecessor population JSONL")
 add(ROOT/item["native_fixture"],"frozen predecessor native fixture")
 add(TARGET/"slabs"/f'{item["population"]}-a002-v01.bin',"A002 derived immutable record slab")
add(TARGET/"checkpoints"/"A002-CHECKPOINT-V02.bin","A002 cross-process checkpoint control")
# Preserve every guarded run's append-only journal and captured streams as linked external artifacts.
for row in runs:
 d=RUNS/row["run_id"]
 if d.is_dir():
  for p in d.rglob("*"):
   if p.is_file(): add(p,"guarded run journal or captured stdout/stderr; run_id="+row["run_id"])
manifest={
 "schema":"CHIASMA-F01R-A003-A002-ARTIFACT-SHA256-MANIFEST-V03","campaign":local["campaign"],
 "attempt_id":local["attempt_id"],"terminal_disposition":"F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER",
 "qualification":"HOLD","generated_utc":datetime.now(timezone.utc).isoformat(),
 "entries":local_entries,"entry_count":len(local_entries),"total_bytes":sum(x["bytes"] for x in local_entries),
 "external_artifacts":sorted(external.values(),key=lambda x:x["path"]),
 "external_artifact_count":len(external),"excluded_post_seal":excluded,
 "custody_note":"Notebook and Library registration are metadata-only. These references do not transfer permanent binary custody."}
manifest_path=R/"ARTIFACT-SHA256-MANIFEST-V03.json"
write(manifest_path,manifest)
print(json.dumps({"resource_ledger":v3,"source_files":len(source_files),"population_count":len(pops),
 "artifact_entries":len(local_entries),"external_artifacts":len(external),"manifest_sha256":h(manifest_path),
 "manifest_bytes":size(manifest_path),"attempt_remaining_cpu":v3["remaining_attempt_cpu_seconds"],
 "attempt_remaining_wall":v3["remaining_attempt_wall_seconds"]},separators=(",",":")))
