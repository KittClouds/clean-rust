"""Receive bounded access proposal, reconcile support units, withhold run grant."""
import json
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

BASE = m.HERE / "inbox/20261020/e4-01-capacity-history-access-proposal-v1"
OUT = m.HERE / "inbox/20261020/e4-01-capacity-access-decision-v1"
PREFIX = "chief-e4-01-capacity-access-decision-20261020-v1"
WS = "frozen-fabrique.e4-0"


def main():
    m.require(not OUT.exists(), "create-only decision exists")
    manifest_path = BASE / "PACKAGE-MANIFEST-v1.json"
    m.require(m.raw_id(manifest_path.read_bytes()) == "sha256:ba25221c7db3ef006b150cb391ceedaece77158a16ac7e5b73e57d3e140c6442", "proposal manifest changed")
    manifest = m.strict_json(manifest_path.read_bytes())
    paths = []
    for entry in manifest["files"]:
        rel = Path(entry["path"])
        m.require(not rel.is_absolute() and len(rel.parts) == 1, "unsafe member")
        path = BASE / rel
        data = path.read_bytes()
        m.require(len(data) == entry["bytes"] and m.raw_id(data) == "sha256:" + entry["sha256"], "proposal member differs")
        paths.append(path)
    m.require({p.name for p in BASE.iterdir() if p.is_file()} == {p.name for p in paths} | {manifest_path.name}, "package membership differs")
    proposal = m.strict_json((BASE / "CAPACITY-HISTORY-INVOCATION-AND-ACCESS-v1.json").read_bytes())
    for entry in proposal["known_source_bindings"]:
        data = Path(entry["path"]).read_bytes()
        m.require(len(data) == entry["bytes"] and m.raw_id(data) == "sha256:" + entry["sha256"], "source binding differs")
    semantic = m.strict_json(Path(proposal["unit_reconciliation"]["semantic_contract_path"]).read_bytes())
    m.require(semantic["capacity"]["frame_rows_per_surface"] == proposal["unit_reconciliation"]["value"] == 2000, "unit value differs")
    predecessor = Path(manifest["immutable_predecessor"]["path"])
    m.require(m.raw_id(predecessor.read_bytes()) == "sha256:" + manifest["immutable_predecessor"]["sha256"], "old preparation changed")
    e1_seal = Path(r"D:\codex-runs\fas-frozen-observer-bundle-engineering-v01\e1-panel-v04\e1-seal-v01.json")
    e1_bytes = e1_seal.read_bytes()
    m.require(m.raw_id(e1_bytes) == "sha256:973b53e93e2c56b0cc1054fd545a558dcce4de07068c9729bcd4fa4f1fc86168", "E1 authority metadata changed")
    decision = {
        "schema": "CHIEF_E4_01_CAPACITY_ACCESS_PROPOSAL_DECISION_V1",
        "status": "UNIT_RECONCILIATION_ACCEPTED_EXECUTION_GRANT_WITHHELD",
        "proposal_manifest": m.raw_id(manifest_path.read_bytes()),
        "proposal_inventory_verified": True,
        "source_binding_count_verified": len(proposal["known_source_bindings"]),
        "support_ruling": {
            "value": 2000, "unit": "eligible complete IN_DOMAIN rows per terminal surface",
            "family_clustering": "One four-row family remains one resampling unit; paired surfaces do not double semantic-family capacity.",
            "conditional_conversion": "500 families suffice arithmetically only if all four rows in each family meet frame eligibility; this is not a selected schedule.",
            "provenance": "Bind frame definition to E4-01 engineering candidate /task_contract/full_frame_metric plus applicable E3 task eligibility. E3 has no separately registered complete-frame metric; do not invent an E3 frame predicate.",
            "candidate_status": "Historical v02 candidate remains unapproved and unsealed as an execution contract. The unit correction is not a new scientific threshold.",
        },
        "history_metadata": {
            "E1_seal_artifact": m.raw_id(e1_bytes),
            "E1_declared_root": m.strict_json(e1_bytes)["root_sha256"],
            "population_bodies_opened_or_rehashed": False,
            "coverage_closed": False,
            "registered_E4_run_aliases_observed": ["E4-0-legacy-snapshot", "E4-0-legacy-history-complete-v1", "frozen-fabrique.e4-0.supervised.v1"],
            "alias_note": "Run names and matching roots do not establish absence of other populations or prove that legacy aliases represent independent populations. Deduplicate only with exact population identity/coverage evidence.",
        },
        "accepted_access_design": ["Nonadaptive complete semantic-universe batch, aggregate-only export", "No raw tuples/digest lists/per-family membership export", "No-render semantic operation separate from renderer/template collision audit", "Unknown collision/support/history values remain unknown"],
        "remaining_required_bindings": [
            "Implemented source-hashed enumerator/comparator and independent source verification, complete executable/dependency/runtime closure",
            "Exact Chief-controlled executor principal, signing identity/verification scheme, host/isolation boundary and resource ceilings",
            "Complete relevant history inventory with exact term-registry mapping or irrelevance/alias proofs; exact minimal semantic-field/recipe permissions",
            "Create-only output closure and canonical signed-certificate payload excluding its own commitment/signature fields from the commitment preimage",
            "Exact frame eligibility must be bound to the E4-01 definition and applicable E3 rules; avoid a nonexistent E3 complete-frame predicate",
        ],
        "certificate_schema_note": "Do not hash a certificate containing its own hash/signature. Specify canonical unsigned payload bytes, their digest, and the detached signing/verification envelope before execution.",
        "no_grants_issued": True,
        "enumeration_comparison_rendering_simulation_model_population_access": False,
        "next": "Fabrique supplies executable/source closure and exact input-field/output bindings; Chief reconciles complete historical inventory, trusted executor/signing/resources and reviews the final fixed-batch scope. No additional population or statistical-design work is pulled forward.",
    }
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "acceptance changed")
    OUT.mkdir(parents=True, exist_ok=False)
    decision_path = OUT / "CHIEF-DECISION-v1.json"
    with decision_path.open("xb") as stream:
        stream.write(m.canonical(decision))
    ids = []
    for i, path in enumerate([decision_path, manifest_path, *paths, e1_seal, Path(__file__)]):
        receipt = client.register_file(path, "e4-01-capacity-access-proposal-evidence", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == m.raw_id(path.read_bytes()), "registered mismatch")
        ids.append(receipt["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(ids)), ["sha256:9bbc2acc41abad691b036e5e98b7bb24e747d948a11e9337e7af54ac5602b673"], "chief-kammi", PREFIX + ":seal")
    refs = ["artifact:" + ids[0], "seal:" + seal["root"]]
    receipts = []
    for i, (kind, payload) in enumerate([
        ("WorkspaceDecisionRecorded", {"decision_id": "e4-01-row-unit-and-capacity-access-v1", "text": decision["status"], "rationale": "2000 eligible rows per terminal surface accepted; exact executable, historical coverage and executor/signing/resource closure remain missing. No capacity run grant.", "refs": refs}),
        ("WorkspaceNextStepSet", {"next_step": decision["next"], "refs": refs}),
    ]):
        view = client._request("GET", "/v2/workspaces/" + WS + "?actor_id=chief-kammi")
        m.require(view["owners"] == ["chief-kammi"], "owner changed")
        body = {"type": kind, "actor_id": "chief-kammi", "request_id": PREFIX + ":command:" + str(i), "payload": {"workspace_id": WS, "expected_head": view["head"], **payload}}
        receipts.append(client._request("POST", "/v2/workspaces/" + WS + "/commands", m.canonical(body), {"Content-Type": "application/json"}))
    final_status = m.settled_status(client)
    result = {"status": decision["status"], "decision_artifact": ids[0], "evidence_seal": seal["root"], "workspace_receipts": receipts, "live_gate": final_status["flight_gate"], "grant_issued": False}
    with (OUT / "LEDGER-RECEIPT-v1.json").open("xb") as stream:
        stream.write(m.canonical(result))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
