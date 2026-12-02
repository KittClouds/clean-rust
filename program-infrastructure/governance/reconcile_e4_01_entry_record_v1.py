"""Record E4-0 terminal custody and E4-01 prerequisites; grant no execution."""
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

OUT = m.HERE / "inbox/20261019/e4-01-entry-reconciliation-v1"
PREFIX = "chief-e4-01-entry-reconciliation-20261019-v1"
REGISTER = m.INFRA.parent / "docs/frozen-fabrique-program-execution-register-20261019.md"
LAB = Path(r"C:\Users\shuga\.codex\worktrees\e4-0-contract-work\clean-rust\experiments\fas-frozen-observer-bundle-engineering-v01")


def identity(path):
    data = path.read_bytes()
    return {"path": str(path.resolve()), "artifact_id": m.raw_id(data), "bytes": len(data)}


def save(name, value):
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(m.canonical(value))
    return path


def main():
    m.require(not OUT.exists(), "create-only reconciliation already exists")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "acceptance differs")
    snapshot = m.follow_metadata()
    registered = {r["payload"]["artifact_id"] for r in snapshot["records"] if r["type"] == "ArtifactRegistered"}
    close_path = m.HERE / "inbox/20261019/e4-0-terminal-closeout-v1/LEDGER-RECEIPT-v2.json"
    terminal_path = m.HERE / "inbox/20261019/e4-0-terminal-execution-v2/E4-0-TERMINAL-DISPOSITION-v1.json"
    close = m.strict_json(close_path.read_bytes())
    terminal = m.strict_json(terminal_path.read_bytes())
    m.require(close["status"] == "E4_0_CLOSED_ORIGINAL_SCORE_REPLAY_AND_CUSTODY"
              and terminal["viable_machine"] is True and terminal["independent_replay"] == "PASS", "terminal prerequisites fail")
    lineage = client.lineage(close["custody_seal"])
    m.require(identity(terminal_path)["artifact_id"] in lineage["closure"], "terminal is outside verified custody")
    exposures = [r for r in snapshot["records"] if r["type"] == "ExposureOpened" and r["payload"].get("run_id") == m.old.RUN]
    m.require(len(exposures) == 1 and exposures[0]["payload"]["panel_id"] == m.old.PANEL, "exposure history differs")
    e401_events = [r for r in snapshot["records"] if r["type"] in {"RunCreated", "AttemptStarted", "AuthorizationIssued"}
                  and any(t in str(r["payload"].get("run_id", "")) + str(r["payload"].get("stage_id", ""))
                          for t in ("e4-01", "E4_01"))]
    m.require(not e401_events, "new E4-01 lifecycle evidence requires reconciliation")
    inventory_path = m.HERE / "inbox/20260927/E4-0-STATIC-INPUT-INVENTORY-v1.json"
    inventory = m.strict_json(inventory_path.read_bytes())
    checked = {}
    for role in ("representation_abi", "model_manifest", "tokenizer_manifest", "e3_bundle", "e2_audit", "e3_audit"):
        expected = inventory["artifacts"][role]
        found = identity(Path(expected["path"]))
        m.require(found["artifact_id"] == "sha256:" + expected["sha256"] and found["bytes"] == expected["bytes"], role + " changed")
        checked[role] = {**found, "previously_registered": found["artifact_id"] in registered,
                         "in_terminal_custody_closure": found["artifact_id"] in lineage["closure"]}
    prerequisites = [
        {"id": 1, "requirement": "Sealed E4-0 terminal disposition", "status": "SATISFIED", "evidence": close["terminal_seal"]},
        {"id": 2, "requirement": "Viable E4-0 machine and frozen eligible identities/measurements",
         "status": "SATISFIED_FOR_EXISTING_E4_0_MACHINE", "limitation": "Manifest identity verification; no model reload or new operational benchmark"},
        {"id": 3, "requirement": "Registered E4-01 inherited artifact set",
         "status": "PARTIAL_E4_0_CUSTODY_COMPLETE_E4_01_SELECTION_PENDING",
         "limitation": "Historical inheritance bridge and terminal custody exist; prospective E4-01 membership/use is not yet sealed. A manifest reference is not proof every referenced file is a CAS member."},
        {"id": 4, "requirement": "Explicit permission for inherited evaluation partitions", "status": "OUTSTANDING",
         "limitation": "Primary labels spent; no automatic candidate selection, development use or fresh/blind claim. Template/joint remain escrowed."},
        {"id": 5, "requirement": "New terminal population if required by independent E4-01 claim",
         "status": "CONDITIONAL_PENDING_PROSPECTIVE_CONTRACT",
         "limitation": "Choose permitted claims/partitions first; any required new population must be contract-frozen before generation/model contact. No generation authorized here."},
    ]
    OUT.mkdir(parents=True, exist_ok=False)
    report = {"schema": "CHIEF_E4_0_TERMINAL_E4_01_ENTRY_RECONCILIATION_V1", "recorded_utc": datetime.now(timezone.utc).isoformat(),
              "status": "E4_0_COMPLETE_E4_01_ENTRY_NOT_YET_OPEN", "run_id": m.old.RUN,
              "terminal_disposition": terminal["terminal_disposition"], "terminal_identity": identity(terminal_path),
              "terminal_seal": close["terminal_seal"], "custody_seal": close["custody_seal"],
              "library_acceptance": m.ACCEPTANCE, "journal_head_before": snapshot["head"],
              "verified_custody_closure_count": lineage["entry_count"], "frozen_metadata_checks": checked,
              "exposures": [{"event_id": r["event_id"], "panel_id": r["payload"]["panel_id"], "purpose": r["payload"]["purpose"]} for r in exposures],
              "prerequisites": prerequisites,
              "next_decision": {"owner": "Chief Kammi; Frozen Fabrique owns the engineering definitions",
                  "decision": "Rule on exact E4-01 inheritance and partition use, then freeze the prospective engineering contract",
                  "required_contents": ["Eligible artifact membership and spent-versus-escrowed partitions",
                      "Intended operation and prospective performance/support/equivalence/degradation/latency/memory/cost floors",
                      "Development/selection versus terminal separation and whether a fresh terminal population is required",
                      "Bounded source/interface budgets and candidate selection procedure"],
                  "authorization_basis": "Existing E4-01 plan v02 permits routine contract preparation; this reconciliation issues no grant",
                  "not_required": "Do not evaluate held-out templates to decide whether contract freeze may begin"},
              "source_plan": identity(LAB / "plans/E4-01-PLAN-v02.md"),
              "historical_status": identity(LAB / "plans/E4-01-STATUS-v07.md"),
              "e4_01_entry_open": False, "new_grants_issued": False,
              "scoring_extraction_or_template_execution": False, "protected_bodies_read": False}
    report_path = save("RECONCILIATION-v1.json", report)
    text = REGISTER.read_text(encoding="utf-8")
    section = """## E4-01 prerequisite reconciliation — Chief decision record

E4-0's final disposition is registered as **PASS_SIMULTANEOUS_FRESH_BUNDLE_QUALIFICATION**, with independent replay PASS and complete scoring custody. It is removed from the execution queue.

| E4-01 plan v02 prerequisite | Reconciled status |
|---|---|
| 1. Sealed E4-0 terminal disposition | SATISFIED; terminal seal `1bd79097…55f9dc` |
| 2. Viable machine and frozen E4-0 identities/measurements | SATISFIED for the existing E4-0 machine and registered primary region; no broader transfer or new operational benchmark inferred |
| 3. Reconciled registered inheritance | E4-0 custody complete; the exact E4-01 inheritance membership/use remains to be selected and sealed. Existing manifest references are preserved, not relabeled as complete CAS closure |
| 4. Explicit inherited evaluation-partition allowance | OUTSTANDING. Opened primary labels are spent evidence; no development/selection use or fresh/blind claim is inferred. Template/joint truth remains escrowed |
| 5. Fresh terminal population where independent claims require it | CONDITIONAL; resolve prospectively in the E4-01 contract. No new population is generated by this record |

**Next outstanding authorized decision:** Chief's exact E4-01 inheritance/partition-use ruling and the prospective engineering contract freeze, with Fabrique defining the intended operation, numerical floors and bounded source/interface budgets. The E3 0.90 scientific floor is not automatically an engineering usefulness threshold. Resolve development/terminal separation and whether an independent claim needs fresh examples before any contact. Routine preparation follows the existing plan; execution still needs separately bound grants.

This is not permission to start E4-01, repeat scoring/extraction, fit candidates, generate new populations or open template/joint truth. Template evaluation is not a prerequisite to authorizing contract preparation. [Registered reconciliation](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261019/e4-01-entry-reconciliation-v1/RECONCILIATION-v1.json>).

"""
    m.require("## E4-01 prerequisite reconciliation" not in text, "register already has this entry")
    text = text.replace("## Horizon 1 workstreams", section + "## Horizon 1 workstreams", 1)
    text = text.replace("**Gate A is unresolved", "**Gate A is unresolved")
    text = text.replace("Overall Gate A remains unresolved at the preexisting template/attribution and entry requirements.",
                        "Overall Gate A remains unresolved; the next decision is E4-01 inheritance/partition use and prospective engineering contract freeze.")
    text = text.replace("Existing E4-01/template/attribution entry requirements have not been opened by this result.",
                        "E4-01-specific inherited membership and evaluation-partition allowance remain outstanding; contract freeze precedes any further contact.")
    REGISTER.write_text(text, encoding="utf-8", newline="\n")
    evidence = [report_path, REGISTER, Path(__file__), close_path, inventory_path,
                LAB / "plans/E4-01-PLAN-v02.md", LAB / "plans/E4-01-STATUS-v07.md"]
    ids = []
    for i, path in enumerate(evidence):
        receipt = client.register_file(path, "chief-program-execution-reconciliation", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == identity(path)["artifact_id"], "registration differs")
        ids.append(receipt["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(ids)), [close["custody_seal"]], "chief-kammi", PREFIX + ":seal")
    closure = client.lineage(seal["root"])
    m.require(set(ids).issubset(set(closure["closure"])), "program record closure differs")
    after = m.settled_status(client)
    receipt = {"status": report["status"], "program_execution_record_artifact": ids[1],
               "reconciliation_artifact": ids[0], "program_record_seal": seal["root"],
               "journal_head": after["journal_head"], "projection_head": after["projection_head"],
               "next_decision": report["next_decision"]["decision"], "e4_01_entry_open": False,
               "no_execution_or_protected_contact": True}
    save("LEDGER-RECEIPT-v1.json", receipt)
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
