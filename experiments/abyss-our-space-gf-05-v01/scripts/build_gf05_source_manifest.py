from pathlib import Path
import hashlib,json,re,platform,subprocess,datetime,shutil,os

ROOT=Path(__file__).resolve().parents[1]
PIN=ROOT/"sources/pinned-notebook"
PINNED=[
("abyss-our-space-final-architecture-v01","r-orraenix-7eafd56b1935672cf18df3e582a06b7bfbbeac34a55890245e3ff8a554f9cad5","860b0c7bcf11707ab2d404cff9458927468f0bb863f5f9e98c7de01c0220c5a5",8198),
("abyss-mathematical-pass-i","r-orraenix-d7e8f72ef4954d3cc8d11076dd59d6bd75fb514bdefc733eec1b3b9a3e89fd73","671e0801cdbae1d66be534f4dc3ded0a56b5a42c98bda0f51e43bde05e5e0680",3587),
("abyss-our-space-mathematical-pass-ii","r-orraenix-aad3dbb85c4c9b3a6b5478933ce2d3c7a7d24778d5b048d57a51e6483f1cf80c","af961596eef6f56fbff31b0646840dbd15d056589b0a2dc4d492dbec21291446",4406),
("abyss-our-space-mathematical-pass-iii","r-orraenix-33c52e168268747739243927abf91c5d486faf52f1bee0d271ad9fc11ce79ec6","ac17cbc9c0f9294d8bb91acde917e109b52c4e1d600fe7bac543035f944defaa",4965),
("abyss-our-space-mathematical-pass-iv","r-orraenix-c2fb511fa4feee4c41bdb8b6ad113ce24b71f3dccd9e29355cf62fd3534b4452","7626aefa2f77371489e97876ec6eb33dabbd547de49fa5bfd4e29b3814faec4d",6141),
("abyss-gf02-scientist-review-v01","r-orraenix-e7124ee6a06093e98d30fff316301e1a1c741efbf5b860d58b5f3898ff148fe7","6eadc71eae4853dd32ed8f49b186f8da58917bb2ca308a9843f51f050d0a99d9",3848),
("abyss-gf03-scientist-review-v01","r-orraenix-62c0d82d575777143b0b02a6191676fb9add8ffe60f314460857d188abcd5ace","e27f80d1cbf2999f918086d1cf6e1f523c681d274d73c70e4e5a764e9f82dc34",3876),
("abyss-gf04-progressive-atlas-v01","r-orraenix-155e975e733490b74a74de379eb8e82efbfcebe083d14927fb63fd30b21683a4","1b9cd97ced3cba4e862c282ee886be83e800ae9ffc6c7347cbf51f0206dc15c4",3578),
("abyss-gf04-scientist-handoff-review-v01","r-orraenix-5db4598e8e932b72fdef9812211c37bd98886f8d3cf40a344ccaec258c15e652","7c61075092c9c2102ba767f33e27f24e091504fd487be8205a246f48b2696e5a",2496),
("abyss-dive-v-mutable-body-mathematical-pass-v01","r-orraenix-243ba18be3c69fa7818cf99158a05a92f8ccbfc0330b2736d203aaacc9e37e6f","ee3ec68d41db32e8409e89b23127b3c9cf00ec5f009045e891f30c3ca5617196",3761),
("abyss-dive-v-mutable-body-mathematical-pass-ii-v01","r-orraenix-1052eb90426e8b7ff1c53feb3fb6d3624193b1c7cfcfad2613e95a101f800575","11d75536f99b80e20fee792b3a622af7a387f72a37bba5566a53e6375d57b850",3938),
("abyss-dynamic-eye-dedicated-mathematical-pass-ii-v01","r-orraenix-4631359d0773c3d3682134892ee0b2b3b130268a87737f97a6484c823f8499f6","12fd9b8681801fc157f92d55c2c98484e66e0302a19143e8e39c5e8593a42748",3762),
("abyss-epistemic-body-transition-and-role-sufficiency-v01","r-orraenix-9bda26bdfff5157cd622cd127bae8071d5cf04f7037135d900dbb7bd5b7c749d","7073b250d66af3df2241c8ed73e2530e9b9554e47751cd68c79a954cbc8b5b4e",3132),
]
def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()

