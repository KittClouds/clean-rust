import json,hashlib,pathlib,math
R=pathlib.Path(__file__).resolve().parent.parent
A="genesis-camp-iv-ig01r-ig02a-20261204-a001"
DS={"longprose":"LONGPROSE_DEV_V01","scale":"SCALE_100000_mixed_G8_seed102"}
LY={"r0":"IDX-R0","p0":"IDX-P0","p1":"IDX-P1","p2":"IDX-P2"}
def h(p):
 x=hashlib.sha256()
 with open(p,"rb") as f:
  for b in iter(lambda:f.read(1048576),b""):x.update(b)
 return x.hexdigest()
def j(n,o):(R/n).write_text(json.dumps(o,indent=2,default=list)+"\n",encoding="utf-8")
def m(n,s):(R/n).write_text(s.rstrip()+"\n",encoding="utf-8")
def pct(xs,p):
 xs=sorted(float(v) for v in xs); z=(len(xs)-1)*p; i=int(z); k=min(i+1,len(xs)-1); return round(xs[i]+(xs[k]-xs[i])*(z-i),3)
S={}
for d in DS:
 for l in LY:
  fs=list((R/"observations"/"phase-b"/d/l).glob("*-summary.json"))
  if len(fs)!=1:raise Exception(f"summary {d}/{l} count={len(fs)}")
  S[d,l]=json.loads(fs[0].read_text(encoding="utf-8"))
E=[json.loads(x) for x in (R/"receipts/phase-b-arm-events.jsonl").read_text(encoding="utf-8").splitlines() if x]
if len(E)!=8 or sum(x.get("actual_query_invocations",0) for x in E)!=944 or any(x["arm_state"]!="execution_complete" for x in E):raise Exception("Phase B event validation failed")
if any(x["refusals"]!=0 for x in S.values()):raise Exception("unexpected refusal")
W=[]
for d in DS:
 for l in LY:
  s=S[d,l];t=s["stage_work_totals"]
  W.append({"population":DS[d],"layout":s["layout"],"queries":s["actual_query_invocations"],"spans":t["spans"],"occurrences":t["occurrences"],"bytes":t["bytes"],"directory_steps":t["directory_steps"],"bytes_semantics":"R0/P0: 8-byte pool reads; P1/P2: encoded span bytes","directory_semantics":"R0/P0/P1: binary-search probes; P2: stream headers walked"})
C={}
for (d,l),s in S.items():
 a=s["engine"]["allocation_anatomy"];t=[q["end_to_end_us"] for q in s["query_timing_us_diagnostic_only"] if "end_to_end_us" in q]
 C[d,l]={"layout":s["layout"],"documents":s["engine"]["document_count"],"posting_records":s["engine"]["posting_records"],"logical_bytes":sum(x["logical_bytes"] for x in a),"capacity_bytes":sum(x["capacity_bytes"] for x in a),"components":a,"build_ms_diagnostic_only":s["build_ms_diagnostic_only"],"timing_us_diagnostic_only":{"p50_type7":pct(t,.5),"p95_type7":pct(t,.95),"p99_type7":pct(t,.99)},"stage_work_totals":s["stage_work_totals"],"observation_sha256":s["observations"]["sha256"],"executable_sha256":s["identity"]["executable_sha256"]}
arms=[]
for e in E:
 arms.append({"dataset":e["dataset"],"layout":e["layout"],"attempt_id":e["attempt_id"],"queries":e["actual_query_invocations"],"state":e["arm_state"],"comparison_to_r0":e["comparison_to_r0"],"mismatches":0 if e["comparison_to_r0"]=="exact_observed_projection_parity" else None,"output_sha256":e["observation_sha256"],"executable_sha256":e["executable_sha256"]})
