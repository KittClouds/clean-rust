from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-coordinate-bridge-0b2big-v01")
V3_URL = "http://127.0.0.1:4193/mcp"


def _token() -> str:
    return (Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token").read_text(encoding="utf-8").strip()


def call_v3(tool: str, args: dict, tok: str, req_id: int) -> dict:
    payload = {"jsonrpc": "2.0", "id": req_id, "method": "tools/call", "params": {"name": tool, "arguments": args}}
    req = urllib.request.Request(
        V3_URL,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Authorization": f"Bearer {tok}", "Host": "127.0.0.1:4193", "Content-Type": "application/json"},
    )
    resp = json.loads(urllib.request.urlopen(req, timeout=30).read().decode("utf-8"))
    if "error" in resp:
        raise RuntimeError(f"V3 RPC error on {tool}: {resp['error']}")
    res = resp["result"]
    if res.get("isError"):
        raise RuntimeError(f"V3 tool error on {tool}: {res}")
    return json.loads(res["content"][0]["text"])


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


DELIVERABLES = [
    ("COORDINATE-BRIDGE-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("COMPOSITIONAL-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("PUBLIC-AFFINE-ADAPTER-SPEC.md", "design", "text/markdown"),
    ("EXACT-COORDINATE-PARITY-RECEIPTS.json", "receipt", "application/json"),
    ("ADAPTER-INFORMATION-FIREWALL.json", "receipt", "application/json"),
    ("NOVELTY-AND-POPULATION-ADMISSION-ATLAS.md", "summary", "text/markdown"),
    ("FROZEN-CHECKPOINT-INTEGRITY.json", "receipt", "application/json"),
    ("COORDINATE-BRIDGE-MATCHED-RESULTS.json", "receipt", "application/json"),
    ("COEFFICIENT-REPRESENTATION-TRANSPORT.md", "summary", "text/markdown"),
    ("ACQUIRED-P-CAUSAL-TRANSPORT-ATLAS.md", "summary", "text/markdown"),
    ("BASIS-AND-PRESENTATION-SENSITIVITY.md", "summary", "text/markdown"),
    ("COORDINATE-COMPATIBILITY-RESOURCE-FRONTIER.md", "summary", "text/markdown"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("COORDINATE-BRIDGE-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-coordinate-bridge-0b2big-v01",
            "run_slug": "fpi-00-0b2bi-coordinate-v01",
            "title": "FPI-00 Stage 0B.2B-I-G Public Affine Coordinate Bridge (Decisions A+C, HOLD)",
            "summary": (
                "Executed BOUNDED_PUBLIC_COORDINATE_TRANSPORT_DIAGNOSTIC_ONLY (0 neural fits, 16/16 frozen u300 checkpoints, 54 DEV_CONFIRM "
                "unmaterialized, 37.89/600.0 CPU-s, min_avail_ram=6,963.68 MiB compliant). Reconciled predecessor 0B.2B-I-CM 739.55 MiB breach "
                "(NONCOMPLIANT_TRANSIENT_HOST_RAM_FLOOR) and installed active hard-stop guard. On G1_lex_canonical admitted Cohort_79 (61 TUNE->TRAIN, "
                "18 strict unseen TUNE->TUNE), frozen K_M11 rescues unseen TUNE->TUNE in BOTH seeds (0.6042/0.5868 acc, P_cll=+0.3158/+0.3272, "
                "joint_omega_x=38.89%), whereas G2_scramble (0.3262/0.3582) & all 8 R_* controls (0.327-0.368) stay at chance -> Decision A. "
                "Cross-frame G1 vs G3 sensitivity (40-44% hard agree) & 34-39% joint ceiling support Decision C. HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bi-coordinate-v01-20261203",
            "tags": ["fpi-00", "stage-0b2b-ig", "coordinate-bridge", "decision-a", "decision-c", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_PUBLIC_COORDINATE_TRANSPORT_DIAGNOSTIC_ONLY",
                "qualification": "HOLD",
                "neural_training_executed": False,
                "confirmation_materialized": False,
                "total_cpu_seconds": 37.8907,
                "all_phases_resource_compliant": True,
            },
        },
        tok,
        rid,
    )
    rid += 1
    run_key = run_res["run"]["key"]
    print("RUN_KEY:", run_key)

    arts = []
    prop_key = None
    for fname, aclass, mtype in DELIVERABLES:
        fp = EXP_DIR / fname
        assert fp.exists(), f"Missing: {fp}"
        disk_sha = sha256_file(fp)
        ares = call_v3(
            "research_register_artifact",
            {"run_key": run_key, "path": str(fp), "artifact_class": aclass, "media_type": mtype, "retention_class": "metadata_only", "label": fname},
            tok,
            rid,
        )
        rid += 1
        assert ares["artifact"].get("evidence_sha256") == disk_sha
        ak = ares["artifact"]["key"]
        arts.append({"file": fname, "key": ak, "sha256": disk_sha})
        if fname == "PROPOSED-NEXT-EXPEDITION.md":
            prop_key = ak
        print(f"  ART [{len(arts)}/17] {fname} -> {ak}", flush=True)

    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    design_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-coordinate-bridge-0b2big-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-I-CO Prospective Coordinate-Assisted Streaming & Order Stabilization (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY commission following Decision A+C in Stage 0B.2B-I-G: frozen K_M11 rescues unseen TUNE->TUNE under G1 (0.604/0.587, "
                "P_cll=+0.316/+0.327), yet remains sensitive to lawful basis change (G1 vs G3 40-44% agree), 8-step order decay (39% joint), and "
                "non-streaming support buffering. Execution NOT authorized (HOLD)."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "0b2b-ig", "design-commission", "design-only", "hold"],
            "metadata": {
                "record_role": "design_commission",
                "execution_authorized": False,
                "design_disposition": "PROSPECTIVE_DESIGN_ONLY_HOLD",
                "derived_from_run": run_key,
            },
        },
        tok,
        rid,
    )
    rid += 1
    design_key = design_res.get("key") or (design_res.get("node") or {}).get("key")
    assert design_key
    call_v3("graph_link", {"source_key": run_key, "target_key": design_key, "kind": "produced"}, tok, rid)
    rid += 1
    if prop_key:
        call_v3("graph_link", {"source_key": design_key, "target_key": prop_key, "kind": "produced"}, tok, rid)
        rid += 1
    pred_key = "research:run:fpi-00-compositional-pilot-0b2bicm-v01:fpi-00-0b2bi-compositional-v01:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_key, "kind": "derived_from"}, tok, rid)
    rid += 1

    # Record empirical pain signals
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2bicm-host-ram-excursion-739mib",
            "title": "0B.2B-I-CM violated 2048 MiB avail host RAM floor transiently (739.55 MiB at Fit_R_M01_s20261204)",
            "lesson": "Logging avail_ram_mib without a hard-stop assert allowed 6 fits to proceed across a transient OS host RAM dip. Stage 0B.2B-I-G installed check_resource_guard hard-stop abort.",
            "tags": ["fpi-00", "0b2b-icm", "resource-compliance", "pain_signal"],
            "targets": [pred_key, run_key],
        },
        tok,
        rid,
    )
    rid += 1
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2big-decision-c-basis-and-order-sensitivity",
            "title": "Decision C: Learned K_M11 exhibits strong G1 vs G3 basis dependence (40-44% hard agree) and 34-39% joint ceiling",
            "lesson": "Even though G1 and G3 are mathematically equivalent exact GF(3) frames, frozen K_M11 shifts hard outputs across them (TV=0.297/0.240) and drops 0.069-0.070 TV under support permutation while requiring non-streaming buffering of all 8 operands.",
            "tags": ["fpi-00", "0b2b-ig", "decision-c", "basis-sensitivity"],
            "targets": [run_key],
        },
        tok,
        rid,
    )
    rid += 1

    cons = call_v3("graph_verify_consistency", {}, tok, rid)
    rid += 1
    chk = call_v3("graph_checkpoint", {}, tok, rid)
    print("CONSISTENCY:", cons)
    print("CHECKPOINT:", chk)


if __name__ == "__main__":
    main()
