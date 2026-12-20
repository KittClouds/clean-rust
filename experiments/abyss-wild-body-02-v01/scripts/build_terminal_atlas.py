"""Build the terminal crosswalk, scientific ledgers and handoff from sealed receipts."""
from __future__ import annotations
import hashlib,json,math,pathlib,statistics,struct

ROOT=pathlib.Path(__file__).resolve().parents[1]
DATA=ROOT/"data"/"admission-bundle-v01"
def readj(p):return json.loads(pathlib.Path(p).read_text(encoding="utf-8"))
def jl(p):return [json.loads(x) for x in pathlib.Path(p).read_text(encoding="utf-8").splitlines() if x.strip()]
def sha(p):return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
def dump(p,x):
    p=ROOT/p;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(x,sort_keys=True,indent=2)+"\n",encoding="utf-8");return p

source=readj(ROOT/"source/WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json")
population=readj(ROOT/"data/task-manifests/WBII-PE-D02-POPULATION-AND-WORKLOAD-MANIFEST-V01.json")
frozen=readj(ROOT/"data/task-manifests/WBII-03-W2-TASK-PARTITION-V01.json")
rust=readj(ROOT/"results/WBII-RUST-EXECUTION-V01.json")
parity=readj(ROOT/"results/WBII-INDEPENDENT-PARITY-V01.json")
math_control=readj(ROOT/"results/WBII-JOINT-APERTURE-CONTROL-V01.json")
synthetic=readj(ROOT/"results/WBII-SYNTHETIC-POLICY-RESULTS-V01.json")
samples=readj(ROOT/"results/WBII-NATIVE-RESOURCE-SAMPLES-V01.json")
structure=readj(ROOT/"results/WBII-PE-D05-STRUCTURAL-ANATOMY-ATLAS-V01.json")
objects=jl(DATA/"objects.jsonl");rels=jl(DATA/"relationships.jsonl");byid={o["resource_id"]:o for o in objects}
vector_bytes=(DATA/"vectors/vectors_f32.bin").stat().st_size
vector_dim=768;row_bytes=vector_dim*4;page=4096

