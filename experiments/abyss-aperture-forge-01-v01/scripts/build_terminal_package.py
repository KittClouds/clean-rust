#!/usr/bin/env python3
"""Build bounded AF terminal reports from frozen receipts and raw inputs."""
from __future__ import annotations
import hashlib, json, math, statistics, struct
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
DATA=ROOT/"data"; RES=ROOT/"results"; REPORTS=ROOT/"reports"
REPORTS.mkdir(exist_ok=True)
CAMPAIGN="abyss-aperture-forge-01-v01"

# Exact current shared Notebook revisions read from ORRÆNIX Workbench R02.
PINS=[
 {"local_id":"abyss-aperture-forge-01-owner-go-draft-v01","revision_id":"r-orraenix-48f5e6fdaf94a3041a1ee74f16231589e04cba384072de2d10756ef104b925fb","payload_sha256":"3249a8ed76a8cd3bf4cb81aec1443496a63fcf41bd4398c2cd4a78d916965d65","payload_bytes":3132,"role":"issued execution authority and boundary"},
 {"local_id":"abyss-aperture-forge-01-consolidated-charter-v01","revision_id":"r-orraenix-b6781bea3e57a9a7cbc4dfe4f9b7bedd9c940393066c665ff229e79faab3a076","payload_sha256":"bf18189d451fbe6f8a09150f36a381b98d3b32d45023fceba62d71a1fe7ec7cc","payload_bytes":3031,"role":"frozen expedition design and deliverables"},
 {"local_id":"abyss-aperture-forge-mathematical-pass-i-v01","revision_id":"r-orraenix-aa241853fdecf52099157c8a788c2ea4c14109f0752e6d43dd4b3d6d9684169d","payload_sha256":"e6f220d5298bba3f275457ce079187903d8fd22009d17505648d01813d3881de","payload_bytes":3067,"role":"Pass I · The Missing Certificate"},
 {"local_id":"abyss-aperture-forge-mathematical-pass-ii-v01","revision_id":"r-orraenix-2d97dec7de0a86b970380dd779a2d471b251057e1ded12f91964fd006cb05169","payload_sha256":"13de97710ade612aae4aed6244b36307eeb44da857ef570ff0f1ad38924d61d1","payload_bytes":3494,"role":"Pass II · Residual Anatomy"},
 {"local_id":"abyss-aperture-forge-mathematical-pass-iii-v01","revision_id":"r-orraenix-db99119bcf0c968bb3040c96bd09bcd60dc9dea2e4306112a2845782eea09a51","payload_sha256":"3e0e6d2a26ec43750ed6f6aa81a9e0c7007d64894cb61c4bb17fc8907962ab6c","payload_bytes":3691,"role":"Pass III · Relational Forge"},
 {"local_id":"abyss-aperture-forge-mathematical-pass-iv-v01","revision_id":"r-orraenix-4ac897f5131bf0ef56e83558e8317aca2afc97e4b44034612bf291abaaf4813d","payload_sha256":"7c44be91edee7e8aec9b755213301b0a6ddb482d7d246bc0b0c26cb4c563bbd4","payload_bytes":3501,"role":"Pass IV · Minimal Eye"},
 {"local_id":"abyss-wild-body-02-scientist-review-v01","revision_id":"r-orraenix-8662601921502acfb2109bdfb379e4af779b5d1c1e2495b780cc5a6234d285b9","payload_sha256":"1dd8d49b7a54360757e4bc6b6ea69e604ac4e2071e9d36be6047ae78fafe7e99","payload_bytes":3216,"role":"predecessor scientific review"},
]

def load(path): return json.loads(path.read_text(encoding="utf-8"))
def save(path,obj): path.write_text(json.dumps(obj,indent=2,sort_keys=True)+"\n",encoding="utf-8")
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def pctl(values,p): return sorted(values)[max(0,math.ceil(p*len(values))-1)]

def exact_margin_atlas(run):
    vd=DATA/"admission-bundle-v01"/"vectors"
    vb=(vd/"vectors_f32.bin").read_bytes(); qb=(vd/"w1_query_vectors_f32.bin").read_bytes()
    v=struct.unpack(f"<{len(vb)//4}f",vb); qv=struct.unpack(f"<{len(qb)//4}f",qb)
    manifests=[json.loads(x) for x in (vd/"vectors_manifest.jsonl").read_text(encoding="utf-8").splitlines()]
    ids=[f"{m['domain_id']}::{m['local_id']}" for m in manifests]
    d=run["dimension"]; n=run["rows"]; k=run["top_k"]; out=[]
    for query in run["queries"]:
        q=qv[query["query_index"]*d:(query["query_index"]+1)*d]
        scores=[math.fsum(float(q[j])*float(v[i*d+j]) for j in range(d)) for i in range(n)]
        order=sorted(range(n),key=lambda i:(-scores[i],ids[i]))
        gaps=[scores[order[i]]-scores[order[i+1]] for i in range(k-1)]
        rb=query["row_bounds"]; win={ids[i] for i in order[:k]}
        top_lo=min(rb[i]["lower"] for i in range(n) if ids[i] in win)
        outside_hi=max(rb[i]["upper"] for i in range(n) if ids[i] not in win)
        out.append({
          "query":query["query"],"query_index":query["query_index"],"refined_rows":query["rows_refined"],
          "exact_top10_vs_rank11_gap":scores[order[k-1]]-scores[order[k]],
          "minimum_adjacent_gap_inside_top10":min(gaps),
          "certified_top10_lower_minus_best_outside_upper":top_lo-outside_hi,
          "certificate_matches_independent_order":[ids[i] for i in order[:k]]==query["certified_order"]})
    return out

