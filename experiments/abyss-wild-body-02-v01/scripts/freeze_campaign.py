"""Create campaign source/population/resource admission receipts."""
from __future__ import annotations
import ctypes, hashlib, json, os, pathlib, platform, shutil, subprocess, sys

ROOT=pathlib.Path(__file__).resolve().parents[1]
DATA=ROOT/"data"/"admission-bundle-v01"
REPO=ROOT.parents[1]
def sha(p):
    h=hashlib.sha256()
    with pathlib.Path(p).open("rb") as f:
        for b in iter(lambda:f.read(1<<20),b""):h.update(b)
    return h.hexdigest()
def hashfiles(paths):return [{"path":str(p),"bytes":p.stat().st_size,"sha256":sha(p)} for p in sorted(paths)]
def readj(p):return json.loads(pathlib.Path(p).read_text(encoding="utf-8"))
def jsonl(p):return [json.loads(x) for x in pathlib.Path(p).read_text(encoding="utf-8").splitlines() if x.strip()]
def mem_status():
    class M(ctypes.Structure):
        _fields_=[("dwLength",ctypes.c_ulong), ("dwMemoryLoad",ctypes.c_ulong), ("ullTotalPhys",ctypes.c_ulonglong), ("ullAvailPhys",ctypes.c_ulonglong), ("ullTotalPageFile",ctypes.c_ulonglong), ("ullAvailPageFile",ctypes.c_ulonglong), ("ullTotalVirtual",ctypes.c_ulonglong), ("ullAvailVirtual",ctypes.c_ulonglong), ("ullAvailExtendedVirtual",ctypes.c_ulonglong)]
    m=M();m.dwLength=ctypes.sizeof(M)
    if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m)):
        return {"total_bytes":m.ullTotalPhys,"available_bytes":m.ullAvailPhys,"memory_load_percent":m.dwMemoryLoad}
    return {"available":False}

bundle=readj(DATA/"SHA256-MANIFEST.json")
auth=readj(DATA/"AUTHORITY-AND-COMPLETENESS-MANIFEST.json")
objects=jsonl(DATA/"objects.jsonl"); rels=jsonl(DATA/"relationships.jsonl"); revisions=jsonl(DATA/"revisions.jsonl"); transitions=jsonl(DATA/"revision_transitions.jsonl")
splits={s:sum(o["split"]==s for o in objects) for s in ("DEV","SELECT","STRESS")}
pred=ROOT/"source"/"predecessor-wb01"
attach=ROOT/"source"/"user-attachments"
tq=REPO/"rust-native"/"phoenix-spikes"/"phoenix-turboquant"
emb=REPO/"phoenix-native"/"crates"/"phoenix-memory-embeddings"
tq_files=list(tq.rglob("*.rs"))+[tq/"Cargo.toml"]
emb_files=list(emb.rglob("*.rs"))+[emb/"Cargo.toml"]