def page_ids(rows):
    out=set()
    for row in rows:
        start=row*row_bytes;end=start+row_bytes-1
        out.update(range(start//page,end//page+1))
    return sorted(out)
task_costs=[]
for task,run in zip(frozen["tasks"],rust["cooperative"]):
    rows=sorted(next(i for i,o in enumerate(objects) if o["resource_id"]==c["resource_id"]) for c in task["candidates"])
    pages=page_ids(rows)
    exact_bytes=len(rows)*row_bytes
    task_costs.append({"task_id":task["task_id"],"split":task["split"],"candidate_count":len(rows),"candidate_exact_vector_logical_bytes":exact_bytes,"full_scan_vector_logical_bytes":vector_bytes,"logical_vector_byte_ratio_candidate_to_full":exact_bytes/vector_bytes,"candidate_4k_pages_touched_estimate":len(pages),"full_slab_4k_pages":math.ceil(vector_bytes/page),"candidate_page_offsets":pages,"full_scan_dot_products":len(objects),"candidate_dot_products":len(rows),"graph_resolution_edge_visits":run["structural_edge_visits"],"candidate_witness_relation_ids":[w["relation_ids"] for w in run["candidate_witnesses"]],"graph_resolution_ns_samples":samples["summary"]["task_timing_distributions"][task["task_id"]]["graph_resolution_ns"],"candidate_exact_ns_samples":samples["summary"]["task_timing_distributions"][task["task_id"]]["candidate_exact_ns"],"direct_full_scan_filter_ns_samples":samples["summary"]["task_timing_distributions"][task["task_id"]]["direct_exact_filter_ns"],"winner_id":run["joint_top1"]["resource_id"],"direct_parity":run["parity"]})

exact_gaps=[x["top1_top2_gap_f64"] for x in parity["exact_numerical_query_gaps"]]
tq_recall_f64=[x["tq4_top64_recall_at10"] for x in rust["numerical"]]
tq_recall_f32=[x["first_breath_tq4_top64_recall_at10"] for x in rust["numerical"]]
same_finite_math_ids=sum([x["resource_id"] for x in n["exact_top10"]]==[objects[h["row"]]["resource_id"] for h in n["first_breath_exact_top10"]] for n in rust["numerical"])
tasks_count=len(frozen["tasks"]);scores_cand=sum(x["candidate_count"] for x in task_costs);scores_direct=tasks_count*len(objects)
num_total=parity["parity"]["checks_total"]

# Optional criterion raw estimates are copied into campaign evidence if present.
criterion_path=pathlib.Path("D:/abyss-wild-body-02-target/criterion/exact_f64_scan_865x768/new/estimates.json")
criterion=None
if criterion_path.exists():
    criterion=readj(criterion_path)
    dump("results/WBII-CRITERION-EXACT-SCAN-V01.json",criterion)

historical={"expected_archive":"abyss_wild_body_ii_mathematical_inheritance.zip","expected_bytes":5965,"expected_sha256":"3821d0fe4fbf07abb9a38a7e774d8bec8747fb269efb31d4816ad1106c6f4130","status":"UNAVAILABLE in bounded attachment/Temp/Downloads search","original_pass_ii_source_sha256":"f9820bd527c31cca23bfd81890ef9074d53f1fe35817a276b5d1c6043c59120e","original_pass_ii_results_sha256":"202941c0fed2cc594f6e4eac17265bf47799e0646d4183bab3f5b3794935e523","records_pinned":"R02 mathematical notes were exact-revision pinned; compact result summaries do not bind the original binary source files.","fresh_controls":["Python finite-world Joint Aperture enumeration","native Rust binary64 and First Breath AVX2 comparisons","independent Python binary32 AVX2 lane oracle"],"claim_boundary":"Fresh controls are not a reconstructed historical replay."}
(ROOT/"reports/WBII-PE-D04-HISTORICAL-REPLAY-DISPOSITION-V01.json").write_text(json.dumps(historical,sort_keys=True,indent=2)+"\n",encoding="utf-8")

numeric={"schema":"abyss.wild_body_ii.numerical_aperture.v1","score_contracts":{"math":"binary64 accumulation of exact products of stored binary32 inputs; Python math.fsum independent oracle","finite":"inherited First Breath AVX2 binary32 multiply, 8-lane binary32 accumulation and sequential horizontal sum; independent NumPy binary32 lane implementation","ties":"f64 contract uses canonical resource_id; inherited exact comparator uses one-based subject_id (strict monotonic mapping to zero-based vector row)"},"population":{"rows":len(objects),"dimension":vector_dim,"exact_bytes":vector_bytes,"tq4_bytes":(DATA/"vectors/vectors_tq4.bin").stat().st_size,"tq4_to_f32_size_ratio":(DATA/"vectors/vectors_tq4.bin").stat().st_size/vector_bytes,"generation_id":rust["source_generation_id"],"space_id":rust["space_id"]},"W1_diagnostic":{"queries":len(rust["numerical"]),"query_vectors_previously_exposed":True,"exact_top1_top2_gap_f64":{"min":min(exact_gaps),"median":statistics.median(exact_gaps),"max":max(exact_gaps),"values":exact_gaps},"TQ4_top64_recall_at10_against_f64":{"sum":sum(tq_recall_f64),"out_of":10*len(tq_recall_f64),"per_query":tq_recall_f64},"TQ4_top64_recall_at10_against_First_Breath_f32":{"sum":sum(tq_recall_f32),"out_of":10*len(tq_recall_f32),"per_query":tq_recall_f32},"top10_f64_vs_First_Breath_id_order_equal_queries":same_finite_math_ids,"top10_query_count":len(rust["numerical"]),"fixed_depth64_First_Breath_exact_rerank":"reproduced and independently checked; empirical W1 only"},"adaptive_aperture":{"residual_bound":"not constructed for the admitted PHXTQ001 decoder in this expedition","N4_certified_adaptive":"UNAVAILABLE; approximate TQ4 scores are not treated as deterministic intervals","N5_exact_fallback":"direct exact f64 scan and inherited First Breath exact finite arithmetic both available","certified_claim":"No approximate exact-top-k certificate is claimed."}}
dump("reports/WBII-PE-D08-NUMERICAL-APERTURE-AND-REFINEMENT-ATLAS-V01.json",numeric)

joint={"schema":"abyss.wild_body_ii.joint_certificate_receipt.v1","mathematical_control":math_control,"actual_source":{"frozen_tasks":tasks_count,"all_graph_candidates_definitely_admitted_by_exact_typed_paths":True,"all_candidate_scores_exactly_acquired":True,"compatible_world_uncertainty":"none represented in current admitted source; eligibility scope is an exact frozen typed path, scores are direct exact reads","top1_membership_parity":all(x["parity"] for x in rust["cooperative"]),"ordered_output":"top1 only; no multiwinner order certificate was needed"},"limitations":["Finite control covers three candidates and k=1; it does not replay the missing historical 83,054-world artifact.","No actual source provided correlated hidden-world constraints or interval bounds.","Contradictory/incompatible generations and stale certificates are fail-closed in native input identity checks only; a full uncertainty service was not built."]}
dump("results/WBII-PE-D09-JOINT-CERTIFICATE-VERIFICATION-V01.json",joint)

policy={"schema":"abyss.wild_body_ii.policy_comparison.v1","actual_source":{"tasks":task_costs,"C0_eager_complete":"complete exact whole-cohort scan followed by exact typed-path predicate","C1_structural_direct":"frozen typed-path closure followed by exact candidate scores","C2_numerical_first":"not independently timed as a policy on actual-source tasks; all W1 values are already disclosed","C3_structural_progressive":"not applicable: no unresolved eligibility or validated score intervals","C4_interleaved":"not applicable: actual path scope and exact candidate scores are all directly available","C5_cost_aware":"not admitted on real workload; no genuine W0 traces or acquisition cost calibration"},"synthetic_control":{"task_count":synthetic["task_count"],"splits":synthetic["split_counts"],"global_mismatch_count":synthetic["global_mismatch_count"],"regimes":synthetic["regimes"],"classification":"fresh synthetic control only; modeled unit costs exclude construction, I/O, verification, delivery"},"disposition":"Dynamic selection policies are explored only in synthetic controls. Actual bounded tasks favor exact structural filtering by operation count; complete device/lifecycle economics are unavailable."}
dump("reports/WBII-PE-D10-COOPERATIVE-POLICY-COMPARISON-V01.json",policy)

seam={"schema":"abyss.wild_body_ii.seam_atlas.v1","actual":{"candidate_groups":task_costs,"valid_cross_body_constraint":"Typed graph paths bind candidate identity/revision and define a scoped eligible set; they do not bound numerical score or residuals.","relative_residual_certificate":"UNAVAILABLE; the inherited TQ4 decode/residual vector was not reconstructed here.","shared_uncertainty":"No valid empirical shared numerical latent was established.","statistical_association":"Not promoted to an exact implication; W1 queries and path tasks are exposed diagnostic data.","discovery":"No new relationship type or inferred fact was created; recorded typed edges were enumerated and independently validated."},"finite_mathematics":{"independent_marginal_certificate":"sufficient and necessary only for independent Cartesian endpoint model in tested finite control","correlated_example":"joint feasible-world constraints can certify when independent marginal intervals cannot; fresh two-world counterexample in D09"},"economics":{"relationship_scan":"552 admitted typed relations parsed once; 188 same-split current-revision edges retained in CSR","per_task_path_edge_visits":[x["graph_resolution_edge_visits"] for x in task_costs],"full relational index build time":"included in end-to-end runner, not isolated in this sample","disposition":"Seam has a real candidate-scope primitive but no verified relationship-to-score shortcut or reusable cross-body certificate."}}
dump("reports/WBII-PE-D11-SEAM-MATHEMATICAL-EMPIRICAL-ATLAS-V01.json",seam)

relationship={"schema":"abyss.wild_body_ii.relationship_validity_ledger.v1","input":"admitted supplied typed relationships only","current_same_split_revision_edges":sum(x["same_split_current_edges"] for x in structure["per_split"].values()),"stale_endpoint_revision_relations":structure["census"]["stale_endpoint_revision_relations"],"cross_split_relations":structure["census"]["cross_split_relations"],"multi_candidate_two_hop_groups":structure["multi_candidate_two_hop_groups"],"validity_rule":"both edge endpoint object revisions must match current admitted records; both edge kinds must match frozen ordered path; endpoints remain in same frozen split; exact relation IDs preserved","count_by_split":{s:len(structure["multi_candidate_two_hop_groups"][s]) for s in ("DEV","SELECT","STRESS")},"discoveries":"No new relationship created or inferred. Every accepted witness is an already recorded edge pair.","invalidity_controls":{"stale_revision_edges_filtered":True,"cross_split_edges_filtered":True,"missing_endpoint_edges_filtered":True,"unrelated corruption": "not a graph-evidence concept; source payload hashes checked separately"},"semantic_boundary":"A typed path is authorized candidate composition under this task manifest, not unrestricted connectivity, entailment or a negative result."}
dump("reports/WBII-PE-D12-RELATIONSHIP-DISCOVERY-VALIDITY-LEDGER-V01.json",relationship)

trans=parity["revision_transitions"]
revision={"schema":"abyss.wild_body_ii.revision_survival_atlas.v1","source":{"revision_rows":parity["population"]["revisions"],"payload_changing_transitions":trans["checked_payload_changed"],"available_historical_payload_pairs":trans["available"],"missing_pairs":trans["missing"],"recomputed_common_prefix_mismatches":trans["prefix_mismatches"]},"checks":{"every_available_source_and_target_sha_matches":all(x.get("sha_from_matches") and x.get("sha_to_matches") for x in trans["details"] if x.get("available")),"common_prefix_matches":trans["prefix_mismatches"]==0,"payload_generations":89},"survival":{"record_payload_bytes":"validated for all admitted payload-changing transitions","typed-edge validity":"current object revision endpoints only; no historic task witness replay across the 89 changes","embedding/ranking/certificate survival":"UNAVAILABLE: only current generation exact and TQ4 representations were admitted"},"disposition":"Text identity/source transitions are recoverable; numerical and certificate invalidation rates are not measured."}
dump("reports/WBII-PE-D13-REVISION-SURVIVAL-ATLAS-V01.json",revision)

physical={"schema":"abyss.wild_body_ii.physical_authentication_atlas.v1","input_acquisition":{"bundle_copy_bytes":sum(p.stat().st_size for p in DATA.rglob("*") if p.is_file()),"exact_vector_bytes":vector_bytes,"tq4_bytes":(DATA/"vectors/vectors_tq4.bin").stat().st_size,"relationship_file_bytes":(DATA/"relationships.jsonl").stat().st_size,"full_exact_file_pages_4k_estimate":math.ceil(vector_bytes/page),"task_selective_pages_4k_estimate":{t["task_id"]:t["candidate_4k_pages_touched_estimate"] for t in task_costs},"physical_device_traffic":"not measured; mapping/page-touch estimates only","original_source_layout":"UNAVAILABLE; copied research bundle layout is not the underlying ORRAENIX database layout"},"integrity":{"manifest_files_verified":parity["source_custody"]["manifest_file_count"],"sha_mismatches":parity["source_custody"]["missing_or_mismatched_count"],"external_trusted_root":"UNAVAILABLE; supplied SHA-256 manifest is not signed or externally trusted","selected_record_authentication":"not implemented/retested in WB-II; inherited WB-I Merkle local-mirror controls are scoped predecessor evidence only","whole_payload_integrity":"local copy consistency against supplied manifest checked; authority/current whole-source integrity not established"},"dependencies":{"W0 actual traces":"not accessed","actual locality/read ranges":"UNAVAILABLE","auth dependency reuse":"UNAVAILABLE"},"disposition":"No new selected-authentication claim or physical placement candidate is admitted."}
dump("reports/WBII-PE-D14-PHYSICAL-ACQUISITION-AUTHENTICATION-ATLAS-V01.json",physical)

integrated={"schema":"abyss.wild_body_ii.integrated_comparison.v1","arms":[{"id":"N0/C0","status":"evaluated","contract":"exact complete scan; mathematical f64 and inherited finite f32 reported separately"},{"id":"N1/C1","status":"evaluated on 3 frozen W2 tasks","contract":"exact typed-path candidate set followed by f64 exact ranking; direct full scan parity"},{"id":"N2","status":"evaluated on 12 exposed W1 queries","contract":"PHXTQ001 approximate top-64 candidate acquisition; diagnostic only"},{"id":"N3","status":"evaluated on 12 exposed W1 queries","contract":"fixed top-64 then inherited First Breath AVX2 exact reranking; independent parity"},{"id":"N4","status":"unavailable","reason":"no certified TQ4 residual interval constructed"},{"id":"N5","status":"available exact fallback","contract":"direct exact f64 scan or inherited First Breath f32 exact scan, generation-bound to the admitted bundle"}],"ablation":{"structural_filter":"exact scoring dots fell from 865 per W2 task to 2,2,4 after one shared admitted graph build","TQ4_candidate_body":"candidate recall and exact rerank verified on W1 diagnostics only; no certified refinement","Seam":"no score-side constraint added; exact typed paths only","authentication":"not included due absence of trusted root/source authority"},"contract_warning":"Top-10 full-population W1 diagnostics, top-1 typed-path W2 results, complete score values, typed witnesses, and source lineage are separate output obligations."}
dump("reports/WBII-PE-D15-INTEGRATED-COMPARISON-ABLATION-V01.json",integrated)

econ={"schema":"abyss.wild_body_ii.complete_economic_frontier.v1","units":"separate vectors of operations, bytes, wall/CPU time and sampled memory; no incompatible scalar total","actual_w2":{"tasks":task_costs,"three_task_full_dot_products":scores_direct,"three_task_candidate_dot_products":scores_cand,"dot_product_reduction_fraction":1-scores_cand/scores_direct,"candidate_vector_logical_bytes_total":sum(t["candidate_exact_vector_logical_bytes"] for t in task_costs),"three_full_vector_scans_logical_bytes":3*vector_bytes,"graph_file_bytes_parsed_once":(DATA/"relationships.jsonl").stat().st_size,"graph_edges_raw":len(rels),"graph_edges_retained":rust["eligible_edges"]},"native_run":{"n":samples["summary"]["n"],"warm_process_wall_ns_median":samples["summary"]["process_wall_ns_median"],"warm_process_wall_ns_p90":samples["summary"]["process_wall_ns_p90"],"internal_runner_ns_median":samples["summary"]["runner_compute_ns_median"],"sampled_peak_working_set_bytes":samples["summary"]["sampled_process_peak_working_set_max_bytes"],"exact_scan_criterion":criterion},"storage":{"f32_vector_bytes":vector_bytes,"tq4_bytes":(DATA/"vectors/vectors_tq4.bin").stat().st_size,"source_payload_retention":"exact vectors retained; TQ4 is additional derived representation"},"not_measured":["original source resolver cost","physical storage bytes read or device page misses","controlled cold I/O","construction/migration cost of inherited TQ4 artifact","authentication tree/proof cost in WB-II","upstream graph index build isolated cost","concurrent mutations, update cost and historical generation retention","energy/hardware counters"],"lifetime":{"break_even":"not calculable from admitted workload; no measured actual request rate, mutation rate or full construction/migration cost","candidate admission":"conditional: exact typed path is a useful synthetic bounded task selector when its graph is already available; do not infer production or workload-wide economics"}}
dump("reports/WBII-PE-D16-COMPLETE-ECONOMIC-FRONTIER-V01.json",econ)

negative={"schema":"abyss.wild_body_ii.negative_counterexample_ledger.v1","findings":[{"id":"ND-01","finding":"No qualifying multi-endpoint typed-path group in SELECT","kind":"actual bounded negative topology result","denominator":"221 SELECT records; 48 same-split current edges; zero groups with two endpoints"},{"id":"ND-02","finding":"Two-hop eligible groups occur in only one DEV and two STRESS roots","kind":"actual bounded positive but extremely sparse selectivity","denominator":"188 current same-split edges over 865 records"},{"id":"ND-03","finding":"Exact path closure does not bound numerical scores or residuals","kind":"limitation / no exact seam implication"},{"id":"ND-04","finding":"Historical embedding/task distinction survival cannot be tested","kind":"unavailable evidence","denominator":"89 text payload transitions; current vector generation only"},{"id":"ND-05","finding":"W1 TQ4 64-candidate rerank covered 10/10 f64 and First Breath f32 top-10 on all 12 exposed queries","kind":"diagnostic positive, not held-out qualification","denominator":"12 already exposed queries"},{"id":"ND-06","finding":"Physical I/O, source authentication authority, W0 organic workload and complete lifetime break-even remain unmeasured","kind":"unavailable evidence"},{"id":"ND-07","finding":"No exact residual aperture or certified adaptive top-k mechanism was implemented","kind":"not performed, not a negative scientific result"},{"id":"ND-08","finding":"No historical Python archive replay was possible","kind":"unavailable evidence; fresh controls are separate"},{"id":"ND-09","finding":"Two SQLite sidecars were created by admission-source inspection","kind":"instrumentation anomaly; excluded and left untouched"},{"id":"ND-10","finding":"First TQ4 identity check failed closed due one-based artifact IDs versus zero-based manifest row indices","kind":"engineering attempt failure corrected by full ID-array validation"}]}
dump("reports/WBII-PE-D17-NEGATIVE-RESULT-COUNTEREXAMPLE-LEDGER-V01.json",negative)

attempt=readj(ROOT/"results/WBII-ATTEMPT-LEDGER-V01.json")
attempt["attempts"].append({"attempt_id":"WBII-NATIVE-002","status":"completed_corrected","stage":"native candidate runner and independent AVX2 numerical comparison","failure":"initial TQ4 row check assumed zero-based subject IDs; the native PHXTQ001 artifact uses IDs 1..865","correction":"explicitly validate subject_id=row_index+1, then rerun exact f64 and First Breath f32 contracts with independent Python parity","disposition":"final release run passes; failed first native preflight remains recorded as WBII-NATIVE-001"})
dump("reports/WBII-PE-D18-REPAIR-RESCUE-ATTEMPT-LINEAGE-V01.json",attempt)

hypotheses=[
 {"id":"H-WBII-01","disposition":"PARTIALLY_SUPPORTED","mathematical":"exact typed-path candidate membership is well-defined under frozen edge/revision constraints","synthetic":"not needed for this claim","native":"3 actual-source W2 scopes contain 2,2,4 of 865 candidates and direct filter parity is exact","economics":"dot-count improvement; physical acquisition not measured","limit":"task compositions use exposed W1 queries and one split has no eligible comparison"},
 {"id":"H-WBII-02","disposition":"PARTIALLY_SUPPORTED","mathematical":"exact score margins vary across the exposed query set","synthetic":"Joint Aperture finite intervals tested separately","native":"12 queries: margins span the recorded range; both f64 and First Breath f32 rankings match independent references; TQ4 top64 recall 120/120","economics":"query-specific precision demand not certified because TQ4 intervals are absent","limit":"all W1 query inputs/results were already exposed"},
 {"id":"H-WBII-03","disposition":"PARTIALLY_SUPPORTED","mathematical":"fresh exact finite model shows cooperative observation can dominate fixed strategies under its stated cost vectors","synthetic":"C0-C4, 1,024 tasks, two cost ratios; C5 trained on DEV only; 0 mismatches","native":"actual typed structural filtering greatly reduces dot products on 3 W2 tasks","economics":"full acquisition/lifecycle benefit not established","limit":"no actual unresolved eligibility or adaptive score interval"},
 {"id":"H-WBII-04","disposition":"PARTIALLY_SUPPORTED","mathematical":"independent Cartesian certificate exhaustive parity: 5,832 configurations, 46,656 worlds, zero mismatches; correlated 2-world counterexample","synthetic":"fresh finite control","native":"no admitted correlated score/eligibility coupling found","economics":"relative certificate construction not measured","limit":"not historical replay and no actual source coupling"},
 {"id":"H-WBII-05","disposition":"PARTIALLY_SUPPORTED","mathematical":"89 payload-changing transitions retain exact source identity and recomputed prefix parity","synthetic":"none","native":"all 89 source/target payloads available; 0 common-prefix mismatches","economics":"embedding/ranking/certificate survival across revisions unavailable","limit":"current vector generation only; no historical task replay"},
 {"id":"H-WBII-06","disposition":"UNAVAILABLE_EVIDENCE","mathematical":"none from W1 reconstructed observations","synthetic":"finite policy controls are not actual acquisition logs","native":"typed relation graph is supplied data, not genuine task-activity traces","economics":"no actual reusable acquisition/authentication traffic denominator","limit":"W0 telemetry not accessed by authority boundary"},
 {"id":"H-WBII-07","disposition":"UNAVAILABLE_EVIDENCE","mathematical":"operation reduction alone is insufficient","synthetic":"modeled unit-cost synthetic frontier only","native":"warm end-to-end local runner measured; underlying source I/O, construction and mutation absent","economics":"no complete actual lifetime break-even or favorable integrated regime","limit":"does not establish ORRAENIX or production savings"},
 {"id":"H-WBII-08","disposition":"PARTIALLY_SUPPORTED","mathematical":"exact typed paths form valid bounded candidate scopes; no numerical implication follows","synthetic":"coupled certificate control tests a separate abstract counterexample","native":"three relation-conditioned numerical rankings with independent witness parity","economics":"candidate scoring reuse is observed in operation counts only","limit":"no new relationship inferred, no cross-body residual/seam certificate, and no real workload recurrence"}
]
dump("reports/WBII-PE-D19-HYPOTHESIS-CROSSWALK-V01.json",{"schema":"abyss.wild_body_ii.hypothesis_crosswalk.v1","hypotheses":hypotheses,"terminal_status":"scientific qualification HOLD"})

organs=[
 {"organ":"Exact full-cohort f64 scan","disposition":"Reference","evidence":"Native and independent Python parity; available fallback."},
 {"organ":"First Breath AVX2 exact scorer","disposition":"Reference / evaluated native candidate","evidence":"Inherited local crate, one-based row ID binding, independent finite-f32 Python parity."},
 {"organ":"Typed CSR candidate closure","disposition":"Exact mathematical primitive / evaluated native candidate","evidence":"188 retained current edges; complete closure/witness parity on three frozen W2 tasks."},
 {"organ":"Frozen two-hop task manifest","disposition":"Reference","evidence":"Three pre-score tasks; SELECT unavailable; fixed query IDs were exposed W1."},
 {"organ":"PHXTQ001 approximate top64","disposition":"Limited candidate","evidence":"120/120 diagnostic top10 covered; approximate score is not a certificate."},
 {"organ":"Fixed depth64 First Breath rerank","disposition":"Evaluated native candidate","evidence":"12 exposed W1 controls; independent exact finite f32 parity."},
 {"organ":"Joint Aperture theorem checker","disposition":"Exact mathematical primitive (bounded finite control)","evidence":"5,832 configurations and 46,656 endpoint worlds, zero mismatches."},
 {"organ":"C0-C5 adaptive policy simulator","disposition":"Limited synthetic mechanism","evidence":"1,024 synthetic tasks, 0 mismatches; unit costs omit I/O, setup and verification."},
 {"organ":"Monotone exclusion frontier","disposition":"Exact mathematical primitive (bounded control)","evidence":"Finite interval narrowing checks in D09; no production certificate service."},
 {"organ":"Residual / relative-residual aperture","disposition":"Unavailable construction","evidence":"No admitted TQ4 decoded residual bound was verified."},
 {"organ":"Cross-body score coupling / conditional aperture","disposition":"Unavailable construction","evidence":"Typed path is candidate scope only; no score implication validated."},
 {"organ":"Revision survival ledger","disposition":"Limited/incomplete mechanism","evidence":"Payload lineage verified; old embeddings and task-certificate replay unavailable."},
 {"organ":"Physical acquisition and authentication organ","disposition":"Inherited predecessor reference only","evidence":"WB-I local-mirror controls remain predecessor evidence; no WB-II source-root, proof or device-I/O claim."},
 {"organ":"Integrated exact fallback","disposition":"Reference","evidence":"Direct f64 and inherited finite f32 exact scans available under pinned source/generation contract."}
]
dump("reports/WBII-PE-D20-COMPUTATIONAL-ORGAN-DISPOSITIONS-V01.json",{"schema":"abyss.wild_body_ii.organ_dispositions.v1","organs":organs,"production_admission":False})

camps=[
 {"camp":"WB-II-00 The Living Contract","status":"complete_with_bounded_admission","evidence":["source/WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json","results/WBII-PE-D03-RESOURCE-ADMISSION-V01.json"],"exit":"971 manifest files verified; sidecars excluded; W0/protected scope untouched."},
 {"camp":"WB-II-01 The Structural Anatomy","status":"partial","evidence":["results/WBII-PE-D05-STRUCTURAL-ANATOMY-ATLAS-V01.json","reports/WBII-PE-D12-RELATIONSHIP-DISCOVERY-VALIDITY-LEDGER-V01.json"],"exit":"865 objects, 552 source relations, 188 retained current same-split edges, 3 eligible multi-endpoint path tasks."},
 {"camp":"WB-II-02 The Numerical Eye","status":"partial","evidence":["results/WBII-RUST-EXECUTION-V01.json","results/WBII-INDEPENDENT-PARITY-V01.json","reports/WBII-PE-D08-NUMERICAL-APERTURE-AND-REFINEMENT-ATLAS-V01.json"],"exit":"Two score contracts independently checked; TQ4 diagnostic fixed-depth comparison; no certified residual interval."},
 {"camp":"WB-II-03 The Cooperative Eye","status":"partial","evidence":["results/WBII-PE-D09-JOINT-CERTIFICATE-VERIFICATION-V01.json","reports/WBII-PE-D10-COOPERATIVE-POLICY-COMPARISON-V01.json"],"exit":"Finite mathematical and synthetic policy controls pass; actual-source uncertainty policies are not applicable."},
 {"camp":"WB-II-03S The Seam","status":"partial_unresolved","evidence":["reports/WBII-PE-D11-SEAM-MATHEMATICAL-EMPIRICAL-ATLAS-V01.json"],"exit":"No exact relationship-to-score or shared residual constraint established."},
 {"camp":"WB-II-04 The Mutable Eye","status":"partial","evidence":["reports/WBII-PE-D13-REVISION-SURVIVAL-ATLAS-V01.json"],"exit":"All 89 text payload transitions verified; historical embedding and certificate survival unavailable."},
 {"camp":"WB-II-05 The Physical Eye","status":"unavailable_for_original_source_physics","evidence":["reports/WBII-PE-D14-PHYSICAL-ACQUISITION-AUTHENTICATION-ATLAS-V01.json"],"exit":"Copied bundle file/page estimates only; no original physical layout, trusted root, actual traces or measured device traffic."},
 {"camp":"WB-II-06 The Inhabited Space","status":"partial","evidence":["reports/WBII-PE-D15-INTEGRATED-COMPARISON-ABLATION-V01.json","reports/WBII-PE-D16-COMPLETE-ECONOMIC-FRONTIER-V01.json"],"exit":"Exact structural path filter and numerical comparators composed; lifetime economics and scientific qualification remain unavailable/HOLD."}
]
dump("results/WBII-CAMP-EXIT-RECEIPTS-V01.json",{"schema":"abyss.wild_body_ii.camp_exit_receipts.v1","campaign":"abyss-wild-body-02-v01","camps":camps,"terminal":"Stop for independent scientist review; qualification HOLD."})

crosswalk=[
 ("D01","source/WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json","complete"),("D02","data/task-manifests/WBII-PE-D02-POPULATION-AND-WORKLOAD-MANIFEST-V01.json","complete"),("D03","data/task-manifests/WBII-03-W2-TASK-PARTITION-V01.json","complete; frozen before score access"),("D04","results/WBII-PE-D03-RESOURCE-ADMISSION-V01.json; results/WBII-NATIVE-RESOURCE-SAMPLES-V01.json","complete; sampled, no hard OS cap"),("D05","src/lib.rs; results/WBII-INDEPENDENT-PARITY-V01.json","complete bounded exact reference"),("D06","results/WBII-PE-D05-STRUCTURAL-ANATOMY-ATLAS-V01.json","complete bounded census"),("D07","scripts/independent_reference.py; results/WBII-INDEPENDENT-PARITY-V01.json","complete for both declared score contracts"),("D08","reports/WBII-PE-D08-NUMERICAL-APERTURE-AND-REFINEMENT-ATLAS-V01.json","partial; residual certificate unavailable"),("D09","results/WBII-PE-D09-JOINT-CERTIFICATE-VERIFICATION-V01.json","bounded finite control complete"),("D10","reports/WBII-PE-D10-COOPERATIVE-POLICY-COMPARISON-V01.json","synthetic C0-C5; actual adaptive policies unavailable"),("D11","reports/WBII-PE-D11-SEAM-MATHEMATICAL-EMPIRICAL-ATLAS-V01.json","partial/unresolved"),("D12","reports/WBII-PE-D12-RELATIONSHIP-DISCOVERY-VALIDITY-LEDGER-V01.json","exact supplied-edge validation; no new discovery"),("D13","reports/WBII-PE-D13-REVISION-SURVIVAL-ATLAS-V01.json","payload-level complete; vector survival unavailable"),("D14","reports/WBII-PE-D14-PHYSICAL-ACQUISITION-AUTHENTICATION-ATLAS-V01.json","original physical/authentication evidence unavailable"),("D15","reports/WBII-PE-D15-INTEGRATED-COMPARISON-ABLATION-V01.json","partial integrated comparison"),("D16","reports/WBII-PE-D16-COMPLETE-ECONOMIC-FRONTIER-V01.json","measured bounded frontier; lifetime unavailable"),("D17","reports/WBII-PE-D17-NEGATIVE-RESULT-COUNTEREXAMPLE-LEDGER-V01.json","complete ledger of tested and unavailable results"),("D18","reports/WBII-PE-D18-REPAIR-RESCUE-ATTEMPT-LINEAGE-V01.json","complete known attempt lineage"),("D19","reports/WBII-PE-D19-HYPOTHESIS-CROSSWALK-V01.json","complete disposition, HOLD"),("D20","reports/WBII-PE-D20-COMPUTATIONAL-ORGAN-DISPOSITIONS-V01.json","complete scoped organ dispositions"),("D21","reports/WBII-TERMINAL-ATLAS-V01.md","complete terminal review atlas"),("D22","results/WBII-INDEPENDENT-PARITY-V01.json","75 checks, zero mismatch"),("D23","WBII-ARTIFACT-HASH-MANIFEST-V01.json","created after R02 readback; excludes only itself"),("D24","reports/WBII-SCIENTIST-HANDOFF-V01.md; results/WBII-PE-D24-ORRAENIX-REGISTRATION-READBACK-V01.json","shared Notebook/Library working registration and readback")
]
dump("reports/WBII-PE-D23-DELIVERABLE-CROSSWALK-V01.json",{"schema":"abyss.wild_body_ii.deliverable_crosswalk.v1","deliverables":[{"id":i,"artifact":p,"status":s} for i,p,s in crosswalk]})

atlas=f"""# ABYSS · Wild Body II · The Inhabited Space

**Campaign:** `abyss-wild-body-02-v01`  
**Execution authority:** Owner GO, bounded to the supplied charter  
**Scientific qualification:** **HOLD**  
**Terminal disposition:** bounded expedition stops for independent scientist review

## What was admitted

The frozen input copy contains {len(objects)} current shared Notebook/Library records (DEV {population['split_counts']['DEV']}, SELECT {population['split_counts']['SELECT']}, STRESS {population['split_counts']['STRESS']}), {len(rels)} typed relations, {parity['population']['revisions']} revision rows and one exact/one TQ4 representation for generation `{rust['source_generation_id']}` in space `{rust['space_id']}`. All {parity['source_custody']['manifest_file_count']} manifest-listed files match their supplied lengths and SHA-256 digests; no missing, extra or mismatched copy entries remain.

This is a bounded cross-bound shared dataset, not a complete ORRÆNIX census. W0 telemetry, private/sealed material and the historical mathematical ZIP were not admitted. Inspection of the source SQLite created an unmanifested 32 KiB SHM and empty WAL sidecar. Both were left untouched and excluded from the immutable campaign copy. Cargo built on D:; G: was not used because the earlier host survey found only 245,760 bytes free and it belonged to another campaign.

The exact historical archive (expected 5,965 bytes, SHA-256 `{historical['expected_sha256']}`) was unavailable. R02 revisions are pinned in the source manifest, but the compact math notes do not contain original binary source bindings. The Rust and Python finite controls below are new controls, not historical replay.

## Structural anatomy and cooperative tasks

Of 552 recorded relations, 188 have both endpoints on current revisions in the same frozen split. The independent census finds only three two-hop root/kind-pair groups with at least two distinct endpoints: one DEV group, none in SELECT and two STRESS groups. Their candidate counts are 2, 2 and 4 from a population of 865. They were frozen before reading score data. Every task path, relation ID, endpoint revision and candidate set matched the independent graph reconstruction and native CSR closure.

On those three exact top-1 task contracts, candidate ranking matched a full 865-row score scan followed by the same typed-path filter, with zero mismatches. The task used 8 exact candidate dot products total versus 2,595 for three direct full scans. This is an operation-count result; it excludes original source resolution and does not say device traffic fell by the same ratio. The selected candidate witnesses and IDs are tied to the frozen path manifest.

SELECT has no qualifying multi-endpoint typed group. That is an actual bounded topology result, not a substitute synthetic test. The three query vectors were inherited W1 inputs whose query/task outputs were already exposed; the new path compositions are diagnostic, not unseen-query evaluation.

## Numerical bodies and arithmetic contracts

The runner independently reports (a) binary64 accumulation of stored binary32 products and (b) the inherited First Breath AVX2 binary32 finite-arithmetic contract. Python `math.fsum` matched all full f64 top-10 IDs/scores; a separate NumPy binary32 lane oracle matched all AVX2 top-10 IDs/scores and fixed-depth rerank outputs. The TQ4 file's IDs are one-based and were validated against zero-based vector row `+1`.

For 12 previously exposed W1 queries, the TQ4 top-64 candidate set contained all 10 winners under both score contracts on all 12 queries, and top-64 exact reranking matched the corresponding reference. The f64 top-1/top-2 gaps vary; the full values are in D08. This is diagnostic evidence only. No TQ4 residual interval or certified adaptive mechanism was built. A perfect observed recall on 12 exposed queries is not an exact certificate or prospective qualification.

The fresh Joint Aperture control exhaustively checked 5,832 three-candidate interval/eligibility configurations over 46,656 endpoint worlds with zero necessity/sufficiency mismatches; monotone-frontier checks had zero failures. A correlated two-world example confirms that valid dependence can make the independent marginal certificate sufficient but non-necessary. This bounded fresh control is not a replay of the unavailable historical 83,054-world script.

The fresh synthetic C0-C5 simulator froze 1,024 tasks (512 DEV, 256 SELECT, 256 STRESS) before policy evaluation. Both declared cost ratios had zero membership mismatches; the C5 policy was selected from DEV only. These unit-cost synthetic results do not replace actual workload or acquisition evidence.

## Revision and source survival

All 89 payload-changing revision pairs were available in the admitted copy. Independent SHA and common-prefix recomputation found zero mismatches. This verifies payload lineage only. The vector generation is current-only, so historical embedding, ranking-task and certificate survival across those revisions remain unavailable.

## Economics and limits

The 31-repeat native process screen was warm-cache, with a measured median process wall time of {samples['summary']['process_wall_ns_median']/1e6:.2f} ms and sampled peak working set {samples['summary']['sampled_process_peak_working_set_max_bytes']/1e6:.2f} MB. Per-task graph, candidate and direct scan timing distributions are in D16. The exact vector slab is {vector_bytes:,} bytes and TQ4 is {(DATA/'vectors/vectors_tq4.bin').stat().st_size:,} bytes, while the exact source remains retained. The candidate vector logical-byte and 4 KiB page-touch estimates are available per task.

No physical-device read bytes, controlled cold I/O, original ORRÆNIX layout, trusted authentication root, selected proof, mutation maintenance cost, organic W0 request rate, energy or hardware counters were available. Therefore a lifetime break-even horizon and favorable complete production regime cannot be computed. Snapshot hash checks demonstrate internal consistency against the supplied manifest, not source authority or external authenticity.

## Direct review conclusions

- Typed structural closure can sharply reduce exact score operations for the three frozen bounded tasks when its edge graph is already available.
- We do not have evidence that the supplied paths constrain scores, residuals or eligibility beyond defining the task's explicit candidate set.
- TQ4 candidate retrieval looks promising on exposed W1 diagnostics, but only direct exact scoring currently establishes the requested exact result. The certified adaptive numerical arm remains unavailable.
- Text payload transitions are replayable; numerical/certificate survival is not.
- The physical layout, authentication economics and lifetime frontier remain unresolved. No production or qualification admission follows.

**Stop:** deliver this atlas to independent scientist review. Do not start a successor expedition, production integration, training, Thist integration or other out-of-scope work. Qualification remains **HOLD**.

See `reports/WBII-PE-D23-DELIVERABLE-CROSSWALK-V01.json` and the D01–D24 artifacts for raw evidence, attempt lineage and scoped dispositions.
"""
(ROOT/"reports/WBII-TERMINAL-ATLAS-V01.md").write_text(atlas,encoding="utf-8")

handoff=f"""# Scientist handoff · Myne · @Kammaria · Abyss / Our Space

**Campaign:** `abyss-wild-body-02-v01`  
**Execution:** bounded expedition complete; stop for independent review  
**Qualification:** **HOLD**

## Review question

Please independently review whether the narrow result below supports any later, separately authorized source admission. This handoff requests no new source access or successor work.

## Result and denominator

The admitted source has 865 shared current-generation objects, 552 typed relations and 188 current same-split edges. Independent enumeration found three qualifying multi-endpoint two-hop path groups (one DEV, zero SELECT, two STRESS; 2, 2 and 4 endpoints). Candidate top-1 scores matched an independent full exact scan plus the same path filter on all three tasks, with zero identity, witness, revision or ranking mismatches. The filtered arm computed 8 candidate scores versus 2,595 across three full scans. This compares work on frozen task scopes; it is not an acquisition-device or lifecycle savings claim.

The 12 inherited W1 query vectors/results are already exposed. TQ4 top64 retrieval contained all f64 and First Breath f32 top-10 winners for all 12 diagnostic queries, and independent exact reranking agreed. The independent AVX2 f32 oracle and f64 oracle each matched native results. No certified TQ4 score interval was built.

All 89 payload-changing transitions in the available revision bundle had source and target bytes; SHA/prefix rechecks had zero mismatches. Historical vectors or task certificates do not exist in the admitted copy, so numerical survival remains unavailable. The original mathematical script archive could not be recovered; finite controls are fresh controls only.

## Required limits

- The R02 data bundle is not a complete archive census. W0 telemetry and protected domains were not accessed.
- SELECT has zero qualifying path groups; no synthetic task substitutes for that actual absence.
- W1 is diagnostic, not held out. The new W2 tasks are path compositions over already exposed queries.
- No trusted authentication root, original physical layout, actual device-I/O readings, cold I/O, historical vector generation or complete workload lifetime was admitted.
- Two SQLite sidecars appeared during read-only source inspection. They were excluded from the copy and left untouched. The first TQ4 row join failed closed until the one-based ID mapping was established; all attempts are preserved.

## Evidence pointers

- `reports/WBII-TERMINAL-ATLAS-V01.md`
- `source/WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json`
- `data/task-manifests/WBII-03-W2-TASK-PARTITION-V01.json`
- `results/WBII-RUST-EXECUTION-V01.json` and `results/WBII-INDEPENDENT-PARITY-V01.json`
- `results/WBII-JOINT-APERTURE-CONTROL-V01.json`
- `results/WBII-SYNTHETIC-POLICY-RESULTS-V01.json`
- `reports/WBII-PE-D13-REVISION-SURVIVAL-ATLAS-V01.json`
- `reports/WBII-PE-D16-COMPLETE-ECONOMIC-FRONTIER-V01.json`
- `reports/WBII-PE-D17-NEGATIVE-RESULT-COUNTEREXAMPLE-LEDGER-V01.json`
- `WBII-ARTIFACT-HASH-MANIFEST-V01.json` and `results/WBII-PE-D24-ORRAENIX-REGISTRATION-READBACK-V01.json`

The run is registered as shared working research metadata in ORRÆNIX R02; binary custody remains local. Scientific qualification is still **HOLD**.
"""
(ROOT/"reports/WBII-SCIENTIST-HANDOFF-V01.md").write_text(handoff,encoding="utf-8")

print(json.dumps({"tasks":tasks_count,"scored_candidate_vs_full":f"{scores_cand}/{scores_direct}","parity_checks":num_total,"mismatches":parity["parity"]["mismatches"],"files_written":["reports/WBII-TERMINAL-ATLAS-V01.md","reports/WBII-SCIENTIST-HANDOFF-V01.md"],"criterion_available":criterion is not None},sort_keys=True))
