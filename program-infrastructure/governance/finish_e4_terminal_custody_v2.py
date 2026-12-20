"""Finish administrative seal only; retain duplicate path-to-CAS aliases."""
import json
from datetime import datetime, timezone
from pathlib import Path

import close_e4_terminal_custody_v1 as old

m = old.m
PREFIX = "chief-e4-terminal-closeout-20261019-v2"


def save(name, value):
    path = old.OUT / name
    with path.open("xb") as stream:
        stream.write(m.canonical(value))
    return path


def main():
    m.require(not (old.OUT / "LEDGER-RECEIPT-v2.json").exists(), "administrative closeout already complete")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    terminal_receipt = m.strict_json((old.EXEC / "LEDGER-TERMINAL-RECEIPT.json").read_bytes())
    terminal = m.strict_json((old.EXEC / "E4-0-TERMINAL-DISPOSITION-v1.json").read_bytes())
    m.require(terminal_receipt["status"] == "E4_0_TERMINAL_REPLAYED_AND_SEALED", "scientific closeout incomplete")
    paths = [old.OUT / "RESULT.md", Path(old.__file__),
             m.INFRA.parent / "docs/frozen-fabrique-program-execution-register-20261019.md"]
    paths += sorted(p for p in old.EXEC.iterdir() if p.is_file())
    for suffix in ("scoring", "replay"):
        paths += sorted(p for p in (old.RUN_ROOT / f"e4-0-{suffix}-ledger-receipts-v01").iterdir() if p.is_file())
    snapshot = m.follow_metadata()
    registered = {r["payload"]["artifact_id"] for r in snapshot["records"] if r["type"] == "ArtifactRegistered"}
    entries = [{"path": str(p.resolve()), "artifact_id": m.raw_id(p.read_bytes()), "bytes": p.stat().st_size} for p in paths]
    m.require(all(e["artifact_id"] in registered for e in entries), "unregistered original receipt")
    unique = list(dict.fromkeys(e["artifact_id"] for e in entries))
    manifest = save("ADMINISTRATIVE-SEAL-CORRECTION-v2.json", {
        "schema": "CHIEF_E4_TERMINAL_CUSTODY_ALIAS_CORRECTION_V2",
        "prior_refusal": {"request_id": old.PREFIX + ":seal", "http_status": 400,
                          "detail": "duplicate seal member or parent"},
        "cause": "Identical log bytes produce identical CAS IDs; seals require unique direct members",
        "correction": "Deduplicate CAS membership; preserve every file alias in this manifest",
        "entries": entries, "path_count": len(entries), "unique_cas_count": len(unique),
        "original_scoring_replay_and_terminal_unchanged": True,
        "administrative_launcher_note": "Global Python lacked jcs before any mutation; authority tooling used the existing SDK venv"})
    for i, path in enumerate([manifest, Path(__file__)]):
        registered_doc = client.register_file(path, "chief-e4-custody-closeout-correction", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(registered_doc["artifact_id"] == m.raw_id(path.read_bytes()), "correction bytes differ")
        unique.append(registered_doc["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(unique)), [terminal_receipt["terminal_seal_root"]], "chief-kammi", PREFIX + ":seal")
    lineage = client.lineage(seal["root"])
    m.require(set(unique).issubset(set(lineage["closure"])), "closeout closure incomplete")
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE,
              "live acceptance changed")
    m.require("cpu.library.local.e4-scoring.v1" not in status["active_lease_resources"], "E4 CPU lease held")
    exposures = [r for r in snapshot["records"] if r["type"] == "ExposureOpened" and r["payload"].get("run_id") == m.old.RUN]
    m.require(len(exposures) == 1 and exposures[0]["payload"]["panel_id"] == m.old.PANEL, "E4 exposure differs")
    receipt = {"status": "E4_0_CLOSED_ORIGINAL_SCORE_REPLAY_AND_CUSTODY", "recorded_utc": datetime.now(timezone.utc).isoformat(),
               "terminal_disposition": terminal["terminal_disposition"], "viable_machine": terminal["viable_machine"],
               "custody_seal": seal["root"], "terminal_seal": terminal_receipt["terminal_seal_root"],
               "primary_exposure_event": exposures[0]["event_id"], "primary_exposures": 1,
               "scoring_and_replay_fences_released": True, "journal_head": status["journal_head"],
               "projection_head": status["projection_head"], "library_acceptance": m.ACCEPTANCE,
               "e4_01_entry_open": False, "report": str(old.OUT / "RESULT.md")}
    save("LEDGER-RECEIPT-v2.json", receipt)
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