pins=[
 {"local_id":"abyss-wild-body-01-scientist-review-v01","revision_id":"r-orraenix-56be8d3439998246b993b6159d08746de8258d0a5a0447e32b7d46db7c606c7a","payload_sha256":"9a462a8eec95ecb4275a970cc15cbe37d3c37938c33ff0a9f675ef904c5fde76"},
 {"local_id":"abyss-wild-body-admission-bridge-review-v01","revision_id":"r-orraenix-2e1598e59adad4dbd336b934b1d7db4cdf5b8c7a53db1af111c21458a68ad290","payload_sha256":"c4d26268cc2f3f859da9eae9ee477ff46a32f60b1bd6c82ead767b65bda06899"},
 {"local_id":"abyss-wild-body-02-scientific-design-v01","revision_id":"r-orraenix-99c419769b8354004677b465a22296f405803708e1628393ebf0c31d9c9491d7","payload_sha256":"24da9ade28db93dd98128feb56e149f5c2b7a03ef476915fd53b579d6aa61866"},
 {"local_id":"abyss-wild-body-02-cooperative-mathematical-pass-ii-v01","revision_id":"r-orraenix-3299dcc038fed6e3a9801caa9ae3892dedf923213703d6ac2ce234a4ebcd889f","payload_sha256":"749a654277ff96c3f86c402ce0a00e75b9a46899627f6a45589b2395e9fe22fe"},
 {"local_id":"abyss-wild-body-02-coupled-mathematical-pass-iii-v01","revision_id":"r-orraenix-ee856e7b577cf6d0e90ffce79ca9c199e13c5cc6aa93bfd772dc63ccf112ce4c","payload_sha256":"80e579ea0668d15d2933d370d0191a13d68c97a9a5eb7a45dacde3dcf6767899"},
 {"local_id":"abyss-dynamic-eye-de01-observer-contract-v01","revision_id":"r-orraenix-d87feaeaba3b47119a92f249d151ff397f00a62a756fa6e81ab8169e26b9261b","payload_sha256":"1abfd621bf893643174b86d6594129fabc4d9fdee6f3ddd37ca41150f5f14305"},
 {"local_id":"abyss-dynamic-eye-dedicated-mathematical-pass-iv-v01","revision_id":"r-orraenix-f2a5f130e03f43f5ff67a34ead6fe3095a284490518ece62bc8363d7709eeb35","payload_sha256":"debbd3d75b67fbf3094f5be92aceab70ddcfe239063ece03a76fc423614e26a6"},
 {"local_id":"abyss-common-body-mathematical-pass-i-v01","revision_id":"r-orraenix-20f5e11126bc6673d9afd3bc21f2397eebfe52212fa28d271fd1865de1fd8b35","payload_sha256":"a8ecb57a267086c8c709d51b6841e81a3d599536a98af8b35d4eb7235c4fc2c3"},
 {"local_id":"abyss-distributive-body-mathematical-pass-ii-v01","revision_id":"r-orraenix-4894137657e7cc68599c33e0acc13cda0e83a7ce2fc50478640b6766505329ca","payload_sha256":"c7ddf152b96b05ec95fe711d3e7f57392beafcb7428e8b82f7d242a48325d2d5"},
 {"local_id":"abyss-physical-eye-expedition-i-scientist-review-v01","revision_id":"r-orraenix-70d7ac4eb6d0d6d92210de57623f388e71e917795911406518dd19a41d9a489c","payload_sha256":"8504b7e50900cb7e08db40bfddf44828fde98ce5080edb1476a64c59f79e0364"},
]
source={
 "schema":"abyss.wild_body_ii.source_inheritance.v1","campaign":"abyss-wild-body-02-v01","execution_authority":"direct owner message: Owner GO; scientific qualification HOLD","terminal_status":"scientist review required",
 "user_charter":{"path":"source/user-attachments/OWNER-GO-CHARTER-SOURCE.txt","sha256":sha(attach/"OWNER-GO-CHARTER-SOURCE.txt")},
 "user_mathematical_pass":{"path":"source/user-attachments/MATHEMATICAL-PASS-II-SOURCE.txt","sha256":sha(attach/"MATHEMATICAL-PASS-II-SOURCE.txt")},
 "admitted_bundle":{"source_path":"C:/orraenix-data/research-bundles/wild-body-admission-v01","campaign_copy":"data/admission-bundle-v01","bundle_id":auth.get("bundle_id"),"manifest_file_count":bundle["file_count"],"sha256_manifest_sha256":sha(DATA/"SHA256-MANIFEST.json"),"authority_manifest_sha256":sha(DATA/"AUTHORITY-AND-COMPLETENESS-MANIFEST.json"),"manifest_verified_files":len(bundle["files"]),"unmanifested_sidecars_excluded":[{"name":"vectors/first-breath-wild-body.sqlite-shm","bytes":32768,"disposition":"left in source; excluded from frozen copy"},{"name":"vectors/first-breath-wild-body.sqlite-wal","bytes":0,"disposition":"left in source; excluded from frozen copy"}],"sidecar_origin":"created when the source SQLite database was inspected; source was not altered or cleaned by this campaign","authority_scope":"domain_shared Notebook and Library records only; not a complete archive census; no W0 telemetry, private/sealed, Foxglove or agent-domain data"},
 "predecessor_wild_body_i":{"evidence_directory":"source/predecessor-wb01","files":hashfiles(list(pred.iterdir())),"status":"lineage only; predecessor was not modified"},
 "pinned_r02_records":{"domain":"domain_shared Notebook", "records":pins,"note":"Exact revisions and payload hashes read from ORRAENIX Workbench R02; captured KV3 migration-era resource identifiers remain data, not a reopened Kammi V3 service."},
 "historical_replay":{"expected_archive":"abyss_wild_body_ii_mathematical_inheritance.zip","expected_bytes":5965,"expected_sha256":"3821d0fe4fbf07abb9a38a7e774d8bec8747fb269efb31d4816ad1106c6f4130","recovery_status":"not recovered in searched attachment/Temp/Downloads locations","original_pass_ii_python_sha256":"f9820bd527c31cca23bfd81890ef9074d53f1fe35817a276b5d1c6043c59120e","original_pass_ii_results_sha256":"202941c0fed2cc594f6e4eac17265bf47799e0646d4183bab3f5b3794935e523","disposition":"unavailable; fresh Rust and Python instruments are separately identified, not historical replay"},
 "tq4_source":{"crate":"phoenix-turboquant 0.1.0, local unmodified path dependency","crate_manifest_sha256":sha(tq/"Cargo.toml"),"files":hashfiles(tq_files),"format_contract_crate":"phoenix-memory-embeddings 0.1.0","format_contract_manifest_sha256":sha(emb/"Cargo.toml"),"format_contract_files":hashfiles(emb_files),"contract":"experimental PHXTQ001 4-bit candidate retrieval, source row IDs verified against the manifest, exact f32 slab used for reranking; no source modification or encoding/training"},
 "population":{"objects":len(objects),"split_counts":splits,"relationships":len(rels),"revisions":len(revisions),"payload_changing_transitions":sum(t.get("payload_changed",False) for t in transitions),"generation_id":"203cbee9d569d57ee997561358982da5cddb10110b44328f7eeeddb04ae22811","space_id":"dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a","producer":"phoenix-embed/jina-embeddings-v5-text-nano-retrieval","dimension":768,"metric":"inner_product_f32","normalization":"unit_l2","exact_representation_id":"54038184e06c4bd23daf905f42a64653f29ad4934cd2f052174fbc3b6c31fa8e","tq4_representation_id":"3dd3a11993cc1552d2627a120386352edebb2735ab59e0a49e0bb9202197e9ad"},
 "workload_exposure":{"w1_tasks":36,"w1_observations":28,"w1_numerical_queries":12,"all_w1_queries_and_observations_seen":"true","w1_use":"development/diagnostic only; no unseen-query claim","frozen_w2_task_manifest":"data/task-manifests/WBII-03-W2-TASK-PARTITION-V01.json","w0_telemetry":"not accessed"},
 "boundary":"No production integration, no training, no protected holdout, no successor expedition."
}
(ROOT/"source"/"WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json").write_text(json.dumps(source,sort_keys=True,indent=2)+"\n",encoding="utf-8")

