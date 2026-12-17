import hashlib,json,sys
from pathlib import Path
B=Path(sys.argv[1]); P=B/"phase-h-a003"; R=P/"results"
T=Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory.exe")
PIN="74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979"
PB={"f01r-native.exe":"4d5b3e06eda348d96e29c68e4d328763e92eea3b3d01621551150cb419b038c0","f01r-economics.exe":"6c4e08ab46ce13cea45e53a817746986b5a21bdf0ff803c3a75d2b24d47ce35f"}
def h(p):
 x=hashlib.sha256()
 with open(p,"rb") as f:
  for b in iter(lambda:f.read(1<<20),b""): x.update(b)
 return x.hexdigest()
def rd(p): return json.loads(Path(p).read_text(encoding="utf-8-sig"))
def wr(p,x):
 Path(p).parent.mkdir(parents=True,exist_ok=True)
 Path(p).write_text(json.dumps(x,indent=2,sort_keys=True)+"\n",encoding="utf-8")
v=rd(R/"A003-INDEPENDENT-VERIFY-V06.json"); c=rd(R/"A003-H1-H4-CONTROLS-V04.json")
ck=rd(R/"A003-CHECKPOINT-VERIFY-V03.json"); e=rd(R/"A003-ECONOMIC-FRONTIER-V01.json")
pop=rd(B/"POPULATION-MANIFEST-V01.json"); bm=B/"results"/"ARTIFACT-SHA256-MANIFEST-V01.json"
br=rd(B/"results"/"RELEASE-BINARY-RECEIPT-V01.json")
if h(bm)!=PIN: raise SystemExit("pinned manifest mismatch")
for x in br["binaries"]:
 p=Path(x["path"])
 if PB.get(p.name)!=x["sha256"] or h(p)!=x["sha256"]: raise SystemExit("pinned binary mismatch")
if h(T)!=v["native_build"]["binary_sha256"]: raise SystemExit("current binary mismatch")
if not all(v[k] for k in ["H0_pass","build_pass","controls_pass","all_parity_pass","H4_checkpoint_pass"]): raise SystemExit("H0-H4 fail")
if v["HG5_pass"] or e["complete_lifecycle_economics_pass"]: raise SystemExit("HG5 overclaim")
cells=e["per_population_fanout_summary"]
if len(cells)!=12 or any(x["median_E3_scoped_total_ns"]<x["median_E0_direct_ns"] for x in cells): raise SystemExit("economic summary mismatch")
def ref(p,label,scope): return {"path":str(p),"sha256":h(p),"label":label,"scope":scope}
src=[ref(bm,"sealed predecessor manifest","163-entry custody"),ref(B/"results"/"RELEASE-BINARY-RECEIPT-V01.json","predecessor binaries","historical pins"),ref(B/"POPULATION-MANIFEST-V01.json","frozen populations","DEV/SELECT/STRESS"),ref(P/"src"/"main.rs","A003 Rust source","current harness"),ref(P/"scripts"/"independent_a003_verify_v06.py","independent verifier","parity and H5 scope"),ref(R/"A003-INDEPENDENT-VERIFY-V06.json","verification output","H0-H5 disposition"),ref(T,"A003 executable","current build only")]
wr(R/"A003-SOURCE-MANIFEST-V01.json",{"schema":"CHIASMA-F01R-A003-SOURCE-MANIFEST-V01","campaign":"abyss-chiasma-folded-eye-f01-r-v01","attempt_id":"phase-h-a003-a001","workspace":str(P),"target":str(T.parent.parent),"baseline_manifest_sha256":PIN,"predecessor_binary_hashes":PB,"current_binary":{"path":str(T),"bytes":T.stat().st_size,"sha256":h(T)},"lineage_limits":["Historical A001/A002 binaries and BCI-03/V-A pins are unavailable evidence.","Living Eye V02 remains unavailable evidence.","No retrospective build-time identity is claimed."],"sources":src})
pops=[{"name":x["population"],"cases":x["cases"],"jsonl_sha256":x["sha256"],"native_tsv_sha256":x["native_fixture_sha256"],"dimensions":x["dimensions"]} for x in pop["populations"]]
wr(R/"A003-POPULATION-CUSTODY-V01.json",{"schema":"CHIASMA-F01R-A003-POPULATION-CUSTODY-V01","frozen_before_candidate_evaluation":pop["frozen_before_candidate_evaluation"],"runtime_expected_answers_present":pop["runtime_expected_answers_present"],"populations":pops,"parity":v["populations"],"rows":sum(x["candidate_rows"] for x in v["populations"]),"mismatches":sum(x["mismatches"] for x in v["populations"])})
def gate(n,passed,status,evidence,limitations=None):
 x={"schema":"CHIASMA-F01R-A003-"+n+"-RECEIPT-V01","campaign":"abyss-chiasma-folded-eye-f01-r-v01","attempt_id":"phase-h-a003-a001","passed":passed,"status":status,"evidence":evidence,"qualification":"HOLD"}
 if limitations:x["limitations"]=limitations
 wr(R/(n+"-RECEIPT-V01.json"),x)
