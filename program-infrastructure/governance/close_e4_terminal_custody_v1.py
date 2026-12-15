"""Close administrative custody after successful original scoring and replay."""
import json
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

EXEC = m.HERE / "inbox/20261019/e4-0-terminal-execution-v2"
OUT = m.HERE / "inbox/20261019/e4-0-terminal-closeout-v1"
PREFIX = "chief-e4-terminal-closeout-20261019-v1"
RUN_ROOT = Path(r"D:\codex-runs\fas-frozen-observer-bundle-engineering-v01")


def main():
    m.require(not OUT.exists(), "create-only closeout already exists")
    terminal = m.strict_json((EXEC / "E4-0-TERMINAL-DISPOSITION-v1.json").read_bytes())
    receipt = m.strict_json((EXEC / "LEDGER-TERMINAL-RECEIPT.json").read_bytes())
    m.require(receipt["status"] == "E4_0_TERMINAL_REPLAYED_AND_SEALED"
              and terminal["independent_replay"] == "PASS", "terminal replay not complete")
    replay = m.strict_json((RUN_ROOT / "e4-0-replay-output-v01/replay/receipt-v01.json").read_bytes())
    m.require(replay["result"]["all_checks_passed"], "replay not passed")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    before = m.settled_status(client)
    snapshot = m.follow_metadata()
    exposures = [r for r in snapshot["records"] if r["type"] == "ExposureOpened"
                 and r["payload"].get("run_id") == m.old.RUN]
    m.require(len(exposures) == 1 and exposures[0]["payload"]["panel_id"] == m.old.PANEL,
              "E4 exposure accounting differs")
    m.require("cpu.library.local.e4-scoring.v1" not in before["active_lease_resources"], "CPU lease remains held")
    OUT.mkdir(parents=True, exist_ok=False)
    endpoint_rows = []
    for name, result in terminal["endpoints"].items():
        endpoint_rows.append(f'| {name} | {result.get("balanced_accuracy", "n/a")} | '
                             f'{result.get("bootstrap_lower_bound", "n/a")} | {result["gate_pass"]} |')
    report = "\n".join([
        "# E4-0 original scoring and independent replay", "",
        f'**Disposition:** `{terminal["terminal_disposition"]}`.', "",
        "The one authorized primary-panel exposure was followed by one CPU scoring execution,",
        "seven registered original outputs, released fencing, and successful independent replay.", "",
        "| Endpoint | Balanced accuracy | Simultaneous lower bound | Pass |",
        "|---|---:|---:|---|", *endpoint_rows, "",
        "The floor is 0.90; the frozen whole-quartet bootstrap uses 10,000 draws and alpha 0.00625 per endpoint.",
        "The result covers the registered fresh primary population with seen templates. Template and joint truth remain escrowed.",
        "No refit, threshold change, new population, re-extraction, or GPU model execution was performed in this stage.", "",
        "## Disclosed nonnumerical amendments", "",
        "The owner approved a separate auditor to check actual Ledger gateway/materialized-read receipts,",
        "and runner v02 to declare the Windows memory-query argument/return types correctly.",
        "The original frozen files and failed full-size synthetic rehearsal remain preserved.",
        "The new full-size scorer-to-fresh-process-replay synthetic rehearsal passed before protected contact.", "",
        f'Original result seal: `{terminal["raw_result_root"]}`.',
        f'Independent replay seal: `{terminal["independent_replay_root"]}`.',
        f'Terminal seal: `{receipt["terminal_seal_root"]}`.', "",
        "E4-01 remains closed. This result grants no operational promotion or additional flight.",
        "Native generic executor MODEL markers are conservative launch telemetry; this stage performs cached CPU readout arithmetic.", ""])
    report_path = OUT / "RESULT.md"
    report_path.write_text(report, encoding="utf-8")
    paths = [report_path, Path(__file__)] + sorted(p for p in EXEC.iterdir() if p.is_file())
    register = m.INFRA.parent / "docs/frozen-fabrique-program-execution-register-20261019.md"
    paths.append(register)
    for suffix in ("scoring", "replay"):
        paths += sorted(p for p in (RUN_ROOT / f"e4-0-{suffix}-ledger-receipts-v01").iterdir() if p.is_file())
    ids = []
    for i, path in enumerate(paths):
        found = client.register_file(path, "chief-e4-terminal-custody", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(found["artifact_id"] == m.raw_id(path.read_bytes()), "registered receipt changed")
        ids.append(found["artifact_id"])
    seal = client.create_seal(ids, [receipt["terminal_seal_root"]], "chief-kammi", PREFIX + ":seal")
    status = m.settled_status(client)
    final = {"status": "E4_0_CLOSED_ORIGINAL_SCORE_REPLAY_AND_CUSTODY", "recorded_utc": datetime.now(timezone.utc).isoformat(),
             "terminal_disposition": terminal["terminal_disposition"], "viable_machine": terminal["viable_machine"],
             "custody_seal": seal["root"], "terminal_seal": receipt["terminal_seal_root"], "e4_01_entry_open": False,
             "registered_receipts": len(ids), "primary_exposure_event": exposures[0]["event_id"],
             "journal_head": status["journal_head"], "projection_head": status["projection_head"],
             "report": str(report_path)}
    with (OUT / "LEDGER-RECEIPT.json").open("xb") as stream:
        stream.write(m.canonical(final))
    print(json.dumps(final, indent=2))


if __name__ == "__main__":
    main()
