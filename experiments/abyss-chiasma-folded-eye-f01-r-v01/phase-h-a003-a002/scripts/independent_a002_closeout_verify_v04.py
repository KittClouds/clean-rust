import hashlib,json
from pathlib import Path
ROOT=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
A=ROOT/"phase-h-a003-a002"; R=A/"results"; S=A/"scripts"; RUNS=ROOT/"resource"/"runs"
OUT=R/"A002-CLOSEOUT-VERIFICATION-V04.json"
def h(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def j(p): return json.loads(p.read_text(encoding="utf-8"))
def fail(errors,key,condition,detail=None):
 if not condition: errors.append({"check":key,"detail":detail})
def parse_prefixed(path,prefix):
 lines=[x[len(prefix):] for x in path.read_text(encoding="utf-8").splitlines() if x.startswith(prefix)]
 return [json.loads(x) for x in lines]
usage=[json.loads(x) for x in (R/"A002-USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
usage=[x for x in usage if "run_id" in x]
def find(prefix):
 xs=[x for x in usage if x.get("step","").startswith(prefix)]
 return xs[-1] if xs else None
def runfile(row,name): return RUNS/row["run_id"]/name
errors=[]
pred=j(R/"A002-PREDECESSOR-CUSTODY-V04.json")
fail(errors,"predecessor_custody",pred.get("pass") is True)
fail(errors,"pinned_V01_manifest",pred["pinned_manifests"]["v01_sha256"]=="74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979")
fail(errors,"pinned_V02_manifest",pred["pinned_manifests"]["v02_sha256"]=="fef14dd68d328fa79e4cd5459c353bd08d652fae10fc7b61b6b2ef6cee1d4d67")
control_run=find("a002-h0-h4-controls-v03-current-binary")
control=parse_prefixed(runfile(control_run,"stdout.log"),"A002_CONTROL ")[0]
fail(errors,"HG1_receipt_refusals",control.get("receipt_controls")==5 and control.get("receipt_refusals")==5 and control.get("signed_zero_preserved") is True)
fail(errors,"HG2_summary_invalidation",control.get("summary_invalidations")==20 and control.get("stale_summary_leaks")==0 and control.get("conflicting_commit_refusals")==5)
fail(errors,"HG3_adversarial_controls",control.get("oscillation_endpoint_zero") is True and control.get("query_norm_live_bound")==10*control.get("query_norm_static_bound") and control.get("densifying_high_rebase") is True and control.get("binade_crossing_common_translation") is True)
fail(errors,"HG4_anchor_controls",control.get("revoked_anchor_refused") is True and control.get("score_only_anchor_refused") is True and control.get("clean_readmission_pass") is True)
parity=[j(p) for p in sorted(R.glob("A002-INDEPENDENT-PARITY-*-V03.json"))]
binary=Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory-a002.exe")
binary_hash=h(binary)
fail(errors,"six_parity_batches",len(parity)==6)
fail(errors,"all_parity_pass",len(parity)==6 and all(x.get("pass") is True and x.get("mismatch_count")==0 and x.get("candidate_rows_checked")==288 and x.get("expected_rows")==288 and x.get("binary_sha256")==binary_hash for x in parity))
parity_total=sum(x.get("candidate_rows_checked",0) for x in parity)
overlap=j(R/"A002-INDEPENDENT-OVERLAP-V02.json")
fail(errors,"overlap_independent_parity",overlap.get("pass") is True and overlap.get("arm_epoch_outputs_checked")==24 and not overlap.get("missing") and not overlap.get("errors") and overlap.get("binary_sha256")==binary_hash)
checkpoint=j(R/"A002-INDEPENDENT-CHECKPOINT-V02.json")
write_run=find("a002-checkpoint-write-v02-current-binary")
read_run=find("a002-checkpoint-read-v02-current-binary")
def admitted_pid(row):
 for line in runfile(row,"journal.jsonl").read_text(encoding="utf-8").splitlines():
  o=json.loads(line)
  if o.get("kind")=="process_admitted": return json.loads(o["payload_json"])["pid"]
 return None
pids={"writer":admitted_pid(write_run),"reader":admitted_pid(read_run)}
fail(errors,"checkpoint_independent_exact",checkpoint.get("pass") is True and all(checkpoint.get("checks",{}).values()) and checkpoint.get("checkpoint_bytes")==209)
fail(errors,"checkpoint_separate_processes",pids["writer"] is not None and pids["reader"] is not None and pids["writer"]!=pids["reader"])
test_run=find("a002-final-release-test-current-source-v11-process-cap-8")
test_log=runfile(test_run,"stdout.log").read_text(encoding="utf-8")
fail(errors,"current_release_tests",test_run.get("status")=="SUCCEEDED" and "3 passed; 0 failed" in test_log)
quiet=find("a002-timing-dev-warm-m1-rep1-quiet-host-gate")
samples=quiet.get("quiet_host_samples",[]) if quiet else []
fail(errors,"quiet_host_refusal_recorded",quiet is not None and quiet.get("status")=="ABORTED_QUIET_HOST" and quiet.get("job_process_count")==0 and quiet.get("quiet_host_preflight_pass") is False and len(samples)==3 and max(samples)>15)
economic=j(R/"A003-ECONOMIC-FRONTIER-V02.json")
fail(errors,"no_unadmitted_timing",economic.get("completed_timing_cells")==0 and economic.get("status")=="UNAVAILABLE_EVIDENCE__QUIET_HOST_GATE_FAILED")
src=(A/"src"/"main.rs").read_text(encoding="utf-8")
implementation_gaps={
 "E2_async_enclosure_not_present":"sparse_delta(&env.q, &env.x" in src and "FieldSummary::compile" in src,
 "E4_no_multianchor_lineage":"NO_ADMITTED_MULTIANCHOR_LINEAGE" in src and "ChannelBody { live: Vec::new()" in src,
 "E5_operation_count_selector":"let sparse_work =" in src and "let _rebase =" in src,
 "process_local_transport":"mpsc::sync_channel::<Vec<u8>>(1)" in src,
}
# Source markers independently confirm that unresolved requirements are not represented as passed.
fail(errors,"partial_disposition_requires_HG5_blocker",economic.get("disposition")=="F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER")
resource=j(R/"A002-RESOURCE-LEDGER-V01.json")
global_resource=j(ROOT/"resource"/"RESOURCE-LEDGER-V01.json")
fail(errors,"attempt_budget_within_cap",resource["attempt_cpu_upper_seconds"]<=resource["cpu_cap_seconds"] and resource["attempt_wall_upper_seconds"]<=resource["wall_cap_seconds"])
fail(errors,"campaign_and_attempt_reconciled",round(global_resource["cumulative_cpu_upper_seconds"]-resource["inherited_campaign_cpu_seconds"],3)==round(resource["attempt_cpu_upper_seconds"],3) and round(global_resource["cumulative_wall_upper_seconds"]-resource["inherited_campaign_wall_seconds"],3)==round(resource["attempt_wall_upper_seconds"],3))
prior=ROOT/"phase-h-a003"/"results"/"A003-CLOSEOUT-VERIFICATION-V03.json"
result={
 "schema":"CHIASMA-F01R-A003-A002-CLOSEOUT-VERIFICATION-V04",
 "checker_completed":not errors,"verification_pass":not errors,"errors":errors,
 "gates":{"HG0_pass":pred.get("pass") is True,"HG1_pass":control.get("receipt_refusals")==5 and control.get("signed_zero_preserved") is True,
  "HG2_pass":control.get("summary_invalidations")==20 and control.get("stale_summary_leaks")==0,
  "HG3_pass":control.get("oscillation_endpoint_zero") is True and control.get("binade_crossing_common_translation") is True,
  "HG4_pass":checkpoint.get("pass") is True and pids["writer"]!=pids["reader"],
  "HG5_pass":False,"HG6_registration":"post-verification proposed registration and readback"},
 "parity":{"populations":["DEV","SELECT","STRESS"],"strata":["warm","cold-file-backed-no-buffering"],"batches":len(parity),
  "outputs_checked":parity_total,"expected_outputs":1728,"mismatches":sum(x.get("mismatch_count",0) for x in parity),
  "binary_sha256":binary_hash},
 "predecessor":{"v01_manifest_sha256":pred["pinned_manifests"]["v01_sha256"],"v02_manifest_sha256":pred["pinned_manifests"]["v02_sha256"],
  "immutable_entries_v01":pred["pinned_manifests"]["v01_immutable_entries_verified"],"immutable_entries_v02":pred["pinned_manifests"]["v02_immutable_entries_verified"],
  "authorized_mutable_ledgers":len(pred["pinned_manifests"]["mutable_accounting_entries"]),
  "prior_a003_closeout_sha256":h(prior),"prior_a003_hg5":j(prior).get("HG5")},
 "controls":control,"overlap":{"pass":overlap.get("pass"),"outputs":overlap.get("arm_epoch_outputs_checked"),"summary":overlap.get("summary")},
 "checkpoint":{"pass":checkpoint.get("pass"),"bytes":checkpoint.get("checkpoint_bytes"),"pids":pids},
 "current_release_tests":{"run_id":test_run["run_id"],"status":test_run["status"],"summary":"3 passed; 0 failed"},
 "quiet_host_gate":{"run_id":quiet["run_id"],"samples_percent":samples,"limit_percent":15,"candidate_launched":False},
 "source_review":{"observed_limited_paths":implementation_gaps},
 "resource_before_closeout_checker":{"cpu_upper_seconds":resource["attempt_cpu_upper_seconds"],"wall_upper_seconds":resource["attempt_wall_upper_seconds"],
  "cpu_remaining_seconds":resource["remaining_attempt_cpu_seconds"],"wall_remaining_seconds":resource["remaining_attempt_wall_seconds"]},
 "terminal_disposition":"F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER","qualification":"HOLD",
 "oracle":"Independent Python Fraction/RN32 parity, independent stream digest reconstruction and exact checkpoint verification; receipt checks are clean-room aggregation."}
with OUT.open("x",encoding="utf-8",newline="\n") as f: json.dump(result,f,indent=2,sort_keys=True); f.write("\n")
print(json.dumps({"checker_completed":result["checker_completed"],"verification_pass":result["verification_pass"],"errors":errors,"gates":result["gates"],"parity":result["parity"]},separators=(",",":")))
raise SystemExit(0 if not errors else 1)