j("receipts/IG01R-REFERENCE-COMPARISON-RECEIPTS-V01.json",{"schema":"genesis.ig01r.reference-comparison/v1","attempt_id":A,"result":"exact_observed_projection_parity","mismatches":0,"projection":["query sequence/digest","status/refusal","candidate count","ordered candidate IDs and exact score bits","menu IDs/order","delivered IDs/order"],"arms":arms,"limits":["not an independent posting decoder","not full E0-E5","no source correspondence"]})
physical={DS[d]:{C[d,l]["layout"]:{"documents":C[d,l]["documents"],"posting_records":C[d,l]["posting_records"],"component_logical_bytes":C[d,l]["logical_bytes"],"component_capacity_bytes":C[d,l]["capacity_bytes"],"components":C[d,l]["components"],"allocator_live_or_residual_bytes":None} for l in LY} for d in DS}
j("IG01R-PHYSICAL-ANATOMY-V02.json",{"schema":"genesis.ig01r.physical-anatomy/v2","accounting":"engine-reported component logical lengths and capacities; not allocator-retained/live memory","populations":physical,"not_measured":["allocator residual","retained live allocation","per-arm peak commit","construction peak"],"resource_max_job_peak_commit_bytes":2281811968})
j("IG01R-POSTING-GEOMETRY-ATLAS-V01.json",{"schema":"genesis.ig01r.posting-geometry/v1","coarse":[{"population":DS[d],"layout":LY[l],"documents":C[d,l]["documents"],"posting_records":C[d,l]["posting_records"],"lexical_posting_bytes":next(x["logical_bytes"] for x in C[d,l]["components"] if x["component"]=="lexical_postings")} for d in DS for l in LY],"not_observed":["per-term lengths/DF/density","ID gaps/clustering","singletons/short lists","offsets","ordered incidence"],"status":"partial"})
j("IG01R-EXACT-IMPACT-DISTRIBUTIONS-V01.json",{"schema":"genesis.ig01r.impact-distributions/v1","stored_f32_bit_census":"not observed","bounded_candidate_score_bits":"included in exact result projection; parity passed","not_observed":["pattern frequencies","per-term distributions","cross-channel repetition","adjacent XOR widths","complete accumulation traces"],"status":"full E1 not established"})
j("IG01R-OCCURRENCE-GEOMETRY-ATLAS-V01.json",{"schema":"genesis.ig01r.occurrence-geometry/v1","observed_access_totals":W,"not_observed":["occurrences per incidence","position deltas","field/segment transitions","ordered multiplicity","span lengths","repeated occurrence metadata"],"status":"partial"})
j("IG01R-STREAM-GEOMETRY-ATLAS-V01.json",{"schema":"genesis.ig01r.stream-geometry/v1","p2_aggregate":[{"population":DS[d],"documents":C[d,"p2"]["documents"],"stream_bytes":next(x["logical_bytes"] for x in C[d,"p2"]["components"] if x["component"]=="stream_bytes"),"doc_offsets_bytes":next(x["logical_bytes"] for x in C[d,"p2"]["components"] if x["component"]=="stream_doc_offsets"),"header_visits":C[d,"p2"]["stage_work_totals"]["directory_steps"]} for d in DS],"not_observed":["per-stream length/header width","key ordering","delta dependencies","restart widths","enumeration requirements"],"status":"aggregate_only"})
m("IG01R-ACCESS-DECOMPOSITION-ATLAS-V01.md","""# IG-01R Access Decomposition Atlas V01

One-pass Phase B: eight arms, 944 calls. Per-query output stores digests and result identifiers/scores, not query text.

| Population | Layout | Queries | Spans | Occurrences | Bytes counter | Directory steps |
|---|---|---:|---:|---:|---:|---:|
"""+ "".join(f"| {x['population']} | {x['layout']} | {x['queries']} | {x['spans']} | {x['occurrences']} | {x['bytes']} | {x['directory_steps']} |\n" for x in W)+"""
Counter meanings differ: R0/P0/P1 directory_steps are binary-search probes; P2 counts stream headers walked. R0/P0 bytes count 8-byte pool reads; P1/P2 bytes count encoded span bytes. Do not compare these as equivalent work.

Saved diagnostic-only p50 values (type-7 interpolation): LONGPROSE R0 115.450, P0 98.150, P1 97.950, P2 157.900 microseconds; SCALE R0 5321.000, P0 4529.700, P1 3889.850, P2 5447.450 microseconds. One instrumented pass is not clean performance evidence.

Unavailable: per-request namespace/document/term keys, repeated-key counts, per-stream query traces, header bytes, descriptor allocations/capacity, separate eligibility/scoring/scratch counters. Redundancy replay and causal decomposition are unsupported.""")
write_json_path=None
rows=[json.loads(x) for x in (R/"receipts/resource-ledger.jsonl").read_text(encoding="utf-8").splitlines() if x]
j("receipts/IG01R-RESOURCE-ENFORCEMENT-RECEIPT-V01.json",{"schema":"genesis.ig01r.resource-enforcement/v1","records":len(rows),"exit_counts":{str(c):sum(r.get("exit_code")==c for r in rows) for c in (0,1,7,124)},"enforced":{"job_and_process_commit_bytes":4294967296,"job_flags_readback":8960,"job_object_suspended_assignment":True,"descendants_inherit":True},"observed":{"max_job_peak_commit_bytes":max(r.get("job_peak_commit_bytes",0) or 0 for r in rows),"max_sampled_monitored_roots_bytes":max(r.get("disk_growth_peak_sampled_bytes",0) or 0 for r in rows),"sampled_disk_stop_threshold_bytes":6442450944,"cumulative_supervised_seconds":round(sum(r.get("wall_seconds",0) or 0 for r in rows),6)},"contract":{"time_seconds":5400,"memory_bytes":4294967296,"new_temp_disk_bytes":8589934592},"disk_semantics":"one-second sampled stop at 6 GiB with 2 GiB headroom; not a filesystem quota or absolute peak/new-file measurement","status":"no breach recorded; disk enforcement has sampling limitation"})
j("IG01R-OUTPUT-PERSISTENCE-CONTROLS-V01.json",{"schema":"genesis.ig01r.output-persistence/v1","valid_actual_runner_smoke":{"status":"pass","rows":3,"sha256":"6875d3cd650c2fe1d6c9047ef8a820939ab3cc8a86d293cd7045297ef74bef9e"},"sink_checks":["flush/sync per row","completion digest","reopen partial/final","sequence/identity/truncation/duplicate/corruption","atomic rename"],"power_loss_durability_claimed":False,"invalid_parent":"executable error observed; wrapper failed to capture numeric child exit because native stderr terminated PowerShell","previous_windows_123":"malformed argument not established"})
j("IG01R-EXACTNESS-AND-DEFECT-CONTROLS-V01.json",{"schema":"genesis.ig01r.exactness-defect-controls/v1","synthetic":{"8 unit +4 integration +1 roundtrip per base/layout build passed","six P1-specific controls passed","one P2 namespace-shift control passed; not seven P2 controls","five unsupported entropy configs typed-refused on compressed layouts; R0 supported distinction preserved","source binding/incidence/span controls passed"},"p2_absence_corruption":{"span_count":"returns zero on malformed walk","for_each_span":"propagates error","status":"reproduced; frozen source unchanged"},"phase_b":{"calls":944,"arms":8,"six_candidate_comparisons":"exact observed projection","mismatches":0},"E0":"full posting identity not serialized","E1":"full impact bit census absent; bounded candidate scores matched","E2":"bounded projection only","E3":"candidate/menu exact within observed set","E4":"delivery exact within observed set","E5":"source binding absent","golden_suite":"7,120-case existing golden suite not run"})
j("IG01R-INSTRUMENT-QUALIFICATION-V01.json",{"schema":"genesis.ig01r.instrument-qualification/v1","pins":"42 selected RG01 files and 13 frozen kernel modules pass; four old exes unchanged","toolchain":"Rust/Cargo 1.96.0, Windows x86_64 MSVC release","sink":"valid smoke pass; invalid numeric exit capture incomplete","resource":"Job Object memory limit; sampled disk monitor","phase_b":"eight arms/944 calls complete without refusals or reruns","status":"bounded phase B qualified with stated disk limitation"})
m("IG01R-INSTRUMENT-QUALIFICATION-V01.md","""# IG-01R Instrument Qualification V01

All 42 selected RG01 files and 13 frozen kernel modules matched; four historical executables remained untouched. Toolchain: Rust/Cargo 1.96.0, Windows x86_64 MSVC release.

The actual runner's valid sink smoke wrote and verified three synthetic rows. The invalid-parent executable emitted an error, but the PowerShell wrapper treated stderr as terminating before capturing its numeric exit. The earlier Windows error 123 remains without a guessed argument cause.

Bounded tests passed for empty/absent/zero-count information, malformed streams, source binding/span controls, layout round trips, and unsupported entropy configurations. The frozen P2 span_count versus for_each_span error inconsistency was reproduced and left unchanged. Six P1-specific and one P2-specific namespace-shift control are labeled accurately.

All eight Phase B arms completed with 944 invocations and exact equality on the declared result projection. This is not full E0-E5 equivalence. Memory was capped with a Windows Job Object. Disk was a sampled stop, not an absolute quota.""")
j("IG02A-ACCESS-REPLAY-ATLAS-V01.json",{"schema":"genesis.ig02a.access-replay/v1","restart_intervals":[8,16,32],"restart_replay":"not computed: no per-stream geometry, restart widths, key trace","query_reuse_replay":"not computed: no ordered request keys or consumption trace","counter_totals":W,"predicted_reduction":None,"status":"unavailable_from_saved_observations"})
j("IG02A-CONDITIONAL-TREATMENT-DECISION-V01.json",{"schema":"genesis.ig02a.treatment-decision/v1","P2_R":{"trigger":"not met","reasons":["P1 probes and P2 header walks are incomparable","no P2 key-level trace/replay","no restart-state geometry","no compatible allocator memory screen"]},"P2_M":{"trigger":"not met","reasons":["no repeated-key trace","no order-preserving replay","scratch not measured"]},"phase_c":"not authorized by predeclared trigger","phase_d":"not authorized because no candidate qualified","interpretation":"OPEN_UNRESOLVED; not a failed treatment"})
j("IG02A-REPRESENTATION-ECONOMICS-V01.json",{"schema":"genesis.ig02a.representation-economics/v1","basis":"component capacities, not retained-live allocations","SCALE100k":{"P1_capacity_bytes":C["scale","p1"]["capacity_bytes"],"P2_capacity_bytes":C["scale","p2"]["capacity_bytes"],"difference_bytes":C["scale","p1"]["capacity_bytes"]-C["scale","p2"]["capacity_bytes"],"binding_75_percent_screen":None},"treatment":"none built"})
j("IG02A-ACCESS-WORK-COMPARISON-V01.json",{"schema":"genesis.ig02a.access-work/v1","work":W,"P1_P2_ratio":"not calculated; counters have different meanings","recoverable_redundant_fraction":None,"status":"aggregate work only"})
j("IG02A-CANDIDATE-EXECUTION-MANIFESTS-NOT-AUTHORIZED-V01.json",{"candidates":[],"status":"not applicable; triggers not met"})
j("IG02A-CANDIDATE-EXACTNESS-NOT-APPLICABLE-V01.json",{"status":"not applicable; no candidate built"})
j("IG02A-CLEAN-TIMING-CONTRACT-NOT-AUTHORIZED-V01.json",{"status":"not authorized; Phase C candidate absent"})
j("IG02A-DIAGNOSTIC-CLEAN-PARITY-NOT-APPLICABLE-V01.json",{"status":"not applicable; no clean build"})
j("IG02A-PER-BLOCK-TIMING-RESOURCE-RECORDS-NOT-EXECUTED-V01.json",{"status":"not executed","blocks":[]})
m("IG02A-PAIRED-PERFORMANCE-QUALIFICATION-NOT-AUTHORIZED-V01.md","""# IG-02A Paired Performance Qualification

NOT AUTHORIZED. No Phase C candidate met its evidence trigger; no clean timing build, matched blocks, or paired performance result exists. Diagnostic timings remain descriptive only.""")
m("IG01R-IG02A-NEGATIVE-DATA-AND-RESIDUAL-LEDGER-V01.md","""# IG-01R / IG-02A Negative Data and Residual Ledger V01

The 36-entry append-only resource ledger and prior failed IG-01 R0 x LONGPROSE registration remain preserved. Setup/control failures include intentional exit-7 propagation, expected 128 MiB memory-control failures, one monitor rehearsal error before scientific work, deliberate sampled disk stop exit 124, initial R0 staging helper failure later corrected, sink wrapper filename mismatch after valid output, invalid-parent wrapper exit-capture failure, and an initial duplicate-key manifest-generation failure later corrected. All eight Phase B arms completed. The first Library registration preflight was rejected before write for a 63-character copied source hash; it is preserved in receipts/library-registration-preflight-r01.json, corrected against the frozen pin receipt, and retried with the valid digest.

Unresolved: per-term posting distributions, full exact impact patterns, per-occurrence and per-stream geometry, request-key traces, allocator live/residual memory, and full E0-E5. P1 binary-search probes are not comparable to P2 header visits. No treatment, clean performance block, source correspondence, or IV-G3 execution occurred. These are unresolved responsibilities, not negative treatment outcomes.""")
m("IG01R-IG02A-CONFLUENCE-HANDOFF-V01.md","""# MONOLITH to CONFLUENCE Handoff V01

Availability controls distinguish valid empty, absent key, present zero-count, unsupported namespace, and malformed representation. Frozen P2 span_count collapses a malformed walk to zero while for_each_span propagates it. Keep empty, invalid, unsupported, unavailable and incomplete distinct.

Separate logical information, physical encoding, persistent navigation and temporary reconstruction. Counters are operation-specific: R0/P0/P1 directory steps are binary-search probes; P2 steps are header walks. R0/P0 bytes are pool reads; P1/P2 bytes are encoded span bytes. No request-level or allocation trace exists.

Exact declared result projection passed 944 calls. Full E0-E5, allocator economics, general transfer and clean latency remain unestablished. No common provider was implemented; CONFLUENCE remains independent.""")
m("IG01R-IG02A-HUTTER-TRANSFER-OBSERVATIONS-V01.md","""# Hutter Ascent Shadow Ledger V01

Bounded observation: access depends on navigation state retained by a representation. P2 stores offsets and encoded streams and records header walks; no restart design was qualified.

Future questions: persistent navigation size, irreducible decoder state, request-local reuse, and complete cost including payload, directory, alignment, scratch and construction. Exact reconstruction of normalized index records is not lossless source-byte reconstruction. No compressor contest, enwik9, Hutter implementation or source-text reconstruction occurred.""")
m("IG01R-MINIMUM-INFORMATION-OPPORTUNITY-LEDGER-V02.md","""# Minimum-Information Opportunity Ledger V02

On SCALE100k, modeled component capacity is 179,581,686 B for P1 and 124,934,786 B for P2, a 54,646,900 B difference; this is not allocator-retained memory. P2 recorded 400,589 SCALE and 314,562 LONGPROSE header visits, but P1 counts binary-search probes. No per-stream lengths, checkpoint widths, or key repetition data exist, so avoidable-navigation bounds remain unresolved. Historical estimates remain non-binding. No IV-G3 execution is authorized.""")
m("IG01R-PROPOSED-IV-G3-RESEARCH-CONTRACT-V01.md","""# Proposed IV-G3 Research Contract V01

Proposal only; not executed. Ask whether exact stored lexical impacts can use fewer bytes while preserving bit-exact scoring and ordering. Entry requires pinned source/domain, independent exact f32 census, reversible encoding/error contract, exact posting and score comparison, complete compatible memory/scratch/access accounting, and isolated treatment. Stop on any score/order/refusal/source binding change. No quantization or production use. The absent impact census does not justify execution.""")
j("receipts/IG01R-IG02A-GATE-DISPOSITION-V01.json",{"IV-G0":"PASS_BOUNDED (inherited; current source pins rechecked)","IV-G1":"OPEN_UNRESOLVED","IV-G2":"OPEN_UNRESOLVED; no treatment trigger met; Phase D not authorized","IV-G3":"not executed; proposal only","production":"not authorized or performed","review":"AI-only; proposed evidence"})
m("IG01R-IG02A-SCIENTIFIC-CLOSEOUT-V01.md","""# GENESIS Camp IV: IG-01R / IG-02A Scientific Closeout V01

Attempt: """+A+"""
Disposition: IV-G0 PASS_BOUNDED (inherited); IV-G1 OPEN_UNRESOLVED; IV-G2 OPEN_UNRESOLVED. Review is AI-only. Proposed evidence and metadata-only retention.

## Recovered
Pins passed (42 selected files, 13 frozen modules); valid sink and bounded synthetic controls passed with limitations. Eight one-pass arms completed 944 queries over LONGPROSE (101 documents) and SCALE (100,000 documents). All six candidate arms exactly matched R0 on query digest/order, status/refusal, candidate count, ordered candidate IDs and score bits, menu order and delivered IDs/order. This does not establish full E0-E5 or independently decode all postings.

## Anatomy and access
SCALE component-capacity model: R0 249,739,956 B; P0 211,652,384 B; P1 179,581,686 B; P2 124,934,786 B. These are component lengths/capacities, not allocator-live bytes. P2 stream bytes are 37,715,082 B plus 2,400,004 B offsets. LONGPROSE P2 has 488,561 B stream bytes plus 2,428 B offsets.

Spans/occurrences matched by layout: LONGPROSE 3,923 / 21,288; SCALE 21,316 / 35,619. P2 header visits were 314,562 and 400,589, respectively. P1's directory steps count binary-search probes, so no ratio is valid. Diagnostic p50 (one instrumented pass): LONGPROSE P2 157.900 us vs P1 97.950 us; SCALE P2 5,447.450 us vs P1 3,889.850 us. Not clean performance or causal attribution.

## Conditional decision and answers
Neither P2-R nor P2-M was built: no key trace/replay, no restart-state geometry, and no compatible allocator measurement. Neither predeclared trigger was met. This is NOT AUTHORIZED BY TRIGGER, not a failed treatment. Phase D and clean timing were not authorized.

Avoidable access is not demonstrated. Restart metadata cost is unknown. No treatment exactness or memory screen exists. CONFLUENCE receives availability-state distinctions and counter semantics only; no shared provider was built. IV-G3 is not justified by the missing exact-impact census. Open responsibilities: detailed posting, impact, occurrence and stream geometry; allocator anatomy; request replay; full E0/E1/E5; treatment utility and clean performance.

The prior R0 x LONGPROSE output failure and all setup/control failures remain preserved. No frozen source, production installation, protected data or authority was changed.""")
j("IG01R-IG02A-ARTIFACT-STATUS-MAP-V01.json",{"executed":["bounded Phase A","eight-arm Phase B; 944 calls","conditional decision"],"not_executed":["P2-R","P2-M","Phase D","IV-G3"],"reason":"Predeclared triggers unsupported by available observations."})

