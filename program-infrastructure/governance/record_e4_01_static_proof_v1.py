"""Preserve independent static proof and its conditional capacity disposition."""
import json
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

OUT = m.HERE / "inbox/20261019/e4-01-v02-capacity-review-v1"
PREFIX = "chief-e4-01-independent-static-proof-20261019-v1"
WS = "frozen-fabrique.e4-0"


def main():
    result_path = OUT / "INDEPENDENT-PROOF-LEDGER-RECEIPT-v1.json"
    m.require(not result_path.exists(), "create-only receipt exists")
    proof = OUT / "FABRIQUE-STATIC-CAPACITY-PROOF-v1.md"
    proof_id = m.raw_id(proof.read_bytes())
    m.require(proof_id == "sha256:1f96c377a77a3ebe4d99a56d119c0729d2b65b1d3a232d246de580b888af5657", "proof changed")
    register = Path(r"C:\code land\clean-rust\docs\frozen-fabrique-program-execution-register-20261019.md")
    register_id = m.raw_id(register.read_bytes())
    m.require(register_id == "sha256:9a934388b808124f471a9152e0f01017cd57679a789a488e3432c5bb81ccd667", "program record changed")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "acceptance differs")
    disposition = {
        "schema": "CHIEF_E4_01_INDEPENDENT_STATIC_PROOF_DISPOSITION_V1",
        "status": "HOLD_R03_CAPACITY_AND_UNDEFINED_LEXICAL_STRATUM",
        "proof_artifact": proof_id,
        "candidate_root": "e48b327a23c6d799692cc6f1246a7e29d9268ff18ea6422ebd7e30c4a1e84a37",
        "confirmed_conditionally": "Under pinned E1 construction and split-derived lexical_stratum, at most 18432 family signatures exist before historical exclusions, below 45301 required.",
        "upper_bound": 18432, "required": 45301, "minimum_shortfall": 26869,
        "caveat": "The frozen fingerprint includes lexical_stratum without defining its domain/derivation. Neither reviewer treats an undefined label as an independent semantic coordinate. Owner confirmation of split-derived mapping establishes FAIL_SEMANTIC_CAPACITY under the pinned recipe; another meaning requires a separately reviewed semantic contract.",
        "r08": "ACCEPTED_WITH_DISCLOSURE; no retroactive access authorization",
        "r02": "Cross-endpoint/frame joint resampling definition remains unresolved before evaluator freeze.",
        "next_owner_decision": "Confirm lexical-stratum semantics and choose a prospectively versioned feasible family count/claim or genuinely different semantic construction. No automatic resizing or redesign is authorized.",
        "exact_capacity_or_class_support_computed": False,
        "construction_or_model_authority": False,
        "e4_0_closed_unchanged": True,
        "template_joint_truth_escrowed": True,
        "program_register_sha256": register_id,
    }
    disposition_path = OUT / "INDEPENDENT-PROOF-DISPOSITION-v1.json"
    with disposition_path.open("xb") as stream:
        stream.write(m.canonical(disposition))
    ids = []
    for i, path in enumerate([proof, disposition_path, Path(__file__)]):
        receipt = client.register_file(path, "e4-01-independent-static-proof", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == m.raw_id(path.read_bytes()), "registration mismatch")
        ids.append(receipt["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(ids)), ["sha256:b03d08fb5224c0b2cd14713a00243c9eda0f8834734fe1ce4c79e679e8ebad4c"], "chief-kammi", PREFIX + ":seal")
    refs = ["artifact:" + ids[0], "artifact:" + ids[1], "seal:" + seal["root"]]
    operations = [
        ("WorkspaceDecisionRecorded", {"decision_id": "e4-01-independent-static-proof-v1", "text": disposition["status"], "rationale": disposition["confirmed_conditionally"] + " " + disposition["caveat"], "refs": refs}),
        ("WorkspaceNextStepSet", {"next_step": disposition["next_owner_decision"] + " Construction and execution stay closed; preserve original candidates and all historical evidence.", "refs": refs}),
    ]
    receipts = []
    for i, (kind, payload) in enumerate(operations):
        view = client._request("GET", "/v2/workspaces/" + WS + "?actor_id=chief-kammi")
        m.require(view["owners"] == ["chief-kammi"], "owner changed")
        body = {"type": kind, "actor_id": "chief-kammi", "request_id": PREFIX + ":command:" + str(i), "payload": {"workspace_id": WS, "expected_head": view["head"], **payload}}
        receipts.append(client._request("POST", "/v2/workspaces/" + WS + "/commands", m.canonical(body), {"Content-Type": "application/json"}))
    final_status = m.settled_status(client)
    m.require(final_status["flight_gate"] == "OPEN", "gate changed")
    result = {"status": disposition["status"], "proof_artifact": ids[0], "disposition_artifact": ids[1], "evidence_seal": seal["root"], "workspace_receipts": receipts, "acceptance": final_status["acceptance_identity"], "execution_open": False}
    with result_path.open("xb") as stream:
        stream.write(m.canonical(result))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
