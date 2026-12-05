"""Seal bounded E4-01 inheritance/partition uses; no execution authority."""
import json
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

OUT = m.HERE / "inbox/20261019/e4-01-inheritance-ruling-v1"
PREFIX = "chief-e4-01-inheritance-ruling-20261019-v1"
LAB = Path(r"C:\Users\shuga\.codex\worktrees\e4-0-contract-work\clean-rust\experiments\fas-frozen-observer-bundle-engineering-v01")
REGISTER = m.INFRA.parent / "docs/frozen-fabrique-program-execution-register-20261019.md"


def save(name, value):
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(m.canonical(value))
    return path


def main():
    m.require(not OUT.exists(), "create-only inheritance ruling already exists")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    before = m.settled_status(client)
    m.require(before["flight_gate"] == "OPEN" and before["acceptance_identity"] == m.ACCEPTANCE, "acceptance changed")
    journal = m.follow_metadata()
    catalog = {r["payload"]["artifact_id"]: r["payload"] for r in journal["records"] if r["type"] == "ArtifactRegistered"}
    exposures = [r for r in journal["records"] if r["type"] == "ExposureOpened" and r["payload"].get("run_id") == m.old.RUN]
    m.require(len(exposures) == 1 and exposures[0]["payload"]["panel_id"] == m.old.PANEL, "E4 exposure accounting changed")
    inventory = m.strict_json((m.HERE / "inbox/20260927/E4-0-STATIC-INPUT-INVENTORY-v1.json").read_bytes())
    bridge = m.strict_json((m.HERE / "inbox/20260927/E4-0-INHERITANCE-BRIDGE-v1.json").read_bytes())
    terminal_path = m.HERE / "inbox/20261019/e4-0-terminal-execution-v2/E4-0-TERMINAL-DISPOSITION-v1.json"
    terminal = m.strict_json(terminal_path.read_bytes())
    close = m.strict_json((m.HERE / "inbox/20261019/e4-0-terminal-closeout-v1/LEDGER-RECEIPT-v2.json").read_bytes())
    prior = m.strict_json((m.HERE / "inbox/20261019/e4-01-entry-reconciliation-v1/LEDGER-RECEIPT-v1.json").read_bytes())
    replay_inputs = m.strict_json((m.HERE / "inbox/20261019/e4-0-terminal-execution-v2/REPLAY-INPUTS.json").read_bytes())
    native = m.strict_json((m.HERE / "inbox/20261019/e4-0-telemetry-refreeze-v1/KAMMI-LOCAL-EXECUTION-telemetry-v02.json").read_bytes())
    m.require(terminal["viable_machine"] and terminal["independent_replay"] == "PASS", "terminal not qualified")
    OUT.mkdir(parents=True, exist_ok=False)
    members = []

    def add(role, entry, category, uses):
        artifact_id = entry.get("artifact_id") or entry["sha256"]
        if not artifact_id.startswith("sha256:"):
            artifact_id = "sha256:" + artifact_id
        path, count = Path(entry["path"]), entry["bytes"]
        if artifact_id not in catalog:
            result = client.import_local_file(path, expected_sha256=artifact_id, expected_bytes=count,
                       kind="e4-01-inherited-" + category, actor="chief-kammi", request_id=PREFIX + ":inherit:" + role)
            m.require(result["artifact_id"] == artifact_id, "import identity differs")
        else:
            m.require(catalog[artifact_id]["byte_count"] == count, "registered size differs")
        members.append({"role": role, "artifact_id": artifact_id, "bytes": count, "location": str(path),
                        "classification": category, "permitted_uses": uses,
                        "location_is_not_identity": True, "execution_requires_fresh_location_hash_verification": True})

    metadata_roles = ["e4_contract", "e4_contract_seal_manifest", "e4_contract_audit", "e1_audit", "e2_audit", "e3_audit",
                      "population_seal", "population_audit", "representation_abi", "model_manifest", "tokenizer_manifest", "e3_bundle"]
    for role in metadata_roles:
        add(role, inventory["artifacts"][role], "frozen-metadata", ["identity_binding", "contract_preparation", "historical_provenance"])
    for role in ("population_inputs", "population_rows"):
        add(role, inventory["artifacts"][role], "evaluation-reserved",
            ["identity_binding", "archive_custody", "conditional_locked_terminal_comparison_only_after_contract_and_grant"])
    for entry in replay_inputs["inputs"]:
        path = Path(entry["path"])
        if path.parent.name == "e3-v02" and path.suffix == ".f32le":
            add("frozen_head_" + path.name, entry, "frozen-observer-parameter", ["identity_binding", "inherit_unchanged_only"])
        elif path.name == "e3-v02-seal.json":
            add("e3_bundle_seal", entry, "frozen-metadata", ["identity_binding", "historical_provenance"])
        elif path.name == "V1_FINAL_POSITION.f32le":
            add("e4_fresh_feature_cache", entry, "evaluation-reserved", ["identity_binding", "archive_custody", "conditional_locked_terminal_use_only_after_contract_and_grant"])
        elif path.parent.name == "score":
            aggregate = path.name in {"metrics-v01.json", "terminal-receipt-v01.json", "stage-seal-v01.json", "label-open-receipt-v01.json"}
            add("e4_original_score_" + path.name, entry, "spent-result",
                ["historical_provenance", "aggregate_result_and_operational_measurement_review"] if aggregate else ["identity_binding", "archive_custody_only"])
    for entry in native["source_files"]:
        if Path(entry["path"]).name in {"e3-score-v02.json", "e3-score-v02-seal.json"}:
            add("fit_contract_" + Path(entry["path"]).name, entry, "frozen-metadata", ["identity_binding", "contract_preparation"])
    for role, path in [("e4_terminal_disposition", terminal_path),
                       ("existing_e4_01_plan", LAB / "plans/E4-01-PLAN-v02.md"),
                       ("parity_operational_measurements", Path(replay_inputs["feature_cache_path"]).parent.parent / "parity/parity-receipt-v01.json"),
                       ("extraction_operational_measurements", Path(replay_inputs["feature_cache_path"]).parent / "feature-extraction-receipt-v01.json")]:
        # These small public receipts may be read; no predictions, labels, cache
        # bodies, parameter tensors, tokenizer or model are executed here.
        data = path.read_bytes()
        add(role, {"path": str(path), "artifact_id": m.raw_id(data), "bytes": len(data)},
            "frozen-metadata", ["historical_provenance", "contract_preparation", "aggregate_operational_measurement_review"])
    protected = bridge["stages"][0]["protected_members_not_opened"]
    ruling = {"schema": "CHIEF_E4_01_INHERITANCE_AND_PARTITION_RULING_V1", "recorded_utc": datetime.now(timezone.utc).isoformat(),
        "status": "INHERITANCE_SEALED_CONTRACT_PREPARATION_ONLY", "scientific_contract": m.SCIENTIFIC,
        "e4_terminal_seal": close["terminal_seal"], "library_acceptance": m.ACCEPTANCE,
        "members": members, "member_role_count": len(members),
        "unique_direct_artifact_count": len({r["artifact_id"] for r in members}),
        "authority_scope": "Only listed role-specific uses; ancestry membership never grants access or scientific eligibility",
        "external_assets": {"model_and_tokenizer_blobs": "Exact identities inherited through registered ABI/asset manifests, not imported or rehashed as blobs by this ruling. Full byte preflight required before separately granted loading.",
                            "model_revision": "7453bca97ca1e67754c4035a4b4c584e1c9dd725"},
        "partition_ruling": {
            "opened_primary": {"state": "SPENT", "exposure_event": exposures[0]["event_id"],
                "allowed": ["historical qualification provenance", "aggregate engineering-floor context"],
                "prohibited": ["training", "development", "candidate selection", "fresh or blind terminal claim", "new case-level analysis or rescoring without separate authority"]},
            "template_joint": {"state": "ESCROWED", "declared_identity_only": next(p for p in protected if p["artifact_id"] == "E4_TEMPLATE_JOINT_ESCROW_LABELS_V01"),
                "permitted_future_role": "Terminal-only transfer comparison after prospective engineering contract, locked candidates and a separate exact exposure/execution grant",
                "current_access": "NONE; no open, copy, parse, exploratory analysis or target-derived design"},
            "inherited_population_cache": {"state": "RESERVED_EVALUATION_NOT_DEVELOPMENT", "allowed_now": "Identity/shape/stratum metadata and sealed aggregate history only; no row-body inspection or model execution for preparation"},
            "future_development": "Must be separately identified and disjoint from inherited terminal identities; scope/budget sealed before any construction or contact",
            "fresh_terminal": "Required for a fresh independent E4-01 claim; may be waived only by choosing an explicitly limited inherited locked-transfer comparison, never relabeling spent primary as fresh"},
        "frozen_machine_constraints": ["Five E3 heads/scalers, feature surface, thresholds and original fit population unchanged", "No new architecture or rescue refit", "Source arms only under the future bounded contract"],
        "fabrique_next": "Freeze intended operation, numerical engineering floors, source/interface budgets, development/terminal split and terminal-claim scope; use existing plan, no acknowledgements-only planning memo",
        "entry_state": "OPEN_FOR_CONTRACT_PREPARATION_ONLY", "e4_01_execution_open": False,
        "operational_grants_issued": False, "protected_bodies_read": False, "model_execution": False,
        "supersedes_for_partition_ruling_only": prior["reconciliation_artifact"]}
    ruling_path = save("INHERITANCE-AND-PARTITION-RULING-v1.json", ruling)
    for role, path in [("ruling", ruling_path), ("source", Path(__file__))]:
        result = client.register_file(path, "chief-e4-01-inheritance-ruling", "chief-kammi", PREFIX + ":artifact:" + role)
        m.require(result["artifact_id"] == m.raw_id(path.read_bytes()), "ruling registration differs")
        if role == "ruling": ruling_id = result["artifact_id"]
    ids = list(dict.fromkeys([r["artifact_id"] for r in members] + [ruling_id, m.raw_id(Path(__file__).read_bytes())]))
    seal = client.create_seal(ids, [close["custody_seal"], prior["program_record_seal"]], "chief-kammi", PREFIX + ":seal")
    lineage = client.lineage(seal["root"])
    m.require(set(ids).issubset(set(lineage["closure"])), "inheritance seal membership differs")
    after_journal = m.follow_metadata()
    m.require([r["event_id"] for r in after_journal["records"] if r["type"] == "ExposureOpened"] ==
              [r["event_id"] for r in journal["records"] if r["type"] == "ExposureOpened"], "exposure state changed during metadata-only ruling")
    status = m.settled_status(client)
    receipt = {"status": ruling["status"], "ruling_artifact": ruling_id, "inheritance_seal": seal["root"],
               "member_roles": len(members), "unique_inherited_artifacts": len(set(r["artifact_id"] for r in members)),
               "entry_state": ruling["entry_state"], "e4_01_execution_open": False,
               "journal_head": status["journal_head"], "projection_head": status["projection_head"]}
    save("LEDGER-RECEIPT-v1.json", receipt)
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