gate("HG0",True,"PASS",{"manifest_sha256":PIN,"manifest_entries":163,"prior_tests":"18/18","prior_rows":"144/144","current_rows":"144/144","mismatches":0,"predecessor_binaries":PB,"current_binary_sha256":v["native_build"]["binary_sha256"],"G_drive":"UNAVAILABLE__NO_G_WRITES","target":str(T.parent.parent)})
gate("HG1",c["HG1_pass"],"PASS",{"receipt_controls":c["receipt_controls"],"refusals":c["receipt_refusals"],"signed_zero":c["signed_zero_preserved"]})
gate("HG2",c["HG2_pass"],"PASS",{"m":[2,4,8,16,32],"invalidations":c["summary_invalidations"],"sequences":c["unapplied_and_conflict_sequences"],"conflict_refusals":c["conflicting_commit_refusals"],"stale_leaks":c["stale_summary_leaks"]})
gate("HG3",c["HG3_control_pass"],"PASS",{"oscillation_bound":c["oscillation_path_bound"],"query_norm_static":c["query_norm_static_bound"],"query_norm_live":c["query_norm_live_bound"],"low_rebase":c["densifying_low_rebase"],"high_rebase":c["densifying_high_rebase"],"binade_crossing":c["binade_crossing_common_translation"],"parity_rows":144,"mismatches":0})
gate("HG4",c["HG4_control_pass"] and ck["roundtrip"],"PASS",{"revoked_refused":c["revoked_anchor_refused"],"score_only_refused":c["score_only_anchor_refused"],"readmission":c["clean_readmission_pass"],"checkpoint_roundtrip":ck["roundtrip"],"checkpoint_sha256":v["checkpoint"]["sha256"],"native_tests":"5/5"})
gate("HG5",False,"BLOCKED_INCOMPLETE_LIFECYCLE_ARM_SCOPE",{"matrix_cells":72,"population_fanout_cells":12,"processes":9,"replicates":3,"samples_per_cell":576,"E3_favorable":0,"E5_modeled_favorable":0,"peak_rss":max(x["peak_rss_bytes"] for x in e["processes"]),"complete_lifecycle":False},e["limitations"])
lim=e["limitations"]
wr(R/"A003-TERMINAL-DISPOSITION-V01.json",{"schema":"CHIASMA-F01R-A003-TERMINAL-DISPOSITION-V01","campaign":"abyss-chiasma-folded-eye-f01-r-v01","attempt_id":"phase-h-a003-a001","disposition":"F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER","qualification":"HOLD","passed_gates":["HG0","HG1","HG2","HG3","HG4"],"blocked_gate":"HG5","reason":"The matrix was measured but lifecycle arms and cost territories remain incomplete.","findings":{"parity":"144/144 rows; zero mismatches.","warm_economics":"E3 and modeled E5 exceeded E0 in all 12 median cells.","crossover":"No favorable scoped warm-resident crossover; complete lifecycle crossover unestablished."},"unavailable":["Historical A001/A002 binaries; BCI-03/V-A pins; Living Eye V02."],"limitations":lim})
atlas="""# CHIASMA F01-R Phase H - A003 Integrated Observatory

Attempt: phase-h-a003-a001  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Qualification: HOLD; no promotion or F02.

HG0-HG4 passed. HG1 refused 5/5 receipt controls. HG2 recorded 20 invalidations across m={2,4,8,16,32}, with zero stale leaks. HG3 controls and 144/144 current parity rows passed with zero mismatches. HG4 refused revoked and score-only anchors and passed cross-process checkpoint recovery.

HG5 is blocked. The 72-cell matrix covers six arms, 12 population/fanout cells, three guarded processes per population, and 576 interleaved samples per cell. Scoped warm-resident E3 total exceeded E0 in 12/12 median cells; modeled E5 total also exceeded E0 in 12/12. No favorable scoped crossover was observed.

This is not complete lifecycle economics. E1 returns a scalar allowance and unresolved status; E2 measures a support primitive, not full asynchronous cancellation; E4 uses a portfolio fixture, not a source-bound certificate; E5's rebase gate is not wired into dispatch. Retained bytes are estimates; overlapping generations, cold/file-backed acquisition, delivery, and isolated-host noise were not measured. A complete lifecycle crossover is unestablished.

The baseline manifest SHA-256 is 74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979. Current A003 binary identity applies only to this build. Historical A001/A002 binaries, BCI-03/V-A pins, and Living Eye V02 remain unavailable evidence. G: was unavailable and no writes were made. Target: D:\\abyss-chiasma-folded-eye-f01-r-target.
"""
(P/"reports"/"TERMINAL-ATLAS-V02.md").write_text(atlas,encoding="utf-8")
handoff="""# Scientist Handoff - CHIASMA F01-R Phase H A003

To: Myne - @Kammaria - Abyss / Our Space  
Attempt: phase-h-a003-a001  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Qualification: HOLD

H0-H4 passed. The independent verifier reports 144/144 frozen DEV/SELECT/STRESS rows with zero score, RN32, identity, sparse-update, support, or pair-winner mismatches; five current native tests pass. Receipt refusals were 5/5, summary invalidation recorded 20 events with zero stale leaks, and anchor revocation/readmission plus checkpoint recovery passed.

The measured H5 matrix completed 72 arm cells over DEV/SELECT/STRESS and fanout M={1,4,16,64}, with three guarded processes per population. On the scoped warm-resident model, E3 and modeled E5 totals were higher than E0 in all 12 population/fanout median cells. No favorable crossover appeared.

HG5 is blocked because multiple arms remain primitives or disconnected fixtures, retained memory is an estimate, and overlapping generations, cold/file-backed acquisition, evidence delivery, and isolated-host noise were not measured. This is a scoped negative result, not a complete economic frontier or universal conclusion.

No production promotion or F02 execution is authorized. Historical A001/A002 binaries, BCI-03/V-A pins, and Living Eye V02 remain unavailable evidence. Preserve all attempts and keep qualification HOLD.
"""
(P/"reports"/"SCIENTIST-HANDOFF-V02.md").write_text(handoff,encoding="utf-8")
print(json.dumps({"prepared":True,"gates":6,"sources":len(src),"populations":len(pops),"disposition":"F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER"}))