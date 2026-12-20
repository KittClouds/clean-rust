from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-failure-localization-0b2bil-v01")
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
    ("FAILURE-LOCALIZATION-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("PREDECESSOR-INTEGRITY-RECEIPTS.json", "receipt", "application/json"),
    ("SUPPORT-QUERY-IMPLEMENTATION-AUDIT.md", "artifact", "text/markdown"),
    ("SUPPORT-INFORMATION-TRANSPORT-ATLAS.md", "artifact", "text/markdown"),
    ("ACQUISITION-GRADIENT-ANATOMY.md", "artifact", "text/markdown"),
    ("MEMORY-COLLISION-ATLAS.md", "artifact", "text/markdown"),
    ("RANK-ONE-EXPRESSIVITY-WITNESS.md", "artifact", "text/markdown"),
    ("EXACT-EXPRESSIVITY-RECEIPTS.json", "receipt", "application/json"),
    ("FROZEN-STATE-ACCESSIBILITY-REPORT.md", "summary", "text/markdown"),
    ("POSITIVE-CONTROL-POPULATION-LOCK.json", "receipt", "application/json"),
    ("SINGLE-OPERATION-MICROFIT-RESULTS.json", "receipt", "application/json"),
    ("TWO-OPERATION-ACQUISITION-RESULTS.json", "receipt", "application/json"),
    ("POSITIVE-CONTROL-CAUSAL-ATLAS.md", "summary", "text/markdown"),
    ("ACQUISITION-GEOMETRY-COMPARISON.md", "summary", "text/markdown"),
    ("LOCALIZATION-RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("ACQUISITION-FAILURE-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-failure-localization-0b2bil-v01",
            "run_slug": "fpi-00-0b2bi-localize-v01",
            "title": "FPI-00 Stage 0B.2B-I-L Acquisition Failure Atlas (Outcome C on P0, Outcome D on P1, HOLD)",
            "summary": (
                "Executed BOUNDED_ACQUISITION_FAILURE_LOCALIZATION_ONLY cleanly in 452.547/1200.0 CPU-s (DEV_CONFIRM "
                "unmaterialized). Gate 00 verified all 8 predecessor checkpoints bit-for-bit, zero material implementation "
                "defects, and reconciled 645.717s (585.670s measured + 60.0s failure est + 0.047s). Gate 01 verified active "
                "label-swap transport (P1 ep8 flips 55.7-69.8% predictions; best_tune s20261204 flips 41.7%; non-vanishing "
                "dL/dP=0.006-0.025). Gate 02 proved exact rank-1 expressivity (10,935/10,935 across 135 TRAIN rules x 81 pts, "
                "||P||_F<=2.2361<4.0). Gate 03 Ridge probes on predecessor frozen states stayed at chance (0.302-0.357 coef). "
                "Gates 05-07 positive controls cleanly localized the failure: L3 fixed rule 81=1.0000 for BOTH P0 & P1 both seeds; "
                "L4 paired switch (r81 vs r83, 50% ceiling) passed in P1 (0.99913/1.00000; CI-B ZeroP drops to 0.4974/0.5043, "
                "Outcome D) while P0 failed sequentially (0.66927/0.56250 vs indep 0.9158/0.6675 due to query-step 0.5*M+obs_v "
                "erosion, Outcome C). Qualification: HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bi-localize-v01-20261203",
            "tags": ["fpi-00", "stage-0b2b-il", "failure-localization", "outcome-c", "outcome-d", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_ACQUISITION_FAILURE_LOCALIZATION_ONLY",
                "qualification": "HOLD",
                "outcomes": ["Outcome_C_P0", "Outcome_D_P1"],
                "confirmation_materialized": False,
                "total_cpu_seconds": 452.547,
            },
        },
        tok,
        rid,
    )
    rid += 1
    run_key = run_res["run"]["key"]
    print("RUN_KEY:", run_key)

    arts = []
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
        arts.append({"file": fname, "key": ares["artifact"]["key"], "sha256": disk_sha})
        print(f"  ART [{len(arts)}/19] {fname} -> {ares['artifact']['key']}")

    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    prop_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-failure-localization-0b2bil-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-II Proposed Follow-Up: Multi-Rule Curriculum & Diversity Scaling (DESIGN_ONLY)",
            "summary": (
                "DESIGN_ONLY proposal triggered by Stage 0B.2B-I-L localization (Outcome C P0 / Outcome D P1): "
                "with ABI, gradient flow, rank-1 representability, L3 (100%) and P1 L4 switch (99.91-100%, ZeroP collapse to ~50%) "
                "verified, proposes bounded TRAIN/TUNE progressive rule-count scaling (2->6->18->54->135) on P1 and separate "
                "query-M read-only audit on P0. execution_authorized: false, Qualification: HOLD."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["design-commission", "design-only", "fpi-00", "stage-0b2b-ii", "hold"],
            "metadata": {
                "record_role": "design_commission",
                "execution_authorized": False,
                "design_disposition": "DESIGN_ONLY_HOLD",
                "predecessor_run_key": run_key,
            },
        },
        tok,
        rid,
    )
    rid += 1
    prop_key = prop_res.get("key") or (prop_res.get("node") or {}).get("key")
    print("DESIGN_NOTE_KEY:", prop_key)
    call_v3("graph_link", {"source_key": run_key, "target_key": prop_key, "kind": "produced"}, tok, rid)
    rid += 1

    pains = [
        {
            "id": "fpi-00-0b2bil-p0-query-m-erosion",
            "title": "P0_MatchedFixedP fails L4 sequential experience switch (66.9/56.3%) vs independent forks (91.6/66.8%)",
            "lesson": (
                "Inherited _step_infer calls write_M_slot(is_fb=False) / 0.5*M_old + 0.5*obs_v on EVERY query step, overwriting "
                "half the support slot payload sequentially. On paired L4 (r81 vs r83), P0 drops 24.7 pts seq vs indep_fork on "
                "s20261204, whereas P1 avoids M erosion by storing the support switch in query-frozen P (99.91-100.0%)."
            ),
            "tags": ["fpi-00", "0b2b-il", "p0-failure", "memory-erosion", "outcome-c"],
            "targets": [run_key],
        },
        {
            "id": "fpi-00-0b2bil-135rule-generalization-gap",
            "title": "135-rule failure localized to meta-generalization & linear probe unrecoverability rather than P capacity",
            "lesson": (
                "PlasticCTM P1 passes L3 (100%) and L4 two-op switch (99.91-100%, CI-B ZeroP collapse to ~50%) in <=120 updates "
                "at eff_rank_2=1.94-2.11, yet predecessor 135-rule frozen states show chance linear Ridge probes (0.302-0.357 coef) "
                "despite active label-swap transport. Bottleneck is scaling across 135 diverse rules without training-rule memorization."
            ),
            "tags": ["fpi-00", "0b2b-il", "meta-generalization", "frozen-probes", "localization"],
            "targets": [run_key],
        },
    ]
    for pm in pains:
        pr = call_v3("graph_record_pain", pm, tok, rid)
        rid += 1
        print("PAIN_KEY:", pr["pain_node"]["key"])

    v_res = call_v3("graph_verify_consistency", {}, tok, rid)
    rid += 1
    c_res = call_v3("graph_checkpoint", {}, tok, rid)
    print("CONSISTENCY:", json.dumps(v_res))
    print("CHECKPOINT:", json.dumps(c_res))


if __name__ == "__main__":
    main()