pins=[]
for local_id,revision,digest,size in PINNED:
    path=PIN/(local_id+".txt")
    data=path.read_bytes()
    got=sha(path)
    if len(data)!=size or got!=digest:raise SystemExit(f"pinned source mismatch {local_id}: {len(data)} {got}")
    pins.append({"domain":"notebook","local_id":local_id,"revision_id":revision,"payload_digest":digest,"bytes":size,"local_copy":"sources/pinned-notebook/"+path.name,"readback_verified":True,"access_tier":"domain_shared","lifecycle":"working"})
source=ROOT/"sources/owner-go/OWNER-GO-GF05-20261212.txt"
owner={"kind":"direct_owner_authorization_attachment","path":"sources/owner-go/OWNER-GO-GF05-20261212.txt","bytes":source.stat().st_size,"sha256":sha(source),"execution_authority":"GO","scientific_qualification":"HOLD"}
def crate_inventory(base):
    out=[]
    for p in sorted((base/"crates").rglob("*")):
        if p.is_file() and p.suffix in (".rs",".toml"):
            out.append({"path":p.relative_to(base).as_posix(),"bytes":p.stat().st_size,"sha256":sha(p)})
    return out
inherited=crate_inventory(ROOT)
lock=ROOT/"Cargo.lock"
lock_text=lock.read_text(encoding="utf-8")
wanted={"abyss-contract","abyss-reference","abyss-structural","abyss-gf02-lab","abyss-geometric","abyss-gf03-lab","abyss-gf04-lab","abyss-gf05-lab","hashbrown","memchr","memmap2","bytemuck","zerocopy","wide","sha2","serde","serde_core","serde_json","tempfile"}
deps={}
for block in lock_text.split("[[package]]"):
    m=re.search(r'name = "([^"]+)"\s+version = "([^"]+)"',block)
    if m and m.group(1) in wanted:deps[m.group(1)]=m.group(2)
pop=ROOT/"POPULATION-MANIFEST-GF05-V03.json"
popdata=json.loads(pop.read_text(encoding="utf-8"))
prior_pop_v01=ROOT/"results/gf05-native-fresh-v01-a001/POPULATION-MANIFEST-GF05-V01-FROZEN.json"
prior_pop_v02=ROOT/"POPULATION-MANIFEST-GF05-V02.json"
baseline_fixture=ROOT/"data/gf02/populations/DEV/balanced_tree-n128.abg"
def drive_free(letter):
    try:return shutil.disk_usage(Path(letter+":\\")).free
    except OSError:return None
campaign_sources=[]
for base in (ROOT/"scripts",ROOT/"contracts"):
    for path in sorted(base.rglob("*")):
        if path.is_file():
            campaign_sources.append({"path":path.relative_to(ROOT).as_posix(),"bytes":path.stat().st_size,"sha256":sha(path)})
for path in (ROOT/"Cargo.toml",ROOT/"Cargo.lock"):
    campaign_sources.append({"path":path.relative_to(ROOT).as_posix(),"bytes":path.stat().st_size,"sha256":sha(path)})
