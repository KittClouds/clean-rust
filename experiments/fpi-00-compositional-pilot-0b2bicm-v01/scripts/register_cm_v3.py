from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-compositional-pilot-0b2bicm-v01")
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
    ("COMPOSITIONAL-PILOT-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("STRUCTURED-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("MATCHED-FACTORIAL-ARCHITECTURE.md", "design", "text/markdown"),
    ("PARAMETER-AND-STATE-CENSUS.json", "receipt", "application/json"),
    ("COMPOSITIONAL-POPULATION-LOCK.json", "receipt", "application/json"),
    ("MODULAR-PROBABILITY-PARITY-RECEIPTS.json", "receipt", "application/json"),
    ("GRADIENT-AND-INFORMATION-INTEGRITY.json", "receipt", "application/json"),
    ("FACTORIAL-TRAINING-TRAJECTORIES.jsonl", "log", "application/x-ndjson"),
    ("MILESTONE-CHECKPOINT-INTEGRITY.json", "receipt", "application/json"),
    ("CANONICAL-ARBITRARY-GENERALIZATION-ATLAS.md", "summary", "text/markdown"),
    ("COEFFICIENT-RECOVERY-AND-EXECUTION-ATLAS.md", "summary", "text/markdown"),
    ("ORACLE-VERSUS-ACQUIRED-EXECUTION-REPORT.md", "summary", "text/markdown"),
    ("FACTORIAL-MECHANISM-CONTRASTS.md", "summary", "text/markdown"),
    ("ACQUIRED-P-CAUSAL-ATLAS.md", "summary", "text/markdown"),
    ("PARTIAL-IDENTIFICATION-NEGATIVE-CONTROLS.md", "summary", "text/markdown"),
    ("COMPOSITIONAL-TRANSFORMATION-ANATOMY.md", "summary", "text/markdown"),
    ("COMPOSITIONAL-PILOT-MATCHED-RESULTS.json", "receipt", "application/json"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("COMPOSITIONAL-PILOT-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-compositional-pilot-0b2bicm-v01",
            "run_slug": "fpi-00-0b2bi-compositional-v01",
            "title": "FPI-00 Stage 0B.2B-I-CM Compositional Acquisition Pilot (Decisions B+C+D on K, F on R; HOLD)",
            "summary": (
                "Executed BOUNDED_COMPOSITIONAL_ACQUISITION_TRAIN_TUNE_ONLY (16 fits x 300 updates = 4,800 updates, 1,065.91/2,800.0 CPU-s, "
                "54 DEV_CONFIRM unmaterialized). On Branch K (canonical+3 randomized), K_M11 (conv3 readout + 0.20 aux coeff) acquires "
                "unseen DEV_TUNE_K in both seeds (0.6343/0.5515 acc, 0.7285/0.8119 CLL, 44.4%/33.3% joint omega, P_cll=+0.3697/+0.2868 nats, "
                "CI-B drops joint omega to 0), whereas K_M10 (no aux, 0.4149/0.3252) & K_M01 (orig out_head, 0.3947/0.3941 vs 96-100% b) fail "
                "screens -> Decisions B & D. Critically, K_M11 fails arbitrary TUNE_R (0.3328/0.3374) & all 8 Branch R fits stay at chance "
                "(0.3247-0.3403) -> Decisions C & F. Qualification: HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bi-compositional-v01-20261203",
            "tags": ["fpi-00", "stage-0b2b-icm", "compositional-acquisition", "decision-b", "decision-c", "decision-d", "decision-f", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_COMPOSITIONAL_ACQUISITION_TRAIN_TUNE_ONLY",
                "qualification": "HOLD",
                "confirmation_materialized": False,
                "total_cpu_seconds": 1065.9064,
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
        print(f"  ART [{len(arts)}/22] {fname} -> {ak}")

    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    design_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-compositional-pilot-0b2bicm-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-I-EL Prospective Elimination & Arbitrary-Basis Commission (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY commission following Stage 0B.2B-I-CM (K_M11 reaches 0.634/0.552 on canonical K via P, yet fails TUNE_R "
                "and all 8 Branch R models remain at chance 0.325-0.340). Proposes arbitrary-basis public constraint transformation / "
                "incremental GF(3) elimination study + canonical permutation stabilization. Execution NOT authorized (HOLD)."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "0b2b-icm", "design-commission", "design-only", "hold"],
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
    pred_key = "research:run:fpi-00-structured-acq-0b2bis-v01:fpi-00-0b2bi-structured-v01:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_key, "kind": "derived_from"}, tok, rid)
    rid += 1

    # Record empirical pain signals
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2bicm-decision-cf-arbitrary-basis-failure",
            "title": "Decision C+F: Compositional + Aux (M11) acquires canonical Branch K yet fails completely on arbitrary Branch R",
            "lesson": "K_M11 hits 0.634/0.552 on unseen TUNE_K via acquired P (P_cll=+0.370/+0.287), yet drops to 0.333/0.337 on arbitrary TUNE_R, and all 8 models trained on Branch R remain at 0.325-0.340 chance. Arbitrary GF(3) elimination does not emerge over 300 updates without explicit constraint transformation.",
            "tags": ["fpi-00", "0b2b-icm", "decision-c", "decision-f"],
            "targets": [run_key],
        },
        tok,
        rid,
    )
    rid += 1
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2bicm-decision-bd-saddle-and-native-head",
            "title": "Decision B+D: conv3 query-only (M10) stalls near uniform saddle while native out_head (M01) blocks recovered b/omega",
            "lesson": "Without lambda_aux=0.20, K_M10 hits 0.415/0.325 (40x weaker init w_e grad at [1/3,1/3,1/3]); with aux only, K_M01 recovers 96-100% b in C_omega yet linear out_head stalls at 0.395/0.394.",
            "tags": ["fpi-00", "0b2b-icm", "decision-b", "decision-d"],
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
    (Path(r"D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01") / "v3_reg_receipt.json").write_text(
        json.dumps({"run_key": run_key, "design_key": design_key, "artifacts": arts, "consistency": cons, "checkpoint": chk}, indent=2),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
