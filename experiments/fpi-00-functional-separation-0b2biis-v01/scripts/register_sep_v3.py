from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-functional-separation-0b2biis-v01")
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
    ("FUNCTIONAL-SEPARATION-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("COORDINATE-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("SEPARATION-POPULATION-LOCK.json", "receipt", "application/json"),
    ("FROZEN-CHECKPOINT-INTEGRITY.json", "receipt", "application/json"),
    ("SUPPORT-END-STATE-CENSUS.json", "receipt", "application/json"),
    ("NATIVE-ACQUISITION-PARITY-RECEIPTS.json", "receipt", "application/json"),
    ("STATE-SEPARATION-FACTORIAL-RESULTS.json", "receipt", "application/json"),
    ("P-ONLY-FUNCTIONAL-SUFFICIENCY-ATLAS.md", "summary", "text/markdown"),
    ("SELF-REATTACHMENT-AND-SHAM-RECEIPTS.json", "receipt", "application/json"),
    ("HP-COMPLEMENTARITY-ATLAS.md", "summary", "text/markdown"),
    ("COMPACT-OPERATION-REPRESENTATION-ATLAS.md", "summary", "text/markdown"),
    ("FUNCTIONAL-INTERFACE-COMPATIBILITY.md", "design", "text/markdown"),
    ("SEPARATION-LIFECYCLE-RESOURCE-FRONTIER.md", "summary", "text/markdown"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("FUNCTIONAL-SEPARATION-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-functional-separation-0b2biis-v01",
            "run_slug": "fpi-00-0b2bii-separation-v01",
            "title": "FPI-00 Stage 0B.2B-II-S First Functional Separation Witness (Decisions A+D, HOLD)",
            "summary": (
                "Executed BOUNDED_FROZEN_FUNCTIONAL_SEPARATION_DIAGNOSTIC_ONLY (0 fits, 2 frozen K_M11 u300 seeds + 16/16 verified intact, "
                "54 DEV_CONFIRM unmaterialized, 19.2188/300.0 CPU-s incl. 2.0s billed setup fixes, min_avail_ram=8,599.54 MiB across 23 0.25s periodic/boundary checks). "
                "Clean P-only (S001: h=0, M=0/-1, P_ctx0 retained) preserves 96-107.5% of native utility across BOTH seeds & ALL THREE populations "
                "(Pop_K 0.6238/0.5625; Pop_G 0.5791/0.5601; strict Pop_G_Novel 0.6146/0.6042, +28.35/+24.11 pp over Empty, 7/7 exact=1.0000 on native exact subset), "
                "whereas h-only (0.302-0.359) & norm/spectrum Sham_P (0.316-0.358) collapse to chance -> Decision A. "
                "R-Soft (60B) matches S111/S001 to 0.0 diff with 0 NN weights -> Decision D (R-Hard 5B spikes CLL >10 nats). Cross-seed 7/18 overlap is 0/14 (Jaccard=0.0). HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bii-separation-v01-20261203",
            "tags": ["fpi-00", "stage-0b2b-iis", "functional-separation", "decision-a", "decision-d", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_FROZEN_FUNCTIONAL_SEPARATION_DIAGNOSTIC_ONLY",
                "qualification": "HOLD",
                "neural_training_executed": False,
                "confirmation_materialized": False,
                "total_cpu_seconds": 19.2188,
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
        print(f"  ART [{len(arts)}/18] {fname} -> {ak}", flush=True)

    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    design_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-functional-separation-0b2biis-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-III-T0 Prospective Same-Checkpoint Functional Transplantation T0-T5 (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY commission following Decision A+D in Stage 0B.2B-II-S: clean P-only (1,024 B P_ctx0) preserves 96-107.5% of native utility "
                "(Pop_G_Novel 0.6146/0.6042, 7/7=1.0000 exact) while h-only and Sham_P collapse to chance. Proposes bounded same-checkpoint recipient transfer T0-T5 "
                "under matched G1 frames with protected ctx=1 checks, keeping upstream 0B.2B-I-CO stabilization independent. Execution NOT authorized (HOLD)."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "0b2b-iis", "design-commission", "design-only", "hold"],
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
    pred_key = "research:run:fpi-00-coordinate-bridge-0b2big-v01:fpi-00-0b2bi-coordinate-v01:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_key, "kind": "derived_from"}, tok, rid)
    rid += 1

    # Record empirical pain signals
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2biis-disjoint-seed-novelty-and-rhard-cll",
            "title": "0B.2B-II-S: Seeds recover 7/18 exact G-Novel rules each with 0/14 overlap (Jaccard=0.0); R-Hard (5B) spikes CLL >10 nats",
            "lesson": "While P-only preserves 7/7 exact recoveries within each seed, the 7 exactly recovered G-Novel episodes are 100% disjoint between s20261204 and s20261205 (upstream acquisition variance), and hard-argmax R-Hard destroys probabilistic calibration (CLL 0.73-0.81 -> 10.15-12.39).",
            "tags": ["fpi-00", "0b2b-iis", "cross-seed-variance", "calibration", "pain_signal"],
            "targets": [run_key],
        },
        tok,
        rid,
    )
    rid += 1

    cons = call_v3("graph_verify_consistency", {}, tok, rid)
    rid += 1
    chk = call_v3("graph_checkpoint", {}, tok, rid)
    print("DESIGN_KEY:", design_key)
    print("SCIENTIST_HANDOFF_KEY:", arts[-1]["key"])
    print("CONSISTENCY:", cons)
    print("CHECKPOINT:", chk)


if __name__ == "__main__":
    main()
