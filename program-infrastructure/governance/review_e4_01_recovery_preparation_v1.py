"""Verify preparation inventory and preserve consolidated readiness findings."""
import json
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

BASE = m.HERE / "inbox/20261020/e4-01-recovery-preparation-v1"
OUT = m.HERE / "inbox/20261020/e4-01-recovery-review-v1"
PREFIX = "chief-e4-01-recovery-review-20261020-v1"
WS = "frozen-fabrique.e4-0"


def main():
    m.require(not OUT.exists(), "create-only review exists")
    manifest_path = BASE / "PACKAGE-FILE-MANIFEST-v1.json"
    m.require(m.raw_id(manifest_path.read_bytes()) == "sha256:a7b40f60ac796f76c26afeb5ee12396d848fa66afaebca478f8df7d047c8a09d", "manifest changed")
    manifest = m.strict_json(manifest_path.read_bytes())
    members = []
    for entry in manifest["files"]:
        rel = Path(entry["path"])
        m.require(not rel.is_absolute() and len(rel.parts) == 1, "unsafe member")
        path = BASE / rel
        data = path.read_bytes()
        m.require(len(data) == entry["bytes"] and m.raw_id(data) == "sha256:" + entry["sha256"], "member mismatch")
        members.append(path)
    m.require({p.name for p in BASE.iterdir() if p.is_file()} == {p.name for p in members} | {manifest_path.name}, "undeclared package member")
    sources = m.strict_json((BASE / "SOURCE-ACCESS-MANIFEST-v1.json").read_bytes())
    checked = []
    for entry in [*sources["owner_authority"].values(), *sources["historical_contract_and_review"], *sources["source_and_asset_identities"]]:
        if "path" not in entry:
            continue
        path = Path(entry["path"])
        m.require(path.suffix.lower() in {".md", ".json", ".py", ".rs"}, "unexpected preparation source type")
        data = path.read_bytes()
        m.require(len(data) == entry["bytes"] and m.raw_id(data) == "sha256:" + entry["sha256"], "source identity differs: " + str(path))
        checked.append({"path": str(path), "sha256": m.raw_id(data), "bytes": len(data)})
    # This is an inherited contract, not a dataset, reference or prediction file.
    semantic_entry = next(e for e in sources["historical_contract_and_review"] if e.get("role") == "E4-01-v02-semantic-freshness-contract")
    semantic = m.strict_json(Path(semantic_entry["path"]).read_bytes())
    m.require(semantic["capacity"]["frame_rows_per_surface"] == 2000, "frozen frame support changed")
    doc = (BASE / "E4-01-COORDINATED-RECOVERY-PREPARATION-v1.md").read_text(encoding="utf-8")
    m.require("at least 2,000 families per surface" in doc, "review finding anchor differs")
    review = {
        "schema": "CHIEF_E4_01_CONSOLIDATED_RECOVERY_PREPARATION_REVIEW_V1",
        "status": "PREPARATION_RECEIVED_HOLD_EXECUTABLE_CAPACITY_SCOPE",
        "package_manifest": m.raw_id(manifest_path.read_bytes()),
        "package_inventory_and_hashes": "PASS; complete three-file preparation package, not executable dependency closure",
        "verified_source_identity_count": len(checked), "verified_sources": checked,
        "owner_decisions_carried": {"lexical_stratum": "split-derived", "claims": "engineering selection; descriptive comparisons", "v02": "FAIL_SEMANTIC_CAPACITY_UNDER_PINNED_CONSTRUCTOR"},
        "accepted_preparation": ["Existing source inventory and actual source gaps identified", "Historical disjointness and exact usable capacity remain explicitly unknown", "R08 disclosure preserved", "Five sources, engineering floors and protected evidence boundaries retained", "Storage example arithmetic and eligibility-dependent optimizer update effects disclosed"],
        "consolidated_findings": [
            {"id": "RP01", "source": "Recovery preparation section 8 vs semantic contract /capacity/frame_rows_per_surface", "finding": "Preparation says at least 2000 IN_DOMAIN families per surface. Frozen semantic contract requires 2000 rows per surface. These are different units.", "required": "Carry the 2000-row minimum exactly, or obtain a separately justified prospective change. Compute eligible rows using the bound frame eligibility; never infer counts from total families alone."},
            {"id": "RP02", "source": "Preparation sections 7.1-7.3 and SOURCE-ACCESS-MANIFEST unverified_or_missing_closure", "finding": "The capacity/history procedure is a design outline. No executable enumerator/comparator identity, complete dependency closure, closed historical inventory, exact source-field scope, create-only outputs or independently checked implementation exists in this package.", "required": "Prepare one exact source-bound model-free execution/access proposal with all historical authorities or sealed-recipe coverage proofs, explicit trusted executor and nonadaptive aggregate-only outputs. Chief reviews before issuing any run permission. Unknown overlap remains unknown."},
            {"id": "RP03", "source": "Preparation sections 7.1 and 7.3", "finding": "Enumeration prohibits rendering/materialization, while combined certificate asks for rendered-input collision counts. The permitted operation providing those counts and its frozen renderer/template access are not yet specified.", "required": "Separate symbolic semantic capacity from any permitted transient render-collision audit; define which stage may render bytes, exact source/template roles and output limits before invocation. No experimental rows from a capacity grant."},
            {"id": "RP04", "source": "Preparation sections 9-10", "finding": "Common-family RNG/strata semantics, simulation grid and acceptance criteria remain open. This is honestly marked pending, but no statistical certification or simulation execution follows from this preparation.", "required": "Freeze exact common family weights, eligibility, runtime/RNG ordering and invalid-draw policy; prospectively choose simulation scenarios and acceptance criteria, then obtain independently reviewed synthetic execution scope. No count or recipe selected until support and precision are established."},
        ],
        "privacy_note": "Plain small-domain digests do not conceal semantic signatures. A correctly secret-keyed HMAC is not made invertible by domain size alone; confidentiality still depends on key custody and preventing enumeration/membership access. This review grants neither raw signature export nor a membership oracle.",
        "authority": {"new_execution_grants": False, "historical_data_access": False, "enumeration_or_simulation": False, "population_or_model_access": False},
        "next": "Fabrique prepares the exact model-free protocol/source closure and reconciles RP01-RP04 together. Chief closes the historical access inventory and reviews the complete proposal. No additional scientific scope or new population is authorized.",
    }
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "acceptance changed")
    OUT.mkdir(parents=True, exist_ok=False)
    review_path = OUT / "CONSOLIDATED-REVIEW-v1.json"
    with review_path.open("xb") as stream:
        stream.write(m.canonical(review))
    ids = []
    for i, path in enumerate([review_path, manifest_path, *members, Path(__file__)]):
        receipt = client.register_file(path, "e4-01-recovery-preparation-review", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == m.raw_id(path.read_bytes()), "registered mismatch")
        ids.append(receipt["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(ids)), ["sha256:62b23ab6494484acb58af09fc33e1368212331c5eeb1dc7ce17346e78fd0e46a"], "chief-kammi", PREFIX + ":seal")
    refs = ["artifact:" + ids[0], "seal:" + seal["root"]]
    commands = [
        ("WorkspaceDecisionRecorded", {"decision_id": "e4-01-recovery-consolidated-review-v1", "text": review["status"], "rationale": "Preparation hashes verify. Consolidated RP01-RP04 findings prevent executable capacity grant or successor acceptance; exact capacity/history and precision remain unproven.", "refs": refs}),
        ("WorkspaceNextStepSet", {"next_step": review["next"], "refs": refs}),
    ]
    receipts = []
    for i, (kind, payload) in enumerate(commands):
        view = client._request("GET", "/v2/workspaces/" + WS + "?actor_id=chief-kammi")
        m.require(view["owners"] == ["chief-kammi"], "owner changed")
        body = {"type": kind, "actor_id": "chief-kammi", "request_id": PREFIX + ":command:" + str(i), "payload": {"workspace_id": WS, "expected_head": view["head"], **payload}}
        receipts.append(client._request("POST", "/v2/workspaces/" + WS + "/commands", m.canonical(body), {"Content-Type": "application/json"}))
    final = m.settled_status(client)
    result = {"status": review["status"], "review_artifact": ids[0], "evidence_seal": seal["root"], "verified_sources": len(checked), "workspace_receipts": receipts, "live_gate": final["flight_gate"], "execution_authorized": False}
    with (OUT / "LEDGER-RECEIPT-v1.json").open("xb") as stream:
        stream.write(m.canonical(result))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