task=readj(ROOT/"data"/"task-manifests"/"WBII-03-W2-TASK-PARTITION-V01.json")
pop={"schema":"abyss.wild_body_ii.population_and_workload.v1","campaign":"abyss-wild-body-02-v01","source_bundle_id":auth.get("bundle_id"),"object_count":len(objects),"split_counts":splits,"relationship_count":len(rels),"relation_kind_counts":dict(__import__("collections").Counter(r["relation_kind"] for r in rels)),"frozen_w2_task_manifest_sha256":sha(ROOT/"data"/"task-manifests"/"WBII-03-W2-TASK-PARTITION-V01.json"),"frozen_w2_tasks":[{"task_id":t["task_id"],"split":t["split"],"root_resource_id":t["root_resource_id"],"path_kinds":t["path_kinds"],"candidate_count":t["candidate_count"],"query_task_id":t["query_task_id"]} for t in task["tasks"]],"w2_partition":{"DEV":1,"SELECT":0,"STRESS":2},"select_unavailable_reason":"No same-split, current-revision, two-hop typed path group had at least two distinct candidate endpoints.","w1_exposure":"All 36 task definitions and 28 supplied observations are known; all inherited query vectors are exposed. W1 is diagnostic only.","controls_not_admitted":["W0 genuine organic traces","protected holdout","private/sealed records","full archive census"]}
(ROOT/"data"/"task-manifests"/"WBII-PE-D02-POPULATION-AND-WORKLOAD-MANIFEST-V01.json").write_text(json.dumps(pop,sort_keys=True,indent=2)+"\n",encoding="utf-8")