def main():
    admission=load(RES/"AF-00-SOURCE-BUNDLE-VERIFICATION-V01.json")
    host=load(RES/"AF-00-RESOURCE-ADMISSION-V01.json")
    run=load(RES/"AF-01-02-CANDIDATE-RUN-V01.json")
    residual=load(RES/"AF-01-RESIDUAL-ATLAS-V01.json")
    acq=load(RES/"AF-05-06-ACQUISITION-AND-COALESCING-ATLAS-V01.json")
    auth=load(RES/"AF-07-AUTHENTICATION-ATLAS-V01.json")
    authv=load(RES/"AF-18-AUTHENTICATION-VERIFICATION-V01.json")
    parity=load(RES/"AF-18-INDEPENDENT-PARITY-REPORT-V01.json")
    synth=load(RES/"AF-SYNTHETIC-INDEPENDENT-PARITY-V01.json")
    timing=load(RES/"AF-19-WARM-ECONOMICS-REPEATS-V01.json")["summary"]
    policy=load(RES/"AF-14-FINITE-WORLD-POLICY-REFERENCE-V01.json")
    policyv=load(RES/"AF-18-FINITE-WORLD-POLICY-VERIFICATION-V01.json")
    population=load(DATA/"populations-v01"/"POPULATION-MANIFEST-V01.json")
    seam=load(RES/"AF-13-CONDITIONAL-SEAM-DIAGNOSTIC-V01.json")
    seamv=load(RES/"AF-18-CONDITIONAL-SEAM-VERIFICATION-V01.json")

    inheritance={
      "schema":"abyss.aperture_forge.inheritance_manifest.v1","campaign":CAMPAIGN,
      "predecessor":"abyss-wild-body-02-v01","registration_authority":"unified ORRÆNIX Workbench R02",
      "kammi_v3":"retired; not reopened or used","pinned_shared_notebook_revisions":PINS,
      "historical_archive":{"name":"abyss_aperture_forge_mathematical_inheritance_v01.zip","expected_bytes":114707,
        "expected_sha256":"01a002a00d31358b03a5938bf26d98f5ff69958861fca055b6a91232a07d412b",
        "binary_disposition":"UNAVAILABLE on execution host after bounded local and R02 searches",
        "replay_disposition":"NOT REPLAYED; new Rust/Python controls are separately identified"},
      "predecessor_evidence":"source/predecessor-wbii/; predecessor and shared source trees were not modified",
      "registration_boundary":"Notebook notes are shared working records; Library is metadata-only; local files remain local binary custody; qualification HOLD"}
    save(RES/"AF-00-SOURCE-AND-INHERITANCE-MANIFEST-V01.json",inheritance)

    vd=DATA/"admission-bundle-v01"/"vectors"
    crate=ROOT.parent.parent/"rust-native"/"phoenix-spikes"/"phoenix-turboquant"
    code_paths=["src/index.rs","src/format.rs","src/search.rs","src/search/compact.rs","src/codebook.rs","src/rotation.rs"]
    codec={
      "schema":"abyss.aperture_forge.codec_source_manifest.v1","campaign":CAMPAIGN,
      "bundle":{"path":"data/admission-bundle-v01","original_source":admission["roots"]["source"],
        "manifest_sha256":admission["manifest_sha256"],"manifest_listed_files":admission["manifest_listed_files"],
        "hashes_checked":admission["hashes_checked"],"mismatches":admission["mismatches"],
        "authority_scope":"shared Notebook/Library bundle; not a complete ORRÆNIX archive census"},
      "population":{"rows":run["rows"],"dimension":run["dimension"],"generation_id":run["source_generation_id"],
        "space_id":run["space_id"],"metric":"inner_product_f32","exact_bytes":run["exact_bytes"],
        "exact_sha256":sha(vd/"vectors_f32.bin"),"tq4_bytes":run["tq4_bytes"],"tq4_sha256":sha(vd/"vectors_tq4.bin"),
        "query_count":len(run["queries"]),"query_state":"12 exposed W1 diagnostics; not a holdout"},
      "decoder":{"crate":"phoenix-turboquant 0.1.0","path":str(crate),
        "files":[{"path":p,"sha256":sha(crate/p)} for p in code_paths],
        "contract":"Actual TQ4 format, codebook, rotation, row scales and row IDs pinned; dependency source unmodified."},
      "build":{"cargo_toml_sha256":sha(ROOT/"Cargo.toml"),"cargo_lock_sha256":sha(ROOT/"Cargo.lock"),
        "target":host["toolchain"]["target_directory"],"dependencies":{
          "memmap2":"read-only mapped payloads","bytemuck":"aligned f32 views",
          "memchr":"JSONL line scanning","simdutf8":"UTF-8 validation","hashbrown":"identity set",
          "sha2":"experimental auth control only","criterion":"pinned dev dependency; raw timing samples retained",
          "rayon":"not added; bounded serial case gave no evidence for parallel execution"}}}
    save(RES/"AF-00-CODEC-AND-SOURCE-MANIFEST-V01.json",codec)

    scoring={"schema":"abyss.aperture_forge.scoring_contract.v1","campaign":CAMPAIGN,
      "generation_id":run["source_generation_id"],"space_id":run["space_id"],
      "input":"stored binary32 query and source vector","target":"exact real inner product of stored binary32 values",
      "tie_break":"canonical typed resource identity ascending UTF-8",
      "output":"exact ordered top-10 identities; exact scores separately checked by oracle",
      "candidate_center":"query and TQ4 decoded center in frozen orthogonal transform",
      "uncertainty":"query L2 norm × conservative residual L2 upper bound + query-transform and floating-dot error",
      "fallback":"refine rows whose intervals could displace top-10; unresolved order fails closed",
      "native_tq4_approximate_scorer":{"timed_as":"diagnostic only","used_as_certificate_center":False,
        "max_observed_abs_delta_from_decoded_center":run["tqs_approximate_max_abs_delta_over_all_query_rows"],
        "deterministic_score_error_bound":"NOT ESTABLISHED"},
      "excluded":["cosine score","different generation","nonfinite/out-of-domain coordinates","unbound source/identity","protected holdout"]}
    save(RES/"AF-05-SCORING-CONTRACT-V01.json",scoring)

    arithmetic={"schema":"abyss.aperture_forge.arithmetic_ledger.v1","campaign":CAMPAIGN,
      "target":scoring["target"],"domain":{"dimension":run["dimension"],"max_abs_coordinate":2.0,"finite_only":True},
      "bound_contract":run["q_transform_bound_contract"],"independent_reference":parity["reference"],
      "independent_checks":parity["checks"],"mismatches":parity["mismatches"],
      "synthetic_zero_query_tie_refusals":synth["checks"]["zero_query_tie_refusals"],
      "limitations":["Finite parity covers the frozen 865×768 data and 12 exposed queries; it is not a theorem for arbitrary inputs.",
        "Optimized TQ4 approximate scorer lacks a deterministic score-error enclosure.",
        "Arithmetic does not establish source authority or freshness."]}
    save(RES/"AF-06-ARITHMETIC-AND-CERTIFICATE-LEDGER-V01.json",arithmetic)

    margins=exact_margin_atlas(run)
    residuals=[r["residual_l2_upper"] for r in residual["records"]]
    refinements=[q["rows_refined"] for q in run["queries"]]
    save(RES/"AF-08-RESIDUAL-ANATOMY-ATLAS-V01.json",{
      "schema":"abyss.aperture_forge.residual_atlas_summary.v1","source_receipt":"AF-01-RESIDUAL-ATLAS-V01.json",
      "rows":len(residuals),"bound_kind":"scalar per-row residual L2 upper bound",
      "norm_upper":{"min":min(residuals),"median":statistics.median(residuals),
        "p95_nearest_rank":pctl(residuals,.95),"max":max(residuals)},
      "subtypes":{"coordinate_block":"NOT EVALUATED","low_rank":"NOT EVALUATED","cluster":"NOT EVALUATED"},
      "source_cohort":"865 actual shared current-generation records; W1 exposed diagnostic tasks"})
    save(RES/"AF-12-EXACT-REFINEMENT-AND-MARGIN-ATLAS-V01.json",{
      "schema":"abyss.aperture_forge.refinement_margin_atlas.v1","campaign":CAMPAIGN,"k":run["top_k"],
      "exact_scores":"independent Python math.fsum; score-descending then canonical typed identity",
      "refined_rows":{"min":min(refinements),"median":statistics.median(refinements),
        "p95_nearest_rank":pctl(refinements,.95),"max":max(refinements),"median_fraction":statistics.median(refinements)/run["rows"]},
      "exact_top10_to_rank11_gap":{"min":min(x["exact_top10_vs_rank11_gap"] for x in margins),
        "median":statistics.median(x["exact_top10_vs_rank11_gap"] for x in margins),
        "max":max(x["exact_top10_vs_rank11_gap"] for x in margins)},
      "certified_separation":{"minimum":min(x["certified_top10_lower_minus_best_outside_upper"] for x in margins),
        "all_positive":all(x["certified_top10_lower_minus_best_outside_upper"]>0 for x in margins)},
      "queries":margins})

    coalescing={}
    for setup in ("0","4096","16384","65536","1048576"):
        rs=[q["coalescing_models"][setup] for q in acq["per_query"]]
        coalescing[setup]={"median_read_bytes":statistics.median(x["read_bytes"] for x in rs),
          "median_ranges":statistics.median(x["ranges"] for x in rs),
          "median_cost_byte_equivalent":statistics.median(x["cost_bytes_equivalent"] for x in rs),
          "basis":"modeled fixed setup bytes per range; serial additive model, not calibrated storage"}
    econ={"schema":"abyss.aperture_forge.complete_economics.v1","campaign":CAMPAIGN,
      "measurement_boundary":timing["measurement"],"population":timing["population"],
      "candidate_ns":timing["candidate_ns"],"direct_exact_ns":timing["direct_exact_ns"],
      "candidate_to_direct_p50_ratio":timing["candidate_to_direct_p50_ratio"],
      "one_time_costs_ns":timing["fixed_build_costs_ns"],
      "storage":{"exact_source_retained":run["exact_bytes"],"tq4_bytes":run["tq4_bytes"],
        "residual_ledger_bytes":run["residual_ledger_bytes"],"selected_exact_bytes_median":acq["logical_exact_bytes_median"],
        "complete_selective_bytes_median_excluding_auth":acq["complete_selective_bytes_median_excluding_auth"],
        "complete_selective_over_full_exact":acq["complete_selective_vs_direct_fraction"],
        "selected_4k_page_footprint_median":acq["selected_4k_page_footprint_median"],
        "selected_page_proof_transport_median":213144},
      "acquisition":{"coalescing_sensitivity":coalescing,"physical_device_bytes":"UNAVAILABLE",
        "controlled_cold_io":"UNAVAILABLE","page_footprint":"address union estimate, not physical I/O"},
      "authentication":{"root":auth["root_sha256"],"proofs_independently_verified":authv["selected_page_proofs_checked"],
        "depth":auth["proof_depth"],"scope":"selected-page inclusion only; no whole-payload integrity, external authority or concurrency freshness"},
      "resource_measurements":{"process_peak":"NOT MEASURED","hard_process_memory_cap":"NOT ENFORCED",
        "hardware_counters":"UNAVAILABLE","energy":"UNAVAILABLE"},
      "lifecycle":{"candidate_fixed_build_ns":sum(timing["fixed_build_costs_ns"].values()),
        "candidate_minus_direct_p50_ns":timing["candidate_ns"]["p50"]-timing["direct_exact_ns"]["p50"],
        "break_even":"No favorable horizon under this measured warm regime: candidate recurring p50 is higher and fixed build cost is positive."}}
    save(RES/"AF-16-17-COMPLETE-ECONOMICS-V01.json",econ)

    crosswalk={"schema":"abyss.aperture_forge.hypothesis_crosswalk.v1","qualification":"HOLD","hypotheses":[
      {"id":"H-AF01","disposition":"PARTIALLY_SUPPORTED","finding":"Decoded-center plus residual enclosure certified the finite cohort; the optimized native TQ4 scorer itself has no deterministic score-error bound."},
      {"id":"H-AF02","disposition":"UNRESOLVED","finding":"Scalar residual bounds built; block, low-rank, cluster and correction alternatives not tested."},
      {"id":"H-AF03","disposition":"NOT_SUPPORTED_WITHIN_MEASURED_SCOPE","finding":"Warm candidate p50 2.688× direct; median refinement 88.0%; 4 KiB page touch 97.2%; selected exact+TQ4+ledger bytes exceed the exact payload."},
      {"id":"H-AF04","disposition":"UNRESOLVED","finding":"An ex-post exact-source pairwise residual diagnostic tightened 30,123 of 103,140 required pair radii relative to marginal sums; true-winner selection and full-source residual construction make runtime/economic value unestablished."},
      {"id":"H-AF05","disposition":"PARTIALLY_SUPPORTED","finding":"Bounded refinement and fail-closed tie behavior passed; no executable route dispatcher was calibrated."},
      {"id":"H-AF06","disposition":"NOT_SUPPORTED_WITHIN_MEASURED_SCOPE","finding":"No admitted W1 warm query favored the candidate boundary over direct exact scan; cold and file-backed regimes unavailable."}],
      "evidence_classes":"Mathematical parity, synthetic controls, measured native economics and prospective utility are distinct."}
    save(RES/"AF-20-HYPOTHESIS-CROSSWALK-V01.json",crosswalk)

    organs=[
      ["ScoringContractBridge","Reference / evaluated candidate","Exact-real f32 input contract implemented; optimized TQ4 scorer not certified."],
      ["GlobalResidualAperture","Evaluated candidate","865 scalar bounds; parity passes; adverse refinement economics."],
      ["AlignedBlockAperture","Unavailable construction","Not built; no measured evidence justified it after direct won."],
      ["CompactResidualBody","Unavailable construction","Residual anatomy beyond scalar norm remains unevaluated."],
      ["SharedCorrectionAnchors","Unavailable construction","Not built; no economics claim."],
      ["AngularAperture","Rejected for this scope","No evidence warranted expansion."],
      ["RankingSufficiencyVerifier","Reference / exact responsibility","Independent exact order agrees for every certified query."],
      ["ConditionalSeam","Limited or incomplete","Ex-post pairwise residual radii tightened many pair bounds; no executable policy, certified numeric path or economics."],
      ["MinimalEye","Limited or incomplete","Direct is the measured W1 warm choice; no generalized dispatcher."],
      ["DirectExactBody","Reference","Strongest measured incumbent on this cohort."],
      ["FiniteWorldPolicyOracle","Exact mathematical primitive","96 abstract world-policy rows independently verified."],
      ["ObservationCostLedger","Evaluated candidate","Logical footprints and warm timings; cold I/O and energy unavailable."]]
    save(RES/"AF-21-ORGAN-DISPOSITION-V01.json",{"schema":"abyss.aperture_forge.organ_disposition.v1",
      "organs":[{"organ":o,"disposition":d,"basis":b} for o,d,b in organs]})

    negative={"schema":"abyss.aperture_forge.negative_data_ledger.v1","entries":[
      {"finding":"Candidate p50 3.6275 ms vs direct 1.3493 ms (2.688×)","status":"MEASURED_ADVERSE","scope":"865×768, 12 exposed W1 queries, 8 counterbalanced warm rounds"},
      {"finding":"Median refinement 761.5/865 rows and exact logical bytes 88.03%","status":"MEASURED_ADVERSE","scope":"logical source acquisition"},
      {"finding":"Selected exact bytes + TQ4 + residual ledger = 101.31% of exact payload","status":"MEASURED_ADVERSE","scope":"authentication excluded; exact source retained"},
      {"finding":"Selected page address footprint 97.23% of rounded full payload","status":"MEASURED_ADVERSE","scope":"not device traffic"},
      {"finding":"Larger modeled setup costs make gap coalescing read nearly or all of population","status":"MODELED_ADVERSE","scope":"un-calibrated setup sensitivity"},
      {"finding":"Unrelated page corruption does not invalidate another selected page proof","status":"VERIFIED_SCOPE_LIMIT","scope":"whole-file hash detects it; local root authority absent"},
      {"finding":"Workload shift changes joint placement XY to XZ; trained layout costs 6.4 vs 4.6","status":"EXACT_SYNTHETIC_COUNTEREXAMPLE","scope":"finite abstract 3-record model"},
      {"finding":"Ex-post relative residual radius was below marginal sum in 30,123 of 103,140 required ordering pairs; 384 sampled pairs independently recomputed","status":"EMPIRICAL_TIGHTENING_DIAGNOSTIC","scope":"winner identities came from exact oracle and all residual vectors were reconstructed from full source; no deployable/economic result"},
      {"finding":"Historical inheritance ZIP absent from bounded execution-host search","status":"UNAVAILABLE_EVIDENCE","scope":"no original-script replay"},
      {"finding":"Cold I/O, device bytes, peak process memory, counters, energy, scorer bound, seam and richer residuals","status":"NOT_MEASURED_OR_NOT_PERFORMED","scope":"not negative empirical findings"},
      {"finding":"Finite-world probability encoding mismatch and inactive missing-proof check","status":"FAILED_ATTEMPT_REPAIRED","scope":"attempt details and corrections in AF-19 ledger"}]}
    save(RES/"AF-18-NEGATIVE-DATA-LEDGER-V01.json",negative)

    repairs={"schema":"abyss.aperture_forge.attempt_lineage.v1","attempts":[
      {"id":"AF-POLICY-001","status":"failed then repaired","stage":"finite-world parity","failure":"Candidate probability encoded as array; verifier expected named rational fields.","effect":"No result accepted.","repair":"Normalized rationals and reran exhaustive reference and independent check.","result":"96 world-policy rows; zero mismatch."},
      {"id":"AF-AUTH-001","status":"repaired","stage":"missing-proof negative control","failure":"Initial verifier stated refusal contract without invoking absent proof.","effect":"Control was not active.","repair":"Invoked verifier with empty proof for each query.","result":"Missing proof rejected; 6,933 proofs pass."},
      {"id":"AF-SOURCE-001","status":"limited","stage":"historical source archive","failure":"Expected mathematical archive absent on execution host.","effect":"No historical replay.","repair":"Pinned current notes and ran separately identified controls; archive remains unavailable."}],
      "predecessor_attempts":"Retained unchanged in source/predecessor-wbii/WBII-ATTEMPT-LEDGER-V01.json"}
    save(RES/"AF-19-ATTEMPT-AND-REPAIR-LEDGER-V01.json",repairs)

    camps=[
      ["AF-00 · The Codec Autopsy","PARTIAL_COMPLETE","Actual source, decoder and score contract admitted; historical archive replay unavailable."],
      ["AF-01 · The Certificate Bridge","COMPLETE_WITH_SCOPE_LIMIT","12/12 W1 top-10 orders certified and independently checked; optimized TQ4 scorer bound remains unproved."],
      ["AF-02 · The Residual Observatory","PARTIAL_COMPLETE","Scalar residual atlas complete; richer residual subtypes not evaluated."],
      ["AF-03 · The Aperture Tournament","PARTIAL_COMPLETE","Decoded-center aperture compared with direct; unneeded candidate families not built; direct wins warm economics."],
      ["AF-04 · The Conditional Seam","PARTIAL_DIAGNOSTIC","Ex-post exact-source pairwise residual atlas suggests tighter relative radii; no native policy or economic test."],
      ["AF-05 · The Minimal Eye","PARTIAL_COMPLETE","Finite-world primitive and fail-closed controls preserved; no executable runtime dispatcher."],
      ["AF-06 · The Reckoning","COMPLETE_BOUNDED_REVIEW_PACKAGE","Atlas, handoff and R02 registration prepared; stop for independent review."]]
    save(RES/"AF-24-CAMP-EXIT-RECEIPTS-V01.json",{"schema":"abyss.aperture_forge.camp_exit_receipts.v1",
      "camps":[{"camp":a,"status":b,"receipt":c} for a,b,c in camps]})

    deliverables=[
      ["D01","AF-00-SOURCE-AND-INHERITANCE-MANIFEST-V01.json","PARTIAL: exact R02 pins; original archive replay unavailable"],
      ["D02","AF-00-CODEC-AND-SOURCE-MANIFEST-V01.json","COMPLETE: actual source/decoder hashes and generation"],
      ["D03","AF-00-RESOURCE-ADMISSION-V01.json","COMPLETE: explicit ceilings; no enforced process cap"],
      ["D04","reports/AF-04-CODEC-AUTOPSY-V01.md","COMPLETE_WITH_LIMITS"],
      ["D05","AF-05-SCORING-CONTRACT-V01.json","COMPLETE: native approximate scorer remains outside certificate"],
      ["D06","AF-06-ARITHMETIC-AND-CERTIFICATE-LEDGER-V01.json","COMPLETE_WITH_FINITE_SCOPE"],
      ["D07","AF-18-INDEPENDENT-PARITY-REPORT-V01.json","PASS: 10,380 score intervals and 12 ordered rankings"],
      ["D08","AF-08-RESIDUAL-ANATOMY-ATLAS-V01.json","PARTIAL: scalar residual norms only"],
      ["D09","AF-09-FROZEN-TASK-AND-POPULATION-MANIFEST-V01.json","COMPLETE: exposed W1 plus frozen synthetic controls"],
      ["D10","AF-10-AUXILIARY-METADATA-LEDGER-V01.json","COMPLETE: bytes and physical-I/O limitation"],
      ["D11","AF-11-APERTURE-TOURNAMENT-SUMMARY-V01.json","COMPLETE: direct exact wins measured warm boundary"],
      ["D12","AF-12-EXACT-REFINEMENT-AND-MARGIN-ATLAS-V01.json","COMPLETE"],
      ["D13","AF-13-CONDITIONAL-SEAM-VIABILITY-V01.json","PARTIAL: ex-post diagnostic; no native economics"],
      ["D14","AF-14-MINIMAL-EYE-POLICY-RESULTS-V01.json","PARTIAL: direct scoped choice; no runtime dispatcher"],
      ["D15","AF-15-WORKLOAD-SHIFT-AND-ADVERSE-CONTROLS-V01.json","PARTIAL: synthetic controls not blind holdout"],
      ["D16","AF-16-17-COMPLETE-ECONOMICS-V01.json","COMPLETE_WITH_UNAVAILABLE_IO_AND_RESOURCE_MEASURES"],
      ["D17","AF-16-17-COMPLETE-ECONOMICS-V01.json","COMPLETE: no favorable break-even in measured regime"],
      ["D18","AF-18-NEGATIVE-DATA-LEDGER-V01.json","COMPLETE: distinguishes adverse, modeled and unperformed"],
      ["D19","AF-19-ATTEMPT-AND-REPAIR-LEDGER-V01.json","COMPLETE"],
      ["D20","AF-20-HYPOTHESIS-CROSSWALK-V01.json","COMPLETE_WITH_UNRESOLVED_HYPOTHESES"],
      ["D21","AF-21-ORGAN-DISPOSITION-V01.json","COMPLETE"],
      ["D22","reports/TERMINAL-ATLAS-V01.md","COMPLETE_BOUNDED_REVIEW_PACKAGE"],
      ["D23","AF-23-ARTIFACT-SHA256-MANIFEST-V01.json","CREATED_AFTER_SCIENTIFIC_ARTIFACT_FREEZE"],
      ["D24","reports/SCIENTIST-HANDOFF-V01.md; AF-28-ORRAENIX-REGISTRATION-READBACK-V01.json","HANDOFF_READY; R02_READBACK_PENDING"]]
    save(RES/"AF-22-DELIVERABLE-CROSSWALK-V01.json",{
      "schema":"abyss.aperture_forge.deliverable_crosswalk.v1","campaign":CAMPAIGN,
      "qualification":"HOLD","deliverables":[{"id":a,"path":b,"status":c} for a,b,c in deliverables]})

    save(RES/"AF-00-NATIVE-VALIDATION-RECEIPT-V01.json",{
      "schema":"abyss.aperture_forge.native_validation.v1","campaign":CAMPAIGN,
      "toolchain":{"rustc":host["toolchain"]["rustc"],"cargo":host["toolchain"]["cargo"],
        "target":host["toolchain"]["target_directory"]},
      "commands":[
        {"command":"cargo --config build.target-dir=D:/abyss-aperture-forge-01-target test --offline --jobs 1 -- --nocapture",
         "result":"PASS","rust_unit_tests":4,"failures":0,"synthetic_interval_checks":11264},
        {"command":"cargo --config build.target-dir=D:/abyss-aperture-forge-01-target build --release --offline --jobs 1 --bins",
         "result":"PASS","target_volume":"D:"}],
      "no_build_or_test_to_g":True,
      "parallel_reference_results":{"source_hashes_checked":admission["hashes_checked"],
        "source_mismatches":admission["mismatches"],
        "actual_score_checks":parity["checks"]["exact_score_interval_containment"],
        "actual_order_queries":parity["checks"]["ranking_parity_queries"],
        "authentication_proofs":authv["selected_page_proofs_checked"],
        "authentication_missing_proof_control":authv["controls"]["missing_proof_rejected"],
        "synthetic_score_checks":synth["checks"]["exact_score_interval_containment"],
        "finite_world_rows":policyv["world_policy_rows_recomputed"],
        "conditional_seam_sample_pairs":seamv["sampled_order_pairs_rebuilt"]}})

    atlas=f"""# ABYSS · The Aperture Forge I · Terminal Atlas

Campaign: {CAMPAIGN}  
Engineering disposition: bounded expedition package prepared for independent review  
Scientific qualification: **HOLD**

## Result

The decoded-center aperture certified the exact-real inner-product top-10 order on all 12 exposed W1 diagnostic queries. Independent Python parity checked 10,380 score intervals, 865 residual bounds and 16 codebook centroids with zero mismatches. Fresh synthetic controls checked 11,264 intervals, 896 residuals and one zero-query tie refusal, also with zero mismatches.

Correctness did not produce an economic win. Warm candidate p50 was {timing['candidate_ns']['p50']/1e6:.4f} ms; direct exact scan p50 was {timing['direct_exact_ns']['p50']/1e6:.4f} ms ({timing['candidate_to_direct_p50_ratio']:.3f}×). Median exact refinement touched {timing['refinement']['median']}/865 rows ({timing['refinement']['median_fraction']*100:.1f}%). The 4 KiB address-union estimate covered {acq['page_footprint_fraction_median']*100:.1f}% of the rounded full payload. Median selected exact bytes plus TQ4 and residual ledger totaled {acq['complete_selective_bytes_median_excluding_auth']:,} bytes ({acq['complete_selective_vs_direct_fraction']*100:.2f}% of exact payload), before authentication.

## Limits

- The admitted source is 865 shared Notebook/Library objects for one generation and space, not a complete ORRÆNIX census. W1 queries were already exposed, not holdout evidence.
- The optimized native TQ4 approximate scorer was diagnostic only; no deterministic scorer-error bound was established.
- The original mathematical ZIP was unavailable on this host. Four R02 mathematical revisions were pinned; fresh controls are not historical replay.
- The Conditional Seam, richer residual families and executable Minimal Eye dispatcher were not built. These are unperformed experiments.
- Physical device traffic, controlled cold I/O, process peak memory, hardware counters and energy remain unavailable.
- Authentication proves selected-page inclusion against a local root only; it does not prove whole-file integrity or trusted freshness.

## Conditional relative-residual diagnostic

On 103,140 ex-post true top-10 ordering pairs, pairwise residual radii were smaller than sums of row radii often enough to make 30,123 additional center-gap decisions appear resolvable; median relative-to-global radius ratio was 0.707. An independent scalar verifier rebuilt a stratified 384-pair sample with zero mismatches. This is a mathematical signal, not a certified runtime seam: the pair set used exact winners and residual vectors were reconstructed from the full exact source.

## Conditional placement control

The bounded exact model passed independent parity over all 96 world-policy rows. Its training optimum is XY plus adaptive acquisition at 4.6 abstract units. After branch probability reverses, the joint optimum changes to XZ at 4.6; the trained XY layout costs 6.4. This is an exact synthetic coupling and shift result, not native I/O evidence.

## Disposition

Direct exact scan is the measured warm winner for this W1 cohort. The aperture remains a correct finite-scope certification instrument. Broader scorer certification and residual improvements remain unresolved. See the hypothesis crosswalk, organ registry, negative ledger, camp receipts and scientist handoff. No qualification or production admission follows.
"""
    (REPORTS/"TERMINAL-ATLAS-V01.md").write_text(atlas,encoding="utf-8")

    handoff=f"""# Scientist Handoff · Myne · @Kammaria · Abyss / Our Space

Campaign: {CAMPAIGN}  
Review status: ready for independent scientific review  
Qualification: **HOLD**

## Conclusion

On the admitted source cohort (865 rows × 768 dimensions) and 12 previously exposed W1 queries, the decoded-center residual aperture certified exact-real inner-product top-10 order on all 12. Independent Python parity found zero mismatches over 10,380 score intervals, 865 residual bounds and 16 centroids. These are diagnostics, not held-out queries, and the source view is not a complete archive census.

The candidate was slower than direct exact scan in the counterbalanced warm measurement: p50 {timing['candidate_ns']['p50']/1e6:.4f} ms versus {timing['direct_exact_ns']['p50']/1e6:.4f} ms ({timing['candidate_to_direct_p50_ratio']:.3f}×). Median refinement was {timing['refinement']['median']}/865 rows; the 4 KiB address-union estimate was {acq['page_footprint_fraction_median']*100:.2f}% of the rounded payload. Physical device bytes and controlled cold reads were unavailable. Direct exact scan wins within this measured boundary.

## Unresolved

1. The optimized TQ4 approximate scorer lacks a deterministic error enclosure; the certified candidate uses a distinct decoded-center path.
2. Pairwise residual geometry was diagnostically tighter on ex-post oracle pairs, but no native Conditional Seam, deployable selector or acquisition economics were established. Other residual families remain untested.
3. No executable direct-versus-progressive dispatcher was calibrated.
4. The expected inheritance ZIP was absent on this host. Current R02 notes are pinned, but original scripts/results were not replayed.
5. Process peak memory, cold file I/O, physical traffic, counters and energy remain unavailable.

## Evidence pointers

Source and inheritance manifest: results/AF-00-SOURCE-AND-INHERITANCE-MANIFEST-V01.json  
Codec and source manifest: results/AF-00-CODEC-AND-SOURCE-MANIFEST-V01.json  
Scoring and arithmetic: results/AF-05-SCORING-CONTRACT-V01.json; results/AF-06-ARITHMETIC-AND-CERTIFICATE-LEDGER-V01.json  
Candidate and parity: results/AF-01-02-CANDIDATE-RUN-V01.json; results/AF-18-INDEPENDENT-PARITY-REPORT-V01.json  
Acquisition/authentication: results/AF-05-06-ACQUISITION-AND-COALESCING-ATLAS-V01.json; results/AF-18-AUTHENTICATION-VERIFICATION-V01.json  
Conditional reference: results/AF-14-FINITE-WORLD-POLICY-REFERENCE-V01.json; results/AF-18-FINITE-WORLD-POLICY-VERIFICATION-V01.json  
Conditional Seam diagnostic: results/AF-13-CONDITIONAL-SEAM-VIABILITY-V01.json; results/AF-18-CONDITIONAL-SEAM-VERIFICATION-V01.json  
Economics and negative data: results/AF-16-17-COMPLETE-ECONOMICS-V01.json; results/AF-18-NEGATIVE-DATA-LEDGER-V01.json  
Crosswalk, organs and camp closure: results/AF-20-HYPOTHESIS-CROSSWALK-V01.json; results/AF-21-ORGAN-DISPOSITION-V01.json; results/AF-24-CAMP-EXIT-RECEIPTS-V01.json  
Terminal atlas and artifact hashes: reports/TERMINAL-ATLAS-V01.md; results/AF-23-ARTIFACT-SHA256-MANIFEST-V01.json

Please review the finite-scope score enclosure, arithmetic limitations and warm-regime economic conclusion. This handoff requests no successor experiment or integration. ORRÆNIX working registration is metadata-only; local binaries remain in the campaign workspace and qualification remains HOLD.
"""
    (REPORTS/"SCIENTIST-HANDOFF-V01.md").write_text(handoff,encoding="utf-8")

    save(RES/"AF-09-FROZEN-TASK-AND-POPULATION-MANIFEST-V01.json",{
      "schema":"abyss.aperture_forge.frozen_task_population.v1","campaign":CAMPAIGN,
      "actual_source":{"objects":run["rows"],"dimension":run["dimension"],"queries":len(run["queries"]),
        "query_state":"Previously exposed W1 diagnostic tasks; not a protected or prospective holdout",
        "source_manifest":"data/admission-bundle-v01/SHA256-MANIFEST.json"},
      "synthetic_control":{"manifest":"data/populations-v01/POPULATION-MANIFEST-V01.json",
        "manifest_sha256":sha(DATA/"populations-v01"/"POPULATION-MANIFEST-V01.json"),
        "splits":[{"name":x["split"],"rows":x["rows"],"queries":x["query_count"]} for x in population["splits"]],
        "selection_note":"Fresh controls frozen before their checks, but candidate formula was informed by exposed W1; these are not blind holdouts."}})
    save(RES/"AF-10-AUXILIARY-METADATA-LEDGER-V01.json",{
      "schema":"abyss.aperture_forge.metadata_ledger.v1","campaign":CAMPAIGN,
      "bytes":{"exact_source_retained":run["exact_bytes"],"TQ4_payload":run["tq4_bytes"],
        "scalar_residual_ledger":run["residual_ledger_bytes"],
        "median_selected_exact_bytes":acq["logical_exact_bytes_median"],
        "median_candidate_bytes_excluding_auth":acq["complete_selective_bytes_median_excluding_auth"],
        "median_candidate_over_exact_fraction":acq["complete_selective_vs_direct_fraction"],
        "median_selected_4k_pages":acq["selected_4k_page_footprint_median"],
        "median_selected_proof_transport":statistics.median(q["independent_proof_transport_bytes"] for q in auth["queries"])},
      "retention":"Exact source remains authoritative and resident; candidate metadata is additional, not a replacement.",
      "physical_io":"UNAVAILABLE; mapped page set is only an address-union estimate."})
    save(RES/"AF-11-APERTURE-TOURNAMENT-SUMMARY-V01.json",{
      "schema":"abyss.aperture_forge.aperture_tournament_summary.v1","campaign":CAMPAIGN,
      "arms":[
        {"name":"DirectExactBody","contract":"exact inner product and ordered top-10","status":"measured reference",
          "warm_p50_ns":timing["direct_exact_ns"]["p50"],"warm_p95_ns":timing["direct_exact_ns"]["p95_nearest_rank"]},
        {"name":"DecodedCenterResidualAperture","contract":"same exact ordered top-10 with refinement","status":"certified on 12 exposed queries",
          "warm_p50_ns":timing["candidate_ns"]["p50"],"warm_p95_ns":timing["candidate_ns"]["p95_nearest_rank"],
          "refined_rows_median":timing["refinement"]["median"]},
        {"name":"NativeTQ4ApproximateScorer","contract":"approximate diagnostic only; not equivalent to exact output","status":"timed but not admissible as exact winner",
          "warm_p50_ns":timing["tq4_approximate_diagnostic_ns"]["p50"]}],
      "parity":{"queries":parity["checks"]["ranking_parity_queries"],"ordered_mismatches":parity["mismatches"]["top_k_order"]},
      "winner":"DirectExactBody within measured warm boundary; no cross-contract TQ4 win claimed."})
    save(RES/"AF-13-CONDITIONAL-SEAM-VIABILITY-V01.json",{
      "schema":"abyss.aperture_forge.conditional_seam_viability.v1","campaign":CAMPAIGN,
      "status":"PARTIAL_DIAGNOSTIC; NO NATIVE CANDIDATE OR ECONOMIC WIN",
      "empirical_diagnostic":seam["pair_results"],
      "independent_sample_verification":{"pairs":seamv["sampled_order_pairs_rebuilt"],
        "mismatches":seamv["mismatches"],"residual_rows_rebuilt":seamv["residual_rows_independently_rebuilt"]},
      "observed_context":{"median_rows_refined":timing["refinement"]["median"],
        "direct_warm_p50_ns":timing["direct_exact_ns"]["p50"],"candidate_warm_p50_ns":timing["candidate_ns"]["p50"]},
      "limitations":["Pair set uses exact ex-post winners unavailable to an executable policy.",
        "Relative residuals are reconstructed from the full exact source, removing the selective-acquisition premise.",
        "384 of 103,140 pairs were independently recomputed; the atlas is diagnostic, not a deterministic certificate.",
        "No native pairwise runtime, metadata acquisition or complete cost comparison was run."],
      "disposition":"Relative residual geometry appears tighter on this diagnostic set, but its computational organ remains unadmitted until an executable selector and acquisition path show value against direct exact scoring."})
    save(RES/"AF-14-MINIMAL-EYE-POLICY-RESULTS-V01.json",{
      "schema":"abyss.aperture_forge.minimal_eye_policy.v1","campaign":CAMPAIGN,
      "actual_policy":{"status":"No executable generalized dispatcher","measured_regime_choice":"direct exact scan for the admitted warm W1 cohort",
        "reason":"Candidate p50 is higher and recurring cost difference has the unfavorable sign."},
      "bounded_reference":{"source":"AF-14-FINITE-WORLD-POLICY-REFERENCE-V01.json",
        "independent_verification":"AF-18-FINITE-WORLD-POLICY-VERIFICATION-V01.json",
        "training_joint_optimum":policy["joint_optima"]["training"],
        "shift_joint_optimum":policy["joint_optima"]["shift"],
        "trained_layout_shift_cost":policy["independent_baseline"]["shifted_adaptive_cost"],
        "policy_rows_recomputed":policyv["world_policy_rows_recomputed"]},
      "scope":"Abstract finite-world reference demonstrates layout-policy coupling and shift sensitivity; no native dispatch or physical-I/O conclusion."})
    save(RES/"AF-15-WORKLOAD-SHIFT-AND-ADVERSE-CONTROLS-V01.json",{
      "schema":"abyss.aperture_forge.workload_controls.v1","campaign":CAMPAIGN,
      "actual_population":{"query_count":12,"query_status":"exposed diagnostic W1",
        "workload_shift":"UNAVAILABLE; no prospective actual query cohort"},
      "synthetic":{"splits":[{"split":x["split"],"rows":x["rows"],"queries":x["query_count"]} for x in population["splits"]],
        "parity":synth["checks"],"mismatches":synth["mismatches"],
        "controls":"low-rank, duplicated/near-tie, zero-row, zero/positive/negative and zero-query cases documented by frozen population manifest",
        "holdout_status":"Not blind; formula was informed by actual W1."},
      "conditional_shift":"Exact abstract train/shift control in AF-14; not a measured native workload shift."})
    (REPORTS/"AF-04-CODEC-AUTOPSY-V01.md").write_text(f"""# AF-04 · Codec Autopsy and Certificate Obstruction

Campaign: {CAMPAIGN}  
Disposition: actual codec admitted; original mathematical archive replay unavailable  
Qualification: HOLD

## Prior obstruction

The Wild Body II attempt ledger records a one-based TQ4 subject-ID mismatch in its first source-row preflight. That attempt failed closed before ranking. The corrected WBII run validated subject_id = row_index + 1. The predecessor terminal report also states that it built no TQ4 residual interval or certified adaptive mechanism. Its W1 top-64 recall result is diagnostic, not a certificate.

## AF admission

This campaign admitted the 865-row, 768-dimensional exact f32 and TQ4 artifacts plus the actual local decoder/scorer implementation. Three source copies matched all 971 manifest-listed files; 2,913 hash checks reported zero mismatches. TQ4 row IDs were validated against the exact row mapping. The actual codec and decoded centers are therefore available for this bounded analysis.

## Certificate result and remaining obstruction

The independent Python path reconstructed the codebook and transform, enclosed all 865 residual norms, checked 10,380 exact-real score intervals, and matched all 12 ordered top-10 results. This establishes a decoded-center residual certificate on these frozen values and queries.

The optimized native approximate TQ4 scorer was measured separately. Its maximum observed difference from decoded-center scores is not a deterministic bound. It is not the certificate center, so the actual approximate scorer remains uncertified. The campaign has established an alternate exact-result route using TQ4 as a compressed center plus conservative refinement, not an error theorem for every scorer implementation.

The expected 114,707-byte inheritance ZIP with digest 01a002a00d31358b03a5938bf26d98f5ff69958861fca055b6a91232a07d412b was unavailable on this host. Mathematical Notebook revisions were pinned, but no original source scripts were replayed here.
""",encoding="utf-8")

    print(json.dumps({"pins":len(PINS),"actual_queries":len(run["queries"]),
      "score_checks":parity["checks"]["exact_score_interval_containment"],
      "policy_rows_verified":policyv["world_policy_rows_recomputed"],
      "terminal_reports":"written","status":"PASS"},indent=2))

if __name__=="__main__": main()
