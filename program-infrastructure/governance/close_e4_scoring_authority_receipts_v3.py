"""Register the already-issued E4 authority receipts after a request-ID collision.

No grants, authorizations, leases, panel access or execution are requested here.
The v2 source and its refusal remain immutable; only custody registration is completed.
"""
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m


def main():
    prefix = "chief-e4-score-authority-20261019-v3"
    out = m.OUT
    m.require(not (out / "LEDGER-RECEIPT-v3.json").exists(), "closeout already exists")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE,
              "live acceptance differs")
    snapshot = m.follow_metadata()
    m.require(snapshot["head"] == status["journal_head"], "journal moved during closeout inspection")
    auth = m.strict_json((out / "STAGE-AUTHORIZATION-RECEIPT-v2.json").read_bytes())
    core = m.strict_json((out / "AUTHORITY-RECONCILIATION-v2.json").read_bytes())
    failure = m.strict_json((out / "STOP-v2.json").read_bytes())
    m.require("request ID reused with different payload" in failure["error"], "different refusal")
    original = [r for r in snapshot["records"] if r["event_id"] == auth["event_id"]]
    m.require(len(original) == 1 and original[0]["type"] == "AuthorizationIssued"
              and original[0]["payload"] == auth["receipt"], "original authorization event mismatch")
    m.require(auth["library_acceptance"] == m.ACCEPTANCE
              and auth["receipt"]["policy_hash"] == m.POLICY
              and auth["receipt"]["spec_bindings"] == {"SCIENTIFIC": m.SCIENTIFIC, "EXECUTION": m.EXECUTION}
              and auth["receipt"]["decision"] == "AUTHORIZED", "authorization binding mismatch")
    m.require(datetime.fromisoformat(auth["receipt"]["expires_utc"]) > datetime.now(timezone.utc),
              "existing authority expired")
    prohibited = [r for r in snapshot["records"]
                  if (r["type"] in {"ExposureOpened", "AttemptStarted"}
                      and r["payload"].get("stage_id") == m.old.STAGE)
                  or (r["type"] == "ContactRecorded" and r["payload"].get("run_id") == m.old.RUN
                      and r["payload"].get("contact_class") == "TRUTH_LABEL")]
    m.require(not prohibited, "unexpected scoring contact before receipt closeout")
    stage_authorities = [r for r in snapshot["records"] if r["type"] == "AuthorizationIssued"
                         and r["payload"].get("stage_id") == m.old.STAGE
                         and r["payload"].get("run_id") == m.old.RUN]
    m.require(len(stage_authorities) == 1, "expected one existing scoring authority")
    closeout = {"schema": "CHIEF_E4_0_SCORING_AUTHORITY_CUSTODY_CLOSEOUT_V3",
                "status": "PASS_EXISTING_STAGE_AUTHORIZATION_RECEIPTS_REGISTERED",
                "recorded_utc": datetime.now(timezone.utc).isoformat(),
                "scope": core["scope"], "authorization_event": auth["event_id"],
                "library_acceptance": m.ACCEPTANCE, "original_authorization_unchanged": True,
                "refusal_sha256": m.raw_id((out / "STOP-v2.json").read_bytes()),
                "cause": "policy-check artifact registration reused the policy evaluation request ID",
                "correction": "new namespaced artifact request IDs for custody registration only",
                "preflight_seal_root": core["preflight_seal_root"],
                "authorization_expires_utc": auth["receipt"]["expires_utc"],
                "new_authorizations_issued": 0, "panel_access": False, "scoring_execution": False,
                "gate_a_terminal": False, "e4_01_entry_open": False,
                "tool_sha256": m.raw_id(Path(__file__).read_bytes())}
    closeout_path = m.save("CUSTODY-CLOSEOUT-v3.json", closeout)
    items = [("policy-check", out / "POLICY-CHECK-v2.json"),
             ("authorization", out / "STAGE-AUTHORIZATION-RECEIPT-v2.json"),
             ("authorization-request", out / "STAGE-AUTHORIZATION-REQUEST-v2.json"),
             ("grant-request", out / "SCOPED-GRANT-REQUEST-v2.json"),
             ("decision", out / "AUTHORITY-RECONCILIATION-v2.json"),
             ("preserved-refusal", out / "STOP-v2.json"),
             ("closeout", closeout_path), ("closeout-source", Path(__file__))]
    requests = [prefix + ":artifact:" + name for name, _ in items]
    m.require(len(requests) == len(set(requests)), "artifact request IDs collide")
    registered = {}
    for (name, path), request in zip(items, requests):
        response = client.register_file(path, "chief-e4-scoring-authority", "chief-kammi", request)
        m.require(response["artifact_id"] == m.raw_id(path.read_bytes()), "registered byte identity differs")
        registered[name] = response
    seal = client.create_seal([r["artifact_id"] for r in registered.values()],
                              [core["preflight_seal_root"]], "chief-kammi", prefix + ":seal")
    lineage = client.lineage(seal["root"])
    m.require({r["artifact_id"] for r in registered.values()}.issubset(lineage["closure"]),
              "closeout seal membership incomplete")
    final = m.settled_status(client)
    receipt = {**core, "custody_closeout": closeout, "registered_receipts": registered,
               "decision_seal_root": seal["root"], "seal_closure_count": lineage["entry_count"],
               "journal_head": final["journal_head"], "projection_head": final["projection_head"]}
    m.save("LEDGER-RECEIPT-v3.json", receipt)
    print(m.canonical({"status": core["status"], "authorization_event": auth["event_id"],
                       "authorization_expires_utc": auth["receipt"]["expires_utc"],
                       "decision_seal_root": seal["root"], "seal_closure_count": lineage["entry_count"],
                       "journal_head": final["journal_head"], "receipt": str(out / "LEDGER-RECEIPT-v3.json"),
                       "panel_access": False, "scoring_started": False, "e4_01_entry_open": False}).decode())


if __name__ == "__main__":
    main()