doc={
 "schema":"abyss.gf05.source-manifest.v1",
 "campaign":"abyss-our-space-gf-05-v01",
 "created_date":"2026-12-12",
 "authority":{"execution":"GO","qualification":"HOLD","scope":"V-00 through V-05","source":"direct Owner GO attachment; not reconstructed from Notebook","attachment":owner},
 "operational_research_authority":"Unified ORRÆNIX Workbench R02; Kammi V3 routes prohibited by Owner GO",
 "notebook_pins":pins,
 "four_foundational_mathematical_passes":pins[1:5],
 "primary_math_predecessors":{"pass_i":pins[9],"pass_ii":pins[10]},
 "inherited_workspace":{"source_campaign":"abyss-our-space-gf-04-v01","source_path":"C:/code land/clean-rust/experiments/abyss-our-space-gf-04-v01","workspace_copied":True,"crate_source_inventory":inherited,"crate_file_count":len(inherited),"cargo_lock_sha256":sha(lock),"pinned_dependency_versions":deps,"source_versions_are_local_lockfile_and_hashes":True,"fixture_regression_copy":{"source_campaign":"abyss-our-space-gf-04-v01","source_path":"data/gf02/populations/DEV/balanced_tree-n128.abg","local_path":"data/gf02/populations/DEV/balanced_tree-n128.abg","bytes":baseline_fixture.stat().st_size,"sha256":sha(baseline_fixture),"hash_matched_source_on_copy":True}},
 "campaign_source_inventory":campaign_sources,
 "original_scratch_retrieval":{"expected":[{"name":"abyss_mutable_body_math.py","sha256":"486178b25285c0ccc32fb3256b88f98c69b3f54eccd53b15f081850405b8075d"},{"name":"abyss_mutable_body_math_results.json","sha256":"62458b4d3a4c4a18b453e02a701a70b05b26bb1382a107db3ee3378d803a0faf"},{"name":"abyss_mutable_body_pass_ii.py","sha256":"44c7b2ff3f9906ef126d7ca0be04c9af1eaa8a12841d9b6ecef545536ba04d25"},{"name":"abyss_mutable_body_pass_ii_results.json","sha256":"c83efe6ffed2e4b549f5150e3cf61102452d13686ea2219478ed6f9e585fa78c"}],"local_search":["C:/code land/clean-rust/experiments","C:/Users/shuga/.codex/attachments"],"orraenix_search":"Exact names and declared hashes queried in the ORRÆNIX library archive; results were partial_budget_exhausted and returned unrelated source-snapshot indexes, not matching artifact records.","status":"NOT_RECOVERED; no original scratch content or run is claimed as replayed","reconstructed_controls_identity":"GF05-NATIVE-FRESH-V01"},
 "population_manifest":{"path":"POPULATION-MANIFEST-GF05-V03.json","population_revision":"V03","bytes":pop.stat().st_size,"sha256":sha(pop),"fixture_count":popdata["fixture_count"],"total_frozen_bytes":popdata["total_frozen_bytes"],"supersedes":[{"path":"results/gf05-native-fresh-v01-a001/POPULATION-MANIFEST-GF05-V01-FROZEN.json","bytes":prior_pop_v01.stat().st_size,"sha256":sha(prior_pop_v01),"disposition":"preserved unchanged; zero-weight decrease entries failed mutation admission; no result issued"},{"path":"POPULATION-MANIFEST-GF05-V02.json","bytes":prior_pop_v02.stat().st_size,"sha256":sha(prior_pop_v02),"disposition":"successful exploratory parity run retained; storage mutation locality labels did not produce the declared hotset-versus-dispersed contrast"}]},
 "resource_census":{"observed_utc":datetime.datetime.now(datetime.timezone.utc).isoformat(),"logical_processors":os.cpu_count(),"gc_available_memory_estimate_bytes":34239672320,"drive_free_bytes":{"C":drive_free("C"),"D":drive_free("D"),"G":drive_free("G")},"build_target":"D:/abyss-gf05-target-20261212","workspace_drive":"C:","G_used":False,"planned_working_set_guard_bytes":536870912,"planned_frozen_input_guard_bytes":67108864,"note":"Drive space and the available-GC-memory figure are observations, not operating-system process limits. G is reserved to another campaign and had insufficient free space; the build target is D."},
 "retention":"Source contents and synthetic fixtures remain local; ORRÆNIX registration will include bounded shared scientific text and metadata as authorized."
}
(ROOT/"SOURCE-MANIFEST-GF05-V01.json").write_text(json.dumps(doc,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({"pins":len(pins),"crate_files":len(inherited),"dependencies":deps,"owner_sha256":owner["sha256"],"population_fixtures":popdata["fixture_count"],"source_manifest_sha256":sha(ROOT/"SOURCE-MANIFEST-GF05-V01.json")}))
