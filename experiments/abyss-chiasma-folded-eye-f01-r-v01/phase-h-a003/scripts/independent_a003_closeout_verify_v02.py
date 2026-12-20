import hashlib,json,sys,os
from pathlib import Path
B=Path(sys.argv[1]); P=B/"phase-h-a003"; R=P/"results"
def h(p):
 x=hashlib.sha256()
 with open(p,"rb") as f:
  for b in iter(lambda:f.read(1<<20),b""):x.update(b)
 return x.hexdigest()
def j(p): return json.loads(Path(p).read_text(encoding="utf-8-sig"))
errors=[]
old=B/"results"/"ARTIFACT-SHA256-MANIFEST-V01.json"
if h(old)!="74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979": errors.append("baseline manifest")
v=j(R/"A003-INDEPENDENT-VERIFY-V06.json")
c=j(R/"A003-H1-H4-CONTROLS-V04.json")
e=j(R/"A003-ECONOMIC-FRONTIER-V01.json")
pc=j(R/"A003-POPULATION-CUSTODY-V01.json")
ledger=j(B/"resource"/"RESOURCE-LEDGER-V01.json")
if not all(v.get(k) for k in ["H0_pass","build_pass","controls_pass","all_parity_pass","H4_checkpoint_pass"]):errors.append("H0-H4")
if v.get("HG5_pass") or e.get("complete_lifecycle_economics_pass"):errors.append("HG5 overclaim")
if sum(x["candidate_rows"] for x in v["populations"])!=144 or sum(x["mismatches"] for x in v["populations"])!=0:errors.append("parity")
if pc["rows"]!=144 or pc["mismatches"]!=0:errors.append("population custody")
if not all([c["HG1_pass"],c["HG2_pass"],c["HG3_control_pass"],c["HG4_control_pass"],c["stale_summary_leaks"]==0]):errors.append("controls")
if not v["checkpoint"]["pass"] or h(P/"A003-CHECKPOINT-V03.bin")!=v["checkpoint"]["sha256"] or not j(R/"A003-CHECKPOINT-VERIFY-V03.json").get("roundtrip",False): errors.append("checkpoint")
if e["total_E3_cells"]!=12 or e["favorable_E3_cells"]!=0 or len(e["per_population_fanout_summary"])!=12:errors.append("economics")
for g in ["HG0","HG1","HG2","HG3","HG4"]:
 q=j(R/(g+"-RECEIPT-V01.json"))
 if not q["passed"]:errors.append(g)
q=j(R/"HG5-RECEIPT-V01.json")
if q["passed"] or q["status"]!="BLOCKED_INCOMPLETE_LIFECYCLE_ARM_SCOPE":errors.append("HG5 receipt")
if ledger["remaining_cpu_seconds"]!=round(ledger["cpu_ceiling_seconds"]-ledger["cumulative_cpu_upper_seconds"],3):errors.append("CPU ledger")
if ledger["remaining_wall_seconds"]!=round(ledger["wall_ceiling_seconds"]-ledger["cumulative_wall_upper_seconds"],3):errors.append("wall ledger")
out={"schema":"CHIASMA-F01R-A003-CLOSEOUT-VERIFICATION-V02","pass":not errors,"errors":errors,
 "baseline_manifest_sha256":h(old),"parity_rows":144,"parity_mismatches":0,"HG0_HG4_pass":not any(x in errors for x in ["H0-H4","controls","checkpoint","HG0","HG1","HG2","HG3","HG4"]),
 "HG5":"BLOCKED_INCOMPLETE_LIFECYCLE_ARM_SCOPE","economic_cells":72,"population_fanout_cells":12,
 "remaining_cpu_seconds_before_this_receipt":ledger["remaining_cpu_seconds"],
 "remaining_wall_seconds_before_this_receipt":ledger["remaining_wall_seconds"],"g_drive":"UNAVAILABLE__NO_G_WRITES"}
Path(R/"A003-CLOSEOUT-VERIFICATION-V02.json").write_text(json.dumps(out,indent=2,sort_keys=True)+"\n",encoding="utf-8")
print(json.dumps(out,sort_keys=True))
if errors:sys.exit(2)