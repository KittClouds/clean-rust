"""Record owner recovery decisions; no scientific execution permissions."""
import json
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

SOURCE = Path(r"C:\Users\shuga\.codex\attachments\3173647d-5a32-4800-8287-9e2493773782\Pasted text.txt")
OUT = m.HERE / "inbox/20261020/e4-01-recovery-intake-v1"
PREFIX = "chief-e4-01-recovery-intake-20261020-v1"
WS = "frozen-fabrique.e4-0"


def save(name, value):
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(m.canonical(value))
    return path


def main():
    m.require(not OUT.exists(), "create-only intake exists")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "live acceptance changed")
    OUT.mkdir(parents=True, exist_ok=False)
    with (OUT / "OWNER-RECOVERY-PLAN-original.md").open("xb") as stream:
        stream.write(SOURCE.read_bytes())
    decisions = {
        "schema": "CHIEF_E4_01_OWNER_RECOVERY_DECISIONS_V1",
        "recorded_utc": datetime.now(timezone.utc).isoformat(),
        "source_plan_id": "FF-E4-01-RECOVERY-01",
        "source_plan_sha256": m.raw_id(SOURCE.read_bytes()),
        "owner_confirmation": {
            "lexical_stratum": "Derived solely from existing context/entity splits; no independent capacity coordinate.",
            "claim_set": "Engineering qualification and cost-based source selection; source/pretraining comparisons descriptive only. No confirmatory superiority claim.",
            "evidence": "Direct program-owner replies in Chief chat on 2026-10-20 to the two recovery scope questions.",
        },
        "v02_disposition": "FAIL_SEMANTIC_CAPACITY_UNDER_PINNED_CONSTRUCTOR",
        "upper_bound_before_exclusions": 18432,
        "failed_v02_requirement": 45301,
        "recovery_scope": "Coordinated prospective preparation under existing constructor; no final successor counts selected.",
        "preserved": ["E4-0 closed PASS and replay", "v01/v02 and all review history", "49-role/43-artifact inheritance", "R08 accepted disclosure", "escrowed template/joint truth", "engineering floors"],
        "next_work": [
            "Find existing source-level capacity/collision machinery before replacing it.",
            "Prepare one exact model-free capacity protocol and its input/output/access inventory for Chief review, without running enumeration or opening historical rows.",
            "Define common family multiplicities across all 90 metrics, sparse-class stops, precision simulation design and limits.",
            "Reconcile allocation, optimizer-update effects, budgets, custody stages, synthetic rehearsal and successor package membership together.",
        ],
        "historical_disjointness": "UNPROVEN; unknown historical collision counts remain unknown, never zero.",
        "independent_auditor_status": "NOT_YET_ASSIGNED_OR_CERTIFIED; authorship and review roles must be disclosed.",
        "authority_boundary": "Preparation and source-only prospective correction. Exact enumeration, historical comparison, synthetic execution and experimental production require their separately reviewed scopes. No population/model/protected access or operational grant is issued here.",
        "counts_and_recipe": "Planning examples are unapproved. No resizing from model feedback; fit recipe change requires prospective ruling.",
    }
    decision_path = save("OWNER-DECISIONS-v1.json", decisions)
    paths = [OUT / "OWNER-RECOVERY-PLAN-original.md", decision_path, Path(__file__)]
    ids = []
    for i, path in enumerate(paths):
        receipt = client.register_file(path, "e4-01-owner-recovery-preparation", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == m.raw_id(path.read_bytes()), "artifact mismatch")
        ids.append(receipt["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(ids)), ["sha256:82d140238c8356bc76ae75343d9901c48fc6b4076495fab34068a4d069ba36fd"], "chief-kammi", PREFIX + ":seal")
    refs = ["artifact:" + ids[0], "artifact:" + ids[1], "seal:" + seal["root"]]
    operations = [
        ("WorkspaceDecisionRecorded", {"decision_id": "e4-01-recovery-owner-decisions-20261020-v1", "text": "Owner confirms split-derived lexical_stratum and engineering-selection/descriptive-comparison claims. V02 fails semantic capacity under its pinned constructor. Coordinated successor preparation only.", "rationale": "Keep accepted scope and floors; prove usable capacity, support and precision before choosing a fresh allocation. No semantic expansion to rescue row count.", "refs": refs}),
        ("WorkspaceHandoffSent", {"handoff_id": "e4-01-recovery-preparation-20261020-v1", "to": m.old.ACTOR, "summary": "Prepare one internally reconciled recovery-readiness package under the recorded owner decisions.", "next_step": "Return exact capacity/history access protocol and maintained implementation inventory, common-family resampling/precision plan, dependency matrix and consolidated unknowns. Stop before enumeration, protected access, synthetic execution or scientific production until exact scopes are reviewed.", "refs": refs}),
        ("WorkspaceNextStepSet", {"next_step": "Chief reviews the proposed exact capacity/history procedure first; usable fresh pool remains unknown. No successor count or v03 feasibility certification yet.", "refs": refs}),
    ]
    receipts = []
    for i, (kind, payload) in enumerate(operations):
        view = client._request("GET", "/v2/workspaces/" + WS + "?actor_id=chief-kammi")
        m.require(view["owners"] == ["chief-kammi"], "owner changed")
        body = {"type": kind, "actor_id": "chief-kammi", "request_id": PREFIX + ":command:" + str(i), "payload": {"workspace_id": WS, "expected_head": view["head"], **payload}}
        receipts.append(client._request("POST", "/v2/workspaces/" + WS + "/commands", m.canonical(body), {"Content-Type": "application/json"}))
    final = m.settled_status(client)
    result = {"status": "RECOVERY_PREPARATION_RECORDED", "owner_decisions": ids[1], "source_plan": ids[0], "evidence_seal": seal["root"], "workspace_receipts": receipts, "acceptance": final["acceptance_identity"], "execution_authorized": False, "protected_access_authorized": False}
    save("LEDGER-RECEIPT-v1.json", result)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