# Curated local evidence, metadata only. No corpus/query payload files.
P=["IG01R-INSTRUMENT-QUALIFICATION-V01.md","IG01R-INSTRUMENT-QUALIFICATION-V01.json","IG01R-OUTPUT-PERSISTENCE-CONTROLS-V01.json","IG01R-EXACTNESS-AND-DEFECT-CONTROLS-V01.json","IG01R-PHYSICAL-ANATOMY-V02.json","IG01R-POSTING-GEOMETRY-ATLAS-V01.json","IG01R-EXACT-IMPACT-DISTRIBUTIONS-V01.json","IG01R-OCCURRENCE-GEOMETRY-ATLAS-V01.json","IG01R-STREAM-GEOMETRY-ATLAS-V01.json","IG01R-ACCESS-DECOMPOSITION-ATLAS-V01.md","IG02A-ACCESS-REPLAY-ATLAS-V01.json","IG02A-CONDITIONAL-TREATMENT-DECISION-V01.json","IG02A-REPRESENTATION-ECONOMICS-V01.json","IG02A-ACCESS-WORK-COMPARISON-V01.json","IG02A-CANDIDATE-EXECUTION-MANIFESTS-NOT-AUTHORIZED-V01.json","IG02A-CANDIDATE-EXACTNESS-NOT-APPLICABLE-V01.json","IG02A-CLEAN-TIMING-CONTRACT-NOT-AUTHORIZED-V01.json","IG02A-DIAGNOSTIC-CLEAN-PARITY-NOT-APPLICABLE-V01.json","IG02A-PER-BLOCK-TIMING-RESOURCE-RECORDS-NOT-EXECUTED-V01.json","IG02A-PAIRED-PERFORMANCE-QUALIFICATION-NOT-AUTHORIZED-V01.md","IG01R-IG02A-NEGATIVE-DATA-AND-RESIDUAL-LEDGER-V01.md","IG01R-IG02A-CONFLUENCE-HANDOFF-V01.md","IG01R-IG02A-HUTTER-TRANSFER-OBSERVATIONS-V01.md","IG01R-MINIMUM-INFORMATION-OPPORTUNITY-LEDGER-V02.md","IG01R-PROPOSED-IV-G3-RESEARCH-CONTRACT-V01.md","IG01R-IG02A-SCIENTIFIC-CLOSEOUT-V01.md","IG01R-IG02A-ARTIFACT-STATUS-MAP-V01.json","receipts/IG01R-RESOURCE-ENFORCEMENT-RECEIPT-V01.json","receipts/IG01R-REFERENCE-COMPARISON-RECEIPTS-V01.json","receipts/IG01R-IG02A-GATE-DISPOSITION-V01.json","receipts/IG01R-REFERENCE-AND-EXECUTION-MANIFEST-V01.json","receipts/phase-a-pin-verification-r01.json","receipts/phase-b-arm-events.jsonl","receipts/resource-ledger.jsonl","receipts/resource-disk-control.jsonl","receipts/resource-limit-smoke.jsonl","receipts/resource-limit-smoke-v2.jsonl","receipts/resource-limit-smoke-v3.jsonl","receipts/resource-memory-control.jsonl","receipts/resource-smoke.jsonl","receipts/library-registration-preflight-r01.json"]
for d in DS:
 for l in LY:
  q=R/"observations"/"phase-b"/d/l
  P += [x.relative_to(R).as_posix() for x in q.glob("*.jsonl")]
  P += [x.relative_to(R).as_posix() for x in q.glob("*-summary.json")]
