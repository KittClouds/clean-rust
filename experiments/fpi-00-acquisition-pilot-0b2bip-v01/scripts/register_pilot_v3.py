from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-acquisition-pilot-0b2bip-v01")
V3_URL = "http://127.0.0.1:4193/mcp"


def _token() -> str:
    p = Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token"
    return p.read_text(encoding="utf-8").strip()


def call_v3(tool: str, args: dict, tok: str, req_id: int) -> dict:
    payload = {
        "jsonrpc": "2.0",
        "id": req_id,
        "method": "tools/call",
        "params": {"name": tool, "arguments": args},
    }
    req = urllib.request.Request(
        V3_URL,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {tok}",
            "Host": "127.0.0.1:4193",
            "Content-Type": "application/json",
        },
    )
    resp = json.loads(urllib.request.urlopen(req, timeout=30).read().decode("utf-8"))
    if "error" in resp:
        raise RuntimeError(f"V3 RPC error on {tool}: {resp['error']}")
    res = resp["result"]
    if res.get("isError"):
        raise RuntimeError(f"V3 tool error on {tool}: {res}")
    text = res["content"][0]["text"]
    return json.loads(text)


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


DELIVERABLES = [
    ("PARENT-UPDATE-LAW-INHERITANCE-RECEIPTS.json", "receipt", "application/json"),
    ("PILOT-PARAMETER-AND-STATE-CENSUS.json", "receipt", "application/json"),
    ("PILOT-POPULATION-LOCK.json", "receipt", "application/json"),
    ("GRADIENT-AND-NUMERICAL-PARITY-RECEIPTS.json", "receipt", "application/json"),
    ("PILOT-TRAINING-TRAJECTORIES.jsonl", "log", "application/x-ndjson"),
    ("PILOT-RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("PILOT-CHECKPOINT-INTEGRITY-RECEIPTS.json", "receipt", "application/json"),
    ("PILOT-MATCHED-RESULTS.json", "receipt", "application/json"),
    ("ACQUISITION-PILOT-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("E2OP-ABI-AND-MEMORY-ADDRESS-ATLAS.md", "artifact", "text/markdown"),
    ("PILOT-REFERENCE-FRONTIER.md", "artifact", "text/markdown"),
    ("TUNE-ACQUISITION-ATLAS.md", "summary", "text/markdown"),
    ("ACQUIRED-P-CAUSAL-CONTRIBUTION-ATLAS.md", "summary", "text/markdown"),
    ("PUBLIC-INFORMATION-AND-UNCERTAINTY-REPORT.md", "summary", "text/markdown"),
    ("SUPPORT-RANK-AND-QUERY-IDENTIFIABILITY-ATLAS.md", "artifact", "text/markdown"),
    ("DEVELOPMENTAL-TRANSFORMATION-ANATOMY.md", "summary", "text/markdown"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("ACQUISITION-PILOT-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    # 1. Register executed bounded pilot run
    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-acquisition-pilot-0b2bip-v01",
            "run_slug": "fpi-00-0b2bi-pilot-v01",
            "title": "FPI-00 Stage 0B.2B-I-P Developmental Acquisition Pilot (TRAIN/TUNE Only, INSUFFICIENT_ACQUISITION_EVIDENCE)",
            "summary": (
                "Executed BOUNDED_ACQUISITION_TRAIN_TUNE_ONLY on E2-OP GF(3)^4->GF(3) across DEV_TRAIN_0B2B "
                "(1080 eps / 135 rules) and DEV_TUNE_0B2B (240 eps / 27 rules; DEV_CONFIRM unmaterialized / 54 rules sealed) "
                "for P0_MatchedFixedP_W64 vs P1_PlasticCTM_FastP_T4_W64 across seeds 20261204 and 20261205 (8 common epochs). "
                "Gates 00-04 exact parity passed (100% GF(3) exact ref; FD rel_err <= 5.21e-6). All 4 fits completed cleanly; "
                "disposition = INSUFFICIENT_ACQUISITION_EVIDENCE (P1 DEV_TUNE best-ep acc 0.31745/0.32292 vs uniform 0.33125; "
                "rank-5 gain <= 0 over A2; P causally shifts outputs q0 TV 0.0059-0.0150 but zeroing P does not hurt CLL "
                "(-0.004343 / +0.000737 nat) and fails incremental screen vs P0; geometry shows rank-1 dominance top1=82-95%, "
                "eff_rank_2=1.24-1.69). Cumulative CPU 645.717 / 2400.0 s incl. all dev failures. Qualification: HOLD."
            ),
            "status": "null",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bi-pilot-v01-null-20261203",
            "tags": [
                "fpi-00",
                "stage-0b2b-ip",
                "e2-op",
                "developmental-pilot",
                "insufficient-acquisition-evidence",
                "hold",
            ],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_ACQUISITION_TRAIN_TUNE_ONLY",
                "qualification": "HOLD",
                "disposition": "INSUFFICIENT_ACQUISITION_EVIDENCE",
                "confirmation_materialized": False,
                "total_cpu_seconds": 645.717,
            },
        },
        tok,
        rid,
    )
    rid += 1
    run_key = run_res["run"]["key"]
    print("RUN_KEY:", run_key)

    # 2. Register all 20 deliverables cleanly via research_register_artifact
    registered_artifacts = []
    for fname, aclass, mtype in DELIVERABLES:
        fpath = EXP_DIR / fname
        assert fpath.exists(), f"Missing deliverable: {fpath}"
        disk_sha = sha256_file(fpath)
        art_res = call_v3(
            "research_register_artifact",
            {
                "run_key": run_key,
                "path": str(fpath),
                "artifact_class": aclass,
                "media_type": mtype,
                "retention_class": "metadata_only",
                "label": fname,
            },
            tok,
            rid,
        )
        rid += 1
        akey = art_res["artifact"]["key"]
        asha = art_res["artifact"].get("evidence_sha256")
        assert asha == disk_sha, f"SHA mismatch on {fname}: {asha} != {disk_sha}"
        registered_artifacts.append({"file": fname, "key": akey, "sha256": disk_sha})
        print(f"  ART [{len(registered_artifacts)}/20] {fname} -> {akey}")

    # 3. Register DESIGN_ONLY next-expedition proposal container as research:note + link
    prop_path = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    prop_sha = sha256_file(prop_path)
    prop_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-acquisition-pilot-0b2bip-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-II Proposed Follow-Up: Meta-Acquisition Expressivity & Multi-Axis P Seeding (DESIGN_ONLY)",
            "summary": (
                "DESIGN_ONLY proposal triggered by Stage 0B.2B-I-P null outcome (INSUFFICIENT_ACQUISITION_EVIDENCE). "
                "Proposes TRAIN/TUNE-only diagnostic separation of optimization-horizon vs bilinear P rank-1 spectral collapse "
                "before any DEV_CONFIRM or transplant authorization. Qualification: HOLD; execution_authorized: false."
            ),
            "source_uri": str(prop_path),
            "evidence_sha256": prop_sha,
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
    prop_key = prop_res.get("key") or (prop_res.get("node") or {}).get("key") or (prop_res.get("record") or {}).get("key")
    if not prop_key:
        raise RuntimeError(f"Unexpected upsert keys: {list(prop_res.keys())} -> {prop_res}")
    print("DESIGN_NOTE_KEY:", prop_key)

    call_v3(
        "graph_link",
        {
            "source_key": run_key,
            "target_key": prop_key,
            "kind": "produced",
            "rationale": "Stage 0B.2B-I-P negative acquisition evidence motivates DESIGN_ONLY follow-up proposal.",
        },
        tok,
        rid,
    )
    rid += 1

    # 4. Record empirical pain signals cleanly
    pains = [
        {
            "id": "fpi-00-0b2bip-insufficient-acquisition",
            "title": "0B.2B-I-P W64 P1_PlasticCTM fails OOD GF(3) acquisition and collapses P toward rank-1",
            "lesson": (
                "Under 8 epochs (240 optimizer steps) on DEV_TRAIN_0B2B (135 rules), P1_PlasticCTM_FastP_T4_W64 fits training "
                "rules (acc 0.336->0.396) while monotonically overfitting DEV_TUNE_0B2B (NLL 1.1056->1.1402 s20261204; "
                "1.1017->1.1430 s20261205). Best-TUNE checkpoints fail A0>A2 rank-5 acquisition (0.3151/0.3073 acc) and show "
                "spectral rank-1 dominance in P (top1_share=82.0-94.9%, eff_rank_2=1.24-1.69 out of 16) with cos_align->0."
            ),
            "tags": ["fpi-00", "0b2b-ip", "negative-result", "rank-collapse", "overfitting"],
            "targets": [run_key],
        },
        {
            "id": "fpi-00-0b2bip-dev-eval-schema-and-custody-notes",
            "title": "0B.2B-I-P billed dev schema bugs (60 CPU-s total) and 0B.2B-I duplicate key audit",
            "lesson": (
                "Three dev execution failures were fixed and billed in PILOT-RESOURCE-LEDGER.jsonl (20s missing math import, "
                "20s float64 meta dtype promotion, 20s alt_eps/res_a_eps KeyError on supp_xy/req_rank after Gate 05 completed; "
                "eval recovered cleanly via --eval-only-existing-fits at 645.717/2400.0 CPU-s total). Also verified Stage 0B.2B-I "
                "duplicate V3 run keys (...051920z vs ...051947z) reflect one 9.9063s run."
            ),
            "tags": ["fpi-00", "0b2b-ip", "dev-failure-billing", "schema-mismatch", "custody-audit"],
            "targets": [run_key],
        },
    ]
    pain_keys = []
    for pm in pains:
        pres = call_v3("graph_record_pain", pm, tok, rid)
        rid += 1
        pkey = pres.get("key") or (pres.get("node") or {}).get("key") or (pres.get("pain") or {}).get("key") or (pres.get("pain_node") or {}).get("key")
        if not pkey:
            raise RuntimeError(f"Unexpected pain keys: {list(pres.keys())} -> {pres}")
        print("PAIN_KEY:", pkey)
        pain_keys.append(pkey)

    # 5. Consistency & Checkpoint
    v_res = call_v3("graph_verify_consistency", {}, tok, rid)
    rid += 1
    c_res = call_v3("graph_checkpoint", {}, tok, rid)
    print("CONSISTENCY:", json.dumps(v_res))
    print("CHECKPOINT:", json.dumps(c_res))

    out = {
        "run_key": run_key,
        "design_note_key": prop_key,
        "artifact_count": len(registered_artifacts),
        "artifacts": registered_artifacts,
        "consistency": v_res,
        "checkpoint": c_res,
    }
    Path(r"D:\codex-runs\fpi-00-acquisition-pilot-0b2bip-v01\v3_registration_receipt.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )


if __name__ == "__main__":
    main()
