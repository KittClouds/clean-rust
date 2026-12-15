"""Record the contract-only handoff in the existing Chief-owned workspace."""
import json
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

OUT = m.HERE / "inbox/20261019/e4-01-inheritance-ruling-v1"
PREFIX = "chief-e4-01-contract-handoff-20261019-v1"
WS = "frozen-fabrique.e4-0"


def main():
    output = OUT / "WORKSPACE-HANDOFF-RECEIPT-v1.json"
    m.require(not output.exists(), "handoff already recorded")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    ruling = m.strict_json((OUT / "LEDGER-RECEIPT-v1.json").read_bytes())
    refs = ["artifact:" + ruling["ruling_artifact"], "seal:" + ruling["inheritance_seal"]]
    operations = [
        ("WorkspaceNoteRecorded", {"note_id": "e4-0-terminal-20261019",
            "text": "E4-0 primary qualification is complete: all eight endpoints PASS, independent replay PASS, original custody sealed, leases released. It is not awaiting scoring. Template/joint truth remains escrowed.",
            "refs": ["seal:sha256:1bd7909765c045ddf2a2e33c527aefb2db403ee79f59e2b85f0e26f5e055f9dc"]}),
        ("WorkspaceDecisionRecorded", {"decision_id": "e4-01-inheritance-20261019-v1",
            "text": "Chief seals 49 inheritance roles / 43 CAS artifacts for E4-01 contract preparation only. Opened primary is spent, reserved template/joint remains terminal-only conditional on a future frozen protocol and separate grant.",
            "rationale": "Preserve the qualified machine and provenance while preventing historical terminal evidence from becoming development data. Seal ancestry is not blanket access authority.", "refs": refs}),
        ("WorkspaceHandoffSent", {"handoff_id": "e4-01-contract-preparation-20261019-v1", "to": m.old.ACTOR,
            "summary": "Program owner directs Frozen Fabrique to freeze the prospective E4-01 engineering contract under Chief's sealed inheritance/partition ruling.",
            "next_step": "Freeze intended operation, numerical engineering floors, source/interface budgets, selection/stopping, disjoint development/terminal identities and exact terminal claim. Return paths/hashes to Chief; stop before construction, model/tokenizer execution, fitting, extraction or protected access.",
            "refs": refs}),
        ("WorkspaceNextStepSet", {"next_step": "Frozen Fabrique freezes the contract-only package; Chief reviews and registers exact bindings before considering any separate E4-01 execution grant. No template evaluation is needed to prepare the contract.", "refs": refs}),
        ("WorkspacePinned", {"ref": "artifact:" + ruling["ruling_artifact"], "note": "Current E4-01 inheritance and partition-use boundary; no execution grant"}),
    ]
    receipts = []
    for i, (kind, payload) in enumerate(operations):
        view = client._request("GET", "/v2/workspaces/" + WS + "?actor_id=chief-kammi")
        m.require(view["owners"] == ["chief-kammi"], "workspace owner changed")
        body = {"actor_id": "chief-kammi", "type": kind, "request_id": PREFIX + ":command:" + str(i),
                "payload": {"workspace_id": WS, "expected_head": view["head"], **payload}}
        receipt = client._request("POST", "/v2/workspaces/" + WS + "/commands", m.canonical(body), {"Content-Type": "application/json"})
        receipts.append({"request": body, "receipt": receipt})
    result = {"workspace_id": WS, "owners": ["chief-kammi"], "commands": receipts,
              "codex_thread_handoff_sent": "01a0da51-f0a8-7dd0-94f7-a7e424e77021",
              "e4_01_execution_open": False, "program_execution_register_and_dossier_unchanged": True}
    with output.open("xb") as stream:
        stream.write(m.canonical(result))
    artifact = client.register_file(output, "chief-e4-01-workspace-handoff", "chief-kammi", PREFIX + ":artifact:receipt")
    source = client.register_file(Path(__file__), "chief-e4-01-workspace-handoff", "chief-kammi", PREFIX + ":artifact:source")
    seal = client.create_seal(list(dict.fromkeys([artifact["artifact_id"], source["artifact_id"]])), [ruling["inheritance_seal"]],
                              "chief-kammi", PREFIX + ":seal")
    print(json.dumps({"status": "CONTRACT_ONLY_HANDOFF_RECORDED", "workspace_head": receipts[-1]["receipt"]["head"],
                      "handoff_custody_seal": seal["root"], "receipt": str(output), "execution_open": False}, indent=2))


if __name__ == "__main__":
    main()
