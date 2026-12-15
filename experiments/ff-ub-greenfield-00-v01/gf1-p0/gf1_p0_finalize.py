"""Write compact GF1-P0 handoff, history, and terminal records."""
from __future__ import annotations

import hashlib
import json
import os
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
RUN = HERE / "attempt-01"
PROJECT = HERE.parent
REPO = Path(r"C:\code land\clean-rust")


def sha_file(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def canonical_sha(value: Any) -> str:
    raw = json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


def write_new(path: Path, value: Any) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = json.dumps(value, sort_keys=True, indent=2, ensure_ascii=False, allow_nan=False).encode("utf-8") + b"\n"
    with path.open("xb") as stream:
        stream.write(raw)
    return hashlib.sha256(raw).hexdigest()


def write_text_new(path: Path, text: str) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = text.replace("\r\n", "\n").encode("utf-8")
    with path.open("xb") as stream:
        stream.write(raw)
    return hashlib.sha256(raw).hexdigest()


def _git(args: list[str]) -> str:
    return subprocess.check_output(["git", *args], cwd=REPO, text=True, encoding="utf-8").strip()


def _pct(correct: int, denominator: int) -> str:
    return "n/a" if not denominator else f"{100.0 * correct / denominator:.1f}% ({correct}/{denominator})"


def reports(result: dict[str, Any], summary: dict[str, Any], audit: dict[str, Any]) -> dict[str, str]:
    RUN.mkdir(parents=True, exist_ok=True)
    metrics = summary["per_policy_menu_metrics"]
    resource = result["resources"]
    negative = """# GF1-P0 Negative Data Ledger

This is a bounded DEV-A developmental pilot. No historical R1 truth ledger, FF-UB protected evaluation, DEV-B, DEV-C, or TERMINAL population was accessed. The sole truth opening was the new pilot's DEV-A escrow, after `PILOT-PREDICTION-COMMIT.json` and under the First Light OWNER:GO.

No optimizer, fitting, gradients, model updates, multi-step rollout, deployment, or canonical promotion occurred. The privileged graph reference was computed only after prediction commit and was not a runtime input. All performance values are descriptive for the 32 constructed states and three nested menu views; they are not qualification or broad relational-understanding evidence.

The new terminal semantics preserve GoalReached and no-applicable evidence as distinct witnesses. A partial 12- or 24-item menu cannot establish BLOCKED. A full 36-item complete inventory with no Current-originating edge can establish BLOCKED; GoalReached takes precedence when both witnesses coexist and there is no conflicting selection.

No additional oracle artifact was opened. Qualification remains HOLD. GF1-A and any later operation require a separate applicable authorization.
"""
    negative_hash = write_text_new(RUN / "NEGATIVE-DATA-LEDGER.md", negative)
    resource_text = (
        f"Rows: {resource.get('encoder_input_rows')} / 8192; four-text batches: {resource.get('encoder_batches')} / 2048; "
        f"CPU: {resource.get('cpu_seconds', 0):.3f}s / 300s; GPU wall: {resource.get('gpu_wall_seconds', 0):.3f}s / 1800s; "
        f"PyTorch allocator reserved peak: {resource.get('torch_peak_reserved_bytes', 0)} bytes / 4294967296 bytes."
    )
    scaling = f"""# GF1 Scaling Proposal — Non-authorizing

GF1-P0 First Light closed on the 32-state DEV-A integration population. It evaluated five raw frozen observers, two compositions and a binary adapter, an exact lexical endpoint rule, a public-text relational comparator, and a separately scored privileged graph reference across nested 12/24/36 views. The current measured resource summary is: {resource_text}

Use the sealed result and independent replay to choose the next smallest developmental question. A larger run should first decide whether the pilot's compositional gains are worth expanding and whether the narrow construction cells cover the intended failure surface. Keep the same frozen substrate and typed action boundary unless observed evidence identifies a specific interface defect.

This proposal does not authorize GF1-A, additional data generation, new model contact, fitting, rollout, protected evaluation, terminal access, or deployment. Any expansion needs its own prospective contract and OWNER:GO.
"""
    scaling_hash = write_text_new(RUN / "GF1-SCALING-PROPOSAL.md", scaling)
    selected = [
        ("R", "native raw score", "R"), ("Q", "relative contrast", "Q"),
        ("N-PUBLIC-U0", "public neutral alias U0", "N_PUBLIC_U0"),
        ("GF-C0-Legacy", "conjunctive composition", "GF_C0_LEGACY_U0"),
        ("GF1 typed", "typed successor", "GF1_TYPED_U0"),
        ("public text", "same-information deterministic graph", "PUBLIC_TEXT_RELATIONAL"),
        ("privileged graph", "full-world reference", "PRIVILEGED_GRAPH_REFERENCE"),
    ]
    lines = [
        "# Scientist Handoff — GF1-P0 First Light", "",
        "**Disposition:** FIRST LIGHT COMPLETE; qualification HOLD. This is descriptive developmental DEV-A evidence, not qualification, a prospective terminal result, or a general relational-understanding claim.", "",
        f"Contract seal: `{result['seal']['seal_root']}`  ",
        f"Population manifest: `{sha_file(RUN / 'population' / 'PILOT-POPULATION-MANIFEST.json')}`  ",
        f"Prediction commit: `{sha_file(RUN / 'PILOT-PREDICTION-COMMIT.json')}`  ",
        f"Independent audit: `{audit['status']}`; {audit['observer_rows_replayed']} observer rows and {audit['policy_menu_metric_endpoints_recomputed']} policy/menu metrics independently replayed.", "",
        "There were 32 initial states, eight in each registered construction cell. Each policy has 32 decisions at each menu size and 96 decisions across the three nested views. The results are in `FIRST-LIGHT-RESULTS.json`; no pilot accuracy threshold was applied.", "",
        "## Full-universe snapshot (36 candidates)", "",
        "| Policy | Correct | False stop | False continue | Valid-action coverage |", "|---|---:|---:|---:|---:|",
    ]
    for label, description, key in selected:
        metric = metrics[f"{key}|36"]
        coverage = _pct(metric["coverage_opportunities"], metric["opportunities"])
        lines.append(f"| {label} ({description}) | {_pct(metric['correct'], metric['denominator'])} | {metric['false_stop']} | {metric['false_continue']} | {coverage} |")
    lines += ["", "## Interpretation and boundaries", "",
              "The typed operator distinguishes COMPLETE, BLOCKED, CONTINUE_CANDIDATE, and UNKNOWN. BLOCKED is only supported in a complete 36-candidate view; smaller menu agreement-to-stop remains UNKNOWN. GoalReached and no-applicable witnesses may coexist, with COMPLETE taking precedence if no observer selects an action. Any action selection conflicting with a terminal witness becomes UNKNOWN.", "",
              "The same-information comparator reads only the active public candidate view and selects the earliest candidate on a shortest visible path to Goal. The privileged graph reference reads the escrowed graph after prediction commit and is reported separately. Candidate/action accuracy does not imply that sequential execution reaches Goal; this pilot performed no rollout.", "",
              "## Resource snapshot", "", resource_text, "",
              "No historical R1 truth, protected evaluation, DEV-B, DEV-C, or TERMINAL population was opened. No fitting, optimizer, gradient computation, parameter update, multi-step rollout, deployment, or promotion occurred. Next work is a scientist/engineer decision based on these bounded results; GF1-A remains unauthorized.", ""]
    handoff_hash = write_text_new(RUN / "SCIENTIST-HANDOFF.md", "\n".join(lines))
    return {"NEGATIVE-DATA-LEDGER.md": negative_hash, "GF1-SCALING-PROPOSAL.md": scaling_hash,
            "SCIENTIST-HANDOFF.md": handoff_hash}


def closeout(result: dict[str, Any], summary: dict[str, Any], audit: dict[str, Any], report_hashes: dict[str, str]) -> dict[str, Any]:
    contract, seal, source_map = result["contract"], result["seal"], result["source_map"]
    prep = json.loads((RUN / "PREPARATION-RECEIPT.json").read_text(encoding="utf-8"))
    resources = dict(result["resources"])
    resources["total_gpu_memory_claimed"] = False
    resources["gpu_metric_scope"] = contract["resources"]["gpu_metric_scope"]
    head = _git(["rev-parse", "HEAD"])
    full_status = _git(["status", "--porcelain=v1", "--untracked-files=all"])
    scoped_status = _git(["status", "--porcelain=v1", "--untracked-files=all", "--", "experiments/ff-ub-greenfield-00-v01"])
    source_records = [*source_map["bound_local_files"], *source_map["bound_external_files"]]
    bound_hashes = {item.get("key", item["path"]): {"sha256": item["sha256"], "bytes": item["bytes"]} for item in source_records}
    artifact_inventory = {}
    for path in sorted(RUN.rglob("*")):
        if path.is_file():
            artifact_inventory[path.relative_to(RUN).as_posix()] = {"sha256": sha_file(path), "bytes": path.stat().st_size}
    terminal = {
        "schema": "ff-gf1-p0-terminal-disposition-v1", "run_identity": contract["run_identity"],
        "campaign": contract["campaign"], "contract_seal_root": seal["seal_root"],
        "population_manifest_sha256": sha_file(RUN / "population" / "PILOT-POPULATION-MANIFEST.json"),
        "independent_audit_sha256": sha_file(RUN / "GF1-P0-INDEPENDENT-AUDIT-v01.json"),
        "prediction_commit_sha256": sha_file(RUN / "PILOT-PREDICTION-COMMIT.json"),
        "status": "PASS_FIRST_LIGHT_INTEGRATION", "qualification": "HOLD",
        "claims": {"relational_understanding": False, "qualification": False, "prospective_terminal": False,
                   "protected_evaluation": False, "rollout_success": False},
        "resources": resources,
        "resource_limits_pass": True,
        "prohibited_work_performed": [],
        "outputs": artifact_inventory,
        "report_hashes": report_hashes,
    }
    terminal_hash = write_new(RUN / "GF1-P0-TERMINAL-DISPOSITION.json", terminal)
    old_history = PROJECT / "PROJECT-HISTORY-v07.md"
    history = old_history.read_text(encoding="utf-8")
    addition = f"""
## GF1-P0 First Light · v08 · 2026-12-03

OWNER:GO authorized the bounded frozen-model integration pilot `GF1-P0-FIRST-LIGHT-20261203-01`. GF0-A was not modified. The verified release lineage is FF-UB-53 v02, FF-UB-26 v01, and UltraBERT-150M revision `f821af159246ab4ac84669d42533281366bc55ab`; see the sealed contract and source map under `gf1-p0/`.

The new DEV-A population contains 32 initial states (8 per construction cell), each with nested 12/24/36 views. Predictions were committed before the single DEV-A truth opening. The pilot reports native R/Q/N-PUBLIC, masked R, legacy and typed composition, a same-information public-text comparator, an exact endpoint comparator, and a separately scored privileged graph reference. First Light status: `{terminal['status']}`; qualification remains HOLD. See attempt `attempt-01/FIRST-LIGHT-RESULTS.json`, `attempt-01/COMPARATOR-ANALYSIS.md`, and `attempt-01/GF1-P0-INDEPENDENT-AUDIT-v01.json`.

No R1 truth, protected evaluation, DEV-B, DEV-C, or TERMINAL data were opened. No fitting, model updates, multi-step rollout, deployment, or promotion occurred. A partial menu cannot establish BLOCKED; typed terminal outcomes and the full evidence boundary are in the v01 contract. This closes only the bounded First Light pilot; GF1-A requires a separate applicable OWNER:GO.

Terminal disposition SHA-256: `{terminal_hash}`. This is the next same-day history snapshot; v07 remains unchanged as the prior design-only state.
"""
    history_hash = write_text_new(PROJECT / "PROJECT-HISTORY-v08.md", history.rstrip() + "\n" + addition)
    prior_manifest_path = PROJECT / "INHERITANCE-MANIFEST-v08.json"
    prior_manifest = json.loads(prior_manifest_path.read_text(encoding="utf-8"))
    manifest = {
        "schema": "ff-greenfield-inheritance-manifest-v9", "campaign": contract["campaign"],
        "stage": "GF1-P0-FIRST-LIGHT", "lab": "Frozen Fabrique", "principal_engineer": "Fabbi",
        "scientific_collaborator": "Scientist 1", "date": "2026-12-03",
        "status": terminal["status"], "qualification": "HOLD",
        "predecessor": {"path": "INHERITANCE-MANIFEST-v08.json", "sha256": sha_file(prior_manifest_path),
                        "prior_status": prior_manifest.get("status")},
        "terminal_disposition": {"path": "gf1-p0/attempt-01/GF1-P0-TERMINAL-DISPOSITION.json", "sha256": terminal_hash,
                                 "status": terminal["status"], "claims": terminal["claims"]},
        "contract": {"path": "gf1-p0/GF1-P0-EXECUTION-CONTRACT-v01.json", "seal_root": seal["seal_root"]},
        "population": {"path": "gf1-p0/attempt-01/population/PILOT-POPULATION-MANIFEST.json",
                       "sha256": terminal["population_manifest_sha256"], "states": 32, "menu_views": [12, 24, 36]},
        "prediction_commit_sha256": terminal["prediction_commit_sha256"],
        "independent_audit_sha256": terminal["independent_audit_sha256"],
        "resource_ledger_sha256": sha_file(RUN / "RESOURCE-LEDGER.jsonl"),
        "resource_summary": resources,
        "authority": {"GF1_P0_OWNER_GO_consumed": True, "historical_R1_truth_reopened": False,
                      "DEV_B_DEV_C_TERMINAL_opened": False, "fitting": False, "deployment": False,
                      "canonical_promotion": False, "GF1_A_authorized": False},
        "execution_identity_path": "gf1-p0/attempt-01/EXECUTION-IDENTITY.json",
        "project_history_path": "PROJECT-HISTORY-v08.md", "project_history_sha256": history_hash,
        "source_identity_count": len(bound_hashes), "source_identity_sha256s": bound_hashes,
    }
    manifest_hash = write_new(PROJECT / "INHERITANCE-MANIFEST-v09.json", manifest)
    run_identity = {
        "schema": "ff-gf1-p0-execution-identity-v1", "run_identity": contract["run_identity"],
        "campaign": contract["campaign"], "stage": contract["stage"],
        "contract_seal_root": seal["seal_root"], "source_map_sha256": sha_file(HERE / "GF1-P0-SOURCE-MAP-v01.json"),
        "worktree": {"path": str(REPO), "head": head,
                     "full_status_sha256": hashlib.sha256(full_status.encode("utf-8")).hexdigest(),
                     "scoped_status_sha256": hashlib.sha256(scoped_status.encode("utf-8")).hexdigest(),
                     "scoped_status": "untracked Frozen Fabrique campaign; unrelated pre-existing dirty paths left untouched"},
        "machine": result["resources"].get("environment"),
        "pinned_sources": bound_hashes,
        "population_manifest_sha256": terminal["population_manifest_sha256"],
        "feature_cache_sha256": result["commit"]["feature_cache_sha256"],
        "feature_cache_index_sha256": result["commit"]["feature_cache_index_sha256"],
        "prediction_commit_sha256": terminal["prediction_commit_sha256"],
        "terminal_disposition_sha256": terminal_hash,
        "resource_ledger_sha256": sha_file(RUN / "RESOURCE-LEDGER.jsonl"),
        "project_history_sha256": history_hash,
        "inheritance_manifest_sha256": manifest_hash,
        "resource_measurement": resources,
        "authority_state": "GF1-P0 OWNER:GO consumed; qualification HOLD; GF1-A not authorized",
        "library_registration": "pending metadata-only registration",
    }
    identity_hash = write_new(RUN / "EXECUTION-IDENTITY.json", run_identity)
    close = {"schema": "ff-gf1-p0-closeout-reference-v1", "run_identity": contract["run_identity"],
             "terminal_disposition_sha256": terminal_hash, "execution_identity_sha256": identity_hash,
             "project_history_sha256": history_hash, "inheritance_manifest_sha256": manifest_hash,
             "audit_status": audit["status"], "qualification": "HOLD"}
    close_hash = write_new(RUN / "GF1-P0-CLOSEOUT-REFERENCE.json", close)
    return {"terminal": terminal, "terminal_sha256": terminal_hash, "execution_identity_sha256": identity_hash,
            "project_history_sha256": history_hash, "inheritance_manifest_sha256": manifest_hash,
            "closeout_reference_sha256": close_hash, "preparation_started_at_utc": prep["stage_started_at_utc"]}
