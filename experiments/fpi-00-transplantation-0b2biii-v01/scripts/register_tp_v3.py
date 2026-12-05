from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-transplantation-0b2biii-v01")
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
    ("TRANSPLANTATION-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("SEPARATION-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("DONOR-RECIPIENT-POPULATION-LOCK.json", "receipt", "application/json"),
    ("COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json", "receipt", "application/json"),
    ("INDEPENDENT-ACQUISITION-ATLAS.md", "summary", "text/markdown"),
    ("PAYLOAD-INTEGRITY-AND-RESET-RECEIPTS.json", "receipt", "application/json"),
    ("T0-T5-MATCHED-RESULTS.json", "receipt", "application/json"),
    ("DONOR-FUNCTION-DIRECTIONAL-ATLAS.md", "summary", "text/markdown"),
    ("COMPATIBLE-FUNCTION-PRESERVATION.md", "summary", "text/markdown"),
    ("RESTORATION-AND-STATE-ISOLATION-RECEIPTS.json", "receipt", "application/json"),
    ("COMPACT-EXECUTION-TRANSFER-ATLAS.md", "summary", "text/markdown"),
    ("TRANSPLANTATION-LIFECYCLE-RESOURCE-FRONTIER.md", "summary", "text/markdown"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("TRANSPLANTATION-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-transplantation-0b2biii-v01",
            "run_slug": "fpi-00-0b2biii-transplant-v01",
            "title": "FPI-00 Stage 0B.2B-III-T0 First Acquired-Function Transplantation Witness (Decisions A+D, HOLD)",
            "summary": (
                "Executed BOUNDED_SAME_CHECKPOINT_H0_FUNCTIONAL_TRANSPLANT_ONLY (0 fits, 2 frozen K_M11 u300 seeds separate, 216 locked pairs = 432 independent instances, "
                "54 DEV_CONFIRM sealed, 10.25/300.0 CPU-s, min_avail_ram=8,302.60 MiB across 16 0.25s periodic/boundary checks). "
                "Reconciled predecessor 0B.2B-II-S failed setup count (6 run_0b2biis_gate00_02.py failures + 1 print SyntaxError vs 3 recorded). "
                "Clean same-checkpoint P_ctx0 (1,024B) exchange transfers donor-specific function on incompatible disagreement queries across BOTH seeds: "
                "PK_Incompat 0.6405/0.5518 (margin +0.3123/+0.2237 vs Sham 0.3227/0.3043), PG_Incompat_Novel 0.5133/0.6133 (+0.1616/+0.2909 vs Sham 0.3133/0.3300), "
                "and 1.0000 on donor-exact subsets, with 0.0 source/restore/T5/sentinel diffs -> Decision A. R-Soft (60B) matches T2/T3 to 0.0 -> Decision D. HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2biii-transplant-v01-20261203",
            "tags": ["fpi-00", "stage-0b2b-iiit0", "transplantation", "decision-a", "decision-d", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_SAME_CHECKPOINT_H0_FUNCTIONAL_TRANSPLANT_ONLY",
                "qualification": "HOLD",
                "neural_training_executed": False,
                "confirmation_materialized": False,
                "total_cpu_seconds": 10.25,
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
            "id": "design:fpi-00-transplantation-0b2biii-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-III-G & H1 Cross-Checkpoint Gauge Transport and Continuation (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY commission following Decision A+D in Stage 0B.2B-III-T0: same-checkpoint clean P_ctx0 (1,024 B) transplantation transfers donor-specific affine "
                "execution across compatible & bidirectional incompatible pairs including strict unseen G1 novel rules (1.0000 on donor-exact subsets, 0.0 source/restore diff). "
                "Proposes separated next commissions: H1+ post-transplant plastic continuation/coexistence vs cross-seed gauge transport (P_R = G_out P_D G_in^-1). HOLD."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "0b2b-iiit0", "design-commission", "design-only", "hold"],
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
    pred_key = "research:run:fpi-00-functional-separation-0b2biis-v01:fpi-00-0b2bii-separation-v01:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_key, "kind": "derived_from"}, tok, rid)
    rid += 1

    # Pain signal: II-S failed setup count underreporting & T0-T5 direction/donor acquisition variance
    call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2biis-to-iiit0-failed-setup-audit-and-rev-variance",
            "title": "0B.2B-III-T0: Reconciled 6 vs 3 failed setup invocations in 0B.2B-II-S; rev PG_Incompat_Novel s04 dips to 0.4133",
            "lesson": "Always parse transcript exit codes directly instead of estimating failed command counts (6 failed run_0b2biis_gate00_02.py invocations + 1 print SyntaxError vs 3 recorded). Also note bidirectional donor transfer remains bounded by donor exact acquisition rate (6/28 in s04 Novel vs 13/28 in s05 Novel).",
            "tags": ["fpi-00", "0b2b-iiit0", "accounting", "donor-variance", "pain_signal"],
            "targets": [pred_key, run_key],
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