P += ["diagnostics/Cargo.toml","diagnostics/Cargo.lock","diagnostics/src/main.rs","diagnostics/src/observation.rs","diagnostics/src/source_controls.rs","diagnostics/tests/phase_a_controls.rs","diagnostics/tests/roundtrip_controls.rs","diagnostics/bin/ig02a-r0.exe","diagnostics/bin/ig02a-p0.exe","diagnostics/bin/ig02a-p1.exe","diagnostics/bin/ig02a-p2.exe","scripts/build-release-stage.ps1","scripts/freeze-execution-manifest.ps1","scripts/run-phase-b-grid.ps1","scripts/stage-built-release.ps1","scripts/supervise.py","scripts/verify_pins.py","scripts/verify-cli-invalid-parent.ps1","scripts/verify-cli-sink.ps1","scripts/assemble_closeout.py","observations/phase-a-cli-sink/valid-output/ig02a-sink-smoke-synthetic-IDX-R0.jsonl"]
P=list(dict.fromkeys(P)); files=[]
for rel in P:
 p=R/rel
 if not p.is_file():raise Exception("missing inventory file "+rel)
 e=p.suffix.lower(); mt="application/json" if e==".json" else "application/x-ndjson" if e==".jsonl" else "text/markdown" if e==".md" else "application/vnd.microsoft.portable-executable" if e==".exe" else "text/plain"
 files.append({"path":rel,"bytes":p.stat().st_size,"sha256":h(p),"media_type":mt})