class M(ctypes.Structure):
    _fields_=[("dwLength",ctypes.c_ulong),("dwMemoryLoad",ctypes.c_ulong),("ullTotalPhys",ctypes.c_ulonglong),("ullAvailPhys",ctypes.c_ulonglong),("ullTotalPageFile",ctypes.c_ulonglong),("ullAvailPageFile",ctypes.c_ulonglong),("ullTotalVirtual",ctypes.c_ulonglong),("ullAvailVirtual",ctypes.c_ulonglong),("ullAvailExtendedVirtual",ctypes.c_ulonglong)]
m=M();m.dwLength=ctypes.sizeof(M); ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
disks={}
for d in ("C:\\","D:\\","G:\\"):
    try:
        x=shutil.disk_usage(d);disks[d]={"total_bytes":x.total,"free_bytes":x.free}
    except OSError:disks[d]={"available":False}
host={"schema":"abyss.wild_body_ii.resource_admission.v1","campaign":"abyss-wild-body-02-v01","timestamp_utc":__import__("datetime").datetime.now(__import__("datetime").timezone.utc).isoformat(),"os":platform.platform(),"architecture":platform.machine(),"logical_cpus":os.cpu_count(),"physical_memory_total_bytes":m.ullTotalPhys,"physical_memory_available_bytes":m.ullAvailPhys,"storage":disks,"rustc":subprocess.check_output(["rustc","--version"],text=True).strip(),"cargo":subprocess.check_output(["cargo","--version"],text=True).strip(),"target_dir":"D:/abyss-wild-body-02-target","g_drive_used":False,"enforced_software_ceilings":{"rows":100000,"dimensions":16384,"vector_slab_bytes":256*1024*1024,"jsonl_input_bytes_each":16*1024*1024,"tq4_bytes":256*1024*1024,"query_bytes":1024*1024,"result_bytes":64*1024*1024},"os_process_memory_cap_enforced":False,"rationale":"Actual admitted files are fixed-size mapped inputs; source shape and byte ceilings are checked before access. No machine-specific hard process cap was imposed; runtime process sampling is a separate measured observation."}
(ROOT/"results"/"WBII-PE-D03-RESOURCE-ADMISSION-V01.json").write_text(json.dumps(host,sort_keys=True,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"source_manifest":str(ROOT/"source"/"WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json"),"population":str(ROOT/"data"/"task-manifests"/"WBII-PE-D02-POPULATION-AND-WORKLOAD-MANIFEST-V01.json"),"resource":str(ROOT/"results"/"WBII-PE-D03-RESOURCE-ADMISSION-V01.json"),"bundle_manifest_entries":bundle["file_count"],"object_count":len(objects),"split_counts":splits},sort_keys=True))
