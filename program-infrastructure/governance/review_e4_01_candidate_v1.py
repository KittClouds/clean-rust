"""Read-only candidate/provenance review and custody registration; no grants."""
import json
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

LAB = Path(r"C:\Users\shuga\.codex\worktrees\e4-0-contract-work\clean-rust\experiments\fas-frozen-observer-bundle-engineering-v01")
OUT = m.HERE / "inbox/20261019/e4-01-candidate-review-v1"
PREFIX = "chief-e4-01-candidate-review-20261019-v1"


def identity(path):
    data = path.read_bytes()
    return {"path": str(path.resolve()), "sha256": m.raw_id(data), "bytes": len(data)}


def main():
    m.require(not OUT.exists(), "create-only review already exists")
    manifest_path = LAB / "audits/e4-01-contract-package-manifest-v01.json"
    manifest = m.strict_json(manifest_path.read_bytes())
    m.require(identity(manifest_path)["sha256"] == "sha256:ee769aa265c93a1e748f3d584c56ec35f1fd04184680c7dd030db73c5526f881", "manifest differs")
    checked = []
    for entry in manifest["artifacts"]:
        found = identity(LAB / entry["path"])
        m.require(found["sha256"] == "sha256:" + entry["sha256"] and found["bytes"] == entry["bytes"], "candidate bytes differ")
        checked.append(found)
    c = m.strict_json((LAB / "contracts/e4-01-engineering-contract-v01.json").read_bytes())
    m.require(sum(p["expected_rows"] for p in c["population"]["partition_schedule"]) == 255872, "row arithmetic")
    m.require(c["resource_contract"]["feature_cache_bytes_per_source"] == 255872 * 2048 * 4, "cache arithmetic")
    findings = [
        {"id": "R01", "scope": "/engineering_gates/bootstrap and /reporting",
         "finding": "Ten source-region scalar minimum-margin decisions are not the same published object as ninety simultaneously adjusted endpoint/full-frame lower bounds. The contract does not uniquely define the latter or the dependence model used to form each regional minimum.",
         "required": "Freeze one exact inferential procedure, its protected claim universe, formulas, resampling and failure behavior. Distinguish inferential region qualification, descriptive endpoints/differences and deterministic engineering winner selection. Explicitly deny an untouched post-selection test or superiority claim from cost ordering. Do not claim a mathematically established finite-sample familywise guarantee from a nominal bootstrap alpha alone."},
        {"id": "R02", "scope": "/engineering_gates/bootstrap/paired_sources, stream_consumption_order, stratification",
         "finding": "Shared sampled quartet indices across sources/both surfaces conflicts with a source-first RNG consumption order and separate lexical/surface-cell resampling. No unique cross-gate joint replicate is defined.",
         "required": "Generate/source-bind shared draws independently of source order and preserve paired surfaces together; specify how task strata, full frames and the joint decision statistic use those draws. Reordering sources must not change their paired sample membership."},
        {"id": "R03", "scope": "/population/freshness",
         "finding": "Quartet IDs contain namespace/partition/seed/counter. Disjoint IDs can therefore certify duplicate semantic instances as fresh. Rendered-text noncollision also does not establish latent disjointness.",
         "required": "Add a canonical semantic/family fingerprint excluding namespace, seed, counter, rendering and source labels. Define which semantic invariances count as one family, preserve intended within-family surface/intervention pairing, require relevant cross-partition/historical family disjointness, and stop prospectively if the finite state space cannot meet the frozen support budget. Do not silently weaken the fresh-semantic claim."},
        {"id": "R04", "scope": "/population/truth_access/TERMINAL versus /execution_stages/E4-01-4",
         "finding": "One clause keeps terminal input bodies closed until predictions are sealed; stage 4 needs those inputs to produce the predictions.",
         "required": "Release terminal inputs only after candidate/code lock and a separate exact input-only grant. Commit ordered original predictions before a distinct label-scoring grant. Labels remain closed until then. Keep support audits behind their own explicit non-model audit scope."},
        {"id": "R05", "scope": "/inheritance_policy/required_new_permissions versus /population/truth_access/DEV",
         "finding": "The permission list mentions FIT/DEV label access although DEV truth is consistently required to remain escrowed.",
         "required": "Remove DEV label access from the allowed grant roster; permit label-free DEV cost measurements only. Do not add a new DEV use."},
        {"id": "R06", "scope": "/engineering_gates/selection/rule versus tie_break_order",
         "finding": "cold_start_seconds participates in the structured tie-break list but is absent from the prose lexicographic selection rule.",
         "required": "Freeze one identical ordering in machine and human contracts, including nonfinite/unavailable measurements and ties; preserve all cost-vector reporting."},
        {"id": "R07", "scope": "audits/e4-01-contract-package-manifest-v01.json:/package_root_algorithm",
         "finding": "The algorithm names a domain-tag placeholder without giving its exact bytes, so the aggregate package root is not reproducible from this manifest alone. Individual file hashes do verify.",
         "required": "Publish the literal domain tag and complete serialization/ordering/newline rules in the versioned manifest and recompute the new package root."},
        {"id": "R08", "scope": "audits/e4-01-preparation-receipt-v01.json:/unlisted_metadata_read_notice",
         "finding": "Not binding e3-fit-v02.json as an input does not establish that the read had no influence on candidate design choices.",
         "required": "Provide a factual choice-dependency account: which head/scaler/regularization/optimizer/schedule choices were influenced, directly or indirectly, by that read; identify allowed sources and new engineering choices. State uncertainty honestly. Preserve the original notice and do not retroactively rewrite the inheritance allowlist."},
    ]
    fit_path = LAB / "contracts/e3-fit-v02.json"
    fit = m.strict_json(fit_path.read_bytes())
    provenance = {"classification": "NONPROTECTED_METADATA_PREPARATION_SCOPE_DEVIATION",
        "document": identity(fit_path), "original_inheritance_allowlist_unchanged": True,
        "retroactive_authorization": False, "new_input_permission": False,
        "chief_access_purpose": "Current program-owner-authorized provenance review only",
        "demonstrated": ["Named file is a historical fit metadata contract", "Historical optimizer is LBFGS; proposed new fit is AdamW",
                         "Candidate regularization equals historical 1e-4, but this equality alone does not establish its causal source"],
        "not_established": ["Absence of all direct or indirect design influence", "An independent forensic proof of every file read during preparation"],
        "disposition": "Preserve disclosed deviation; no evidence from the named document of fresh protected-label access. E4-0 and escrow identities remain unchanged. Require R08 accounting before approving a revised contract; this is not grounds to rerun E4-0 or inspect reserved evidence."}
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "acceptance changed")
    journal = m.follow_metadata()
    exposures = [r for r in journal["records"] if r["type"] == "ExposureOpened" and r["payload"].get("run_id") == m.old.RUN]
    m.require(len(exposures) == 1 and exposures[0]["payload"]["panel_id"] == m.old.PANEL, "E4 exposure history differs")
    OUT.mkdir(parents=True, exist_ok=False)
    report = {"schema": "CHIEF_E4_01_CANDIDATE_REVIEW_V1", "status": "HOLD_FOR_PROSPECTIVE_V02_CORRECTIONS",
        "recorded_utc": datetime.now(timezone.utc).isoformat(), "manifest": identity(manifest_path),
        "declared_package_root": manifest["package_root"], "package_root_independently_recomputed": False,
        "individual_package_files_verified": checked, "row_and_cache_arithmetic": "PASS",
        "findings": findings, "provenance_disposition": provenance,
        "inference_review_sources": [{"title": "Berk et al. 2013, Valid post-selection inference", "url": "https://arxiv.org/abs/1306.1059", "use": "General simultaneous/post-selection distinction; not a proof for this candidate"},
                                     {"title": "Romano and Wolf 2005, Stepwise multiple testing as formalized data snooping", "url": "https://users.ssc.wisc.edu/~behansen/718/RomanoWolf2005.pdf", "use": "Joint resampling/dependence and asymptotic error-control distinction; not adoption of its procedure"}],
        "revised_package_scope": "Prospective contract clarification only; preserve v01, five sources, operation, stated floors, budgets and original scientific histories. If semantic disjointness proves infeasible, return an explicit bounded claim/population proposal before construction, not an improvised repair.",
        "before_reference_access": "Require full actual-entrypoint synthetic scoring, receipt/authorization-schema validation and independent fresh-process replay, including boundary/failure fixtures; no fresh labels used for readiness proof",
        "contract_approved": False, "contract_ledger_sealed": False, "construction_authorized": False,
        "model_or_evaluation_execution_authorized": False, "new_grants_issued": False, "original_e4_0_unchanged": True}
    report_path = OUT / "REVIEW-v1.json"
    with report_path.open("xb") as stream:
        stream.write(m.canonical(report))
    paths = [report_path, Path(__file__), manifest_path, fit_path, *[LAB / e["path"] for e in manifest["artifacts"]]]
    ids = []
    for i, path in enumerate(paths):
        receipt = client.register_file(path, "e4-01-unapproved-candidate-review-evidence", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == identity(path)["sha256"], "review registration changed")
        ids.append(receipt["artifact_id"])
    parent = "sha256:32cfe41ee5c45bdab52dcd4d794ab2f3c6ff4fa0ca2f0c7a5fe6f71b075d7e69"
    seal = client.create_seal(list(dict.fromkeys(ids)), [parent], "chief-kammi", PREFIX + ":review-evidence-seal")
    final = {"status": report["status"], "review_artifact": ids[0], "review_evidence_seal": seal["root"],
             "approved_contract_seal": None, "new_grants_issued": False, "findings": len(findings)}
    with (OUT / "LEDGER-RECEIPT-v1.json").open("xb") as stream:
        stream.write(m.canonical(final))
    print(json.dumps(final, indent=2))


if __name__ == "__main__":
    main()