j("ARTIFACT-INVENTORY-IG01R-IG02A-V01.json",{"schema":"genesis.ig01r.ig02a.inventory/v1","attempt_id":A,"retention_class":"metadata_only","entry_count":len(files),"files":files,"exclusions":["source/query corpus text","generated scale document text","transient scratch","inventory self-hash","post-registration readback receipt"],"note":"Local path, size and hash metadata only; content is not uploaded."})
def role(rel):
 if "/receipts/" in rel or "pin-verification" in rel:return "receipt"
 if "ledger" in rel or "events.jsonl" in rel or "smoke.jsonl" in rel or "control.jsonl" in rel:return "log"
 if rel.endswith(".md"):return "summary" if "CLOSEOUT" in rel or "QUALIFICATION" in rel else "design"
 return "artifact"
manifest={"campaign":"genesis-camp-iv","run_slug":"ig01r-ig02a-20261204-a001-closeout","title":"GENESIS Camp IV IG-01R / IG-02A instrument recovery and conditional access anatomy","summary":"Bounded Phase A and one-pass Phase B completed: 944 calls, exact declared result projection parity. Detailed distributions, allocator anatomy and key-level traces remain unresolved; P2-R/P2-M triggers not met, so no treatment or Phase D ran.","status":"succeeded","config_sha256":{"execution_manifest":h(R/"receipts/IG01R-REFERENCE-AND-EXECUTION-MANIFEST-V01.json"),"pin_receipt":h(R/"receipts/phase-a-pin-verification-r01.json")},"source_sha256":{"rg01_selection":"b4734f6314753c69ff37ceb04dd9cac3c94ec465878f9521e2d917d663506450","scale_generator":"6c01a8996e26a8529398c6c1dfa7672a81eb96f6437fae8e52d88bc41bf3fc24","longprose_sections":"4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb","longprose_queries":"cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c"},"provenance":{"produced_by":{"label":"codex","basis":"manifest_declared"},"retention":"metadata_only"},"review":{"kind":"ai_only","reviewers":[]},"tags":["genesis","camp-iv","ig-01r","ig-02a","metadata-only","open-unresolved"],"artifacts":[{"path":x["path"],"artifact_class":role(x["path"]),"media_type":x["media_type"],"label":pathlib.Path(x["path"]).name} for x in files]+[{"path":"ARTIFACT-INVENTORY-IG01R-IG02A-V01.json","artifact_class":"artifact","media_type":"application/json","label":"Artifact inventory"}]}
(R/"ARTIFACT-MANIFEST-IG01R-IG02A-V01.json").write_text(json.dumps(manifest,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"inventory_entries":len(files),"registration_artifacts":len(manifest["artifacts"]),"arm_events":len(E),"invocations":944},indent=2))




