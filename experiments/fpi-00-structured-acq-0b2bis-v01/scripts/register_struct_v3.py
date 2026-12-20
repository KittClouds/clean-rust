from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-structured-acq-0b2bis-v01")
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
    ("STRUCTURED-ACQUISITION-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("DIVERSITY-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("EXACT-AFFINE-OBSERVATION-ALGEBRA.md", "artifact", "text/markdown"),
    ("CANONICAL-AND-ARBITRARY-SUPPORT-ATLAS.md", "summary", "text/markdown"),
    ("MODULAR-CHARACTER-EXECUTION-RECEIPTS.json", "receipt", "application/json"),
    ("JOINT-POSTERIOR-AND-DEPENDENCY-WITNESSES.md", "summary", "text/markdown"),
    ("STRUCTURED-PUBLIC-TWIN-RECEIPTS.json", "receipt", "application/json"),
    ("INHERITED-LAW-CONSTRUCTIVE-REACHABILITY.md", "summary", "text/markdown"),
    ("FAST-WEIGHT-REACHABILITY-RECEIPTS.json", "receipt", "application/json"),
    ("STORAGE-VERSUS-ACQUISITION-ATLAS.md", "summary", "text/markdown"),
    ("COMPUTATIONAL-INTERFACE-COMPATIBILITY.md", "summary", "text/markdown"),
    ("STRUCTURED-REFERENCE-AND-RESOURCE-FRONTIER.md", "summary", "text/markdown"),
    ("PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md", "design", "text/markdown"),
    ("PROSPECTIVE-LEARNED-PILOT-RESOURCE-ESTIMATE.json", "receipt", "application/json"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("STRUCTURED-ACQUISITION-DISPOSITION.json", "receipt", "application/json"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-structured-acq-0b2bis-v01",
            "run_slug": "fpi-00-0b2bi-structured-v01",
            "title": "FPI-00 Stage 0B.2B-I-S Structured Acquisition Mathematics & Constructive Reachability (Outcomes A-E, HOLD)",
            "summary": (
                "Executed BOUNDED_STRUCTURED_ACQUISITION_MATHEMATICS_ONLY (19.7187/600.0 CPU-s, 0 fits, DEV_CONFIRM unmaterialized). "
                "Gate 00 verified 30/30 milestone ckpts & 4,000-template pool (0 diag overlap). Gates 01-03 proved 243/243 bijection, "
                "1,350 DEV_TRAIN worlds (21,600 queries) 0 GF(3)-vs-enum disagreements, 243/243 canonical basis recovery, and 19,683/19,683 "
                "complex128/real2d character parity (Outcome B). Gate 04 verified chi(q) DFT (2.22e-16) and w0+w1 / w0+b coupling where "
                "independent marginals fail (1.0986 vs 0.0 NLL, Outcome C). Gate 05 verified canonical orthogonal P_n reachability under "
                "unchanged apply_P_delta_update with privileged (W_e,b_e,W_g) to 2.396e-8 (135/135 rules, Outcome A) while repeated/non-orth/"
                "clip boundaries motivate Outcome E & native interface gap Outcome D. Designed 2x2 matched pilot (DESIGN_ONLY, HOLD)."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bi-structured-v01-20261203",
            "tags": ["fpi-00", "stage-0b2b-is", "structured-acquisition", "gf3", "character-dft", "constructive-reachability", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_STRUCTURED_ACQUISITION_MATHEMATICS_ONLY",
                "qualification": "HOLD",
                "neural_training_executed": False,
                "confirmation_materialized": False,
                "total_cpu_seconds": 19.7187,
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
        assert fp.exists(), f"Missing deliverable: {fp}"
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
        if fname == "PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md":
            prop_key = ak
        print(f"  ART [{len(arts)}/18] {fname} -> {ak}")

    prop_fp = EXP_DIR / "PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md"
    design_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-structured-acq-0b2bis-v01:proposed-matched-learned-architecture",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-II Prospective 2x2 Matched Learned Architecture Commission (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY commission specifying a 2x2 factorial learned comparison (A0 original vs A1 modular character readout "
                "x B0 query-only vs B1 offline coeff/chi auxiliary supervision) with canonical B0 vs arbitrary B2 branch and isolated "
                "oracle-decoder control. Execution NOT authorized (HOLD)."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "0b2b-is", "design-commission", "design-only", "hold"],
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
    assert design_key, f"Unexpected upsert return: {design_res}"
    call_v3("graph_link", {"source_key": run_key, "target_key": design_key, "kind": "produced"}, tok, rid)
    rid += 1
    if prop_key:
        call_v3("graph_link", {"source_key": design_key, "target_key": prop_key, "kind": "produced"}, tok, rid)
        rid += 1
    pred_run_key = "research:run:fpi-00-rule-diversity-0b2bid-v01:fpi-00-0b2bi-diversity-v01:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_run_key, "kind": "derived_from"}, tok, rid)
    rid += 1

    # Record structured math pain signals cleanly
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2bis-independent-marginals-fail",
            "title": "Independent parameter marginals fail on coupled GF(3) affine constraints (Outcome C)",
            "lesson": "Both w0+w1 == 0 mod 3 (rule 14) and w0+b == 0 mod 3 (rule 83) keep all single-coefficient marginals uniform while uniquely pinning queries; factorized posteriors suffer 1.0986 nat error vs 0.0 for exact joint character chi(q).",
            "tags": ["fpi-00", "0b2b-is", "outcome-c", "dependency"],
            "targets": [run_key],
        },
        tok,
        rid,
    )
    rid += 1
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2bis-native-interface-and-crosstalk",
            "title": "Canonical P_n label storage is not direct modular execution and breaks under repeated/non-orthogonal writes (Outcomes D & E)",
            "lesson": "Privileged (W_e, b_e, W_g) stores orthogonal canonical support labels in P_n (2.40e-8), yet requires an external GF(3) decoder/evaluator, breaks on repeated overwrites (0.68459) and non-orthogonal crosstalk (0.22050), and native PlasticCTM lacks modular readout wrap-around and h-reset query isolation.",
            "tags": ["fpi-00", "0b2b-is", "outcome-d", "outcome-e"],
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

    receipt_out = {"run_key": run_key, "design_key": design_key, "artifacts": arts, "consistency": cons, "checkpoint": chk}
    (Path(r"D:\codex-runs\fpi-00-structured-acq-0b2bis-v01") / "v3_reg_receipt.json").write_text(json.dumps(receipt_out, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
