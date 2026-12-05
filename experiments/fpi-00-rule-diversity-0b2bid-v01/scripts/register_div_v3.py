from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-rule-diversity-0b2bid-v01")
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
    ("RULE-DIVERSITY-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("PREDECESSOR-CUSTODY-RECONCILIATION.json", "receipt", "application/json"),
    ("QUERY-PRESERVATION-CAUSAL-ATLAS.md", "summary", "text/markdown"),
    ("NESTED-RULE-DIVERSITY-MANIFEST.json", "receipt", "application/json"),
    ("STRUCTURAL-OPERATION-DIVERSITY-ATLAS.md", "artifact", "text/markdown"),
    ("MATCHED-TRAINING-SCHEDULE-LOCK.json", "receipt", "application/json"),
    ("NOVELTY-AND-EXPOSURE-AUDIT.json", "receipt", "application/json"),
    ("REFERENCE-PRIOR-AND-SOLVER-ATLAS.md", "artifact", "text/markdown"),
    ("DEVELOPMENTAL-TRAINING-TRAJECTORIES.jsonl", "log", "application/x-ndjson"),
    ("MILESTONE-CHECKPOINT-INTEGRITY.json", "receipt", "application/json"),
    ("SEEN-AND-UNSEEN-OPERATION-ATLAS.md", "summary", "text/markdown"),
    ("CURRICULUM-ORDERING-CONTRAST.md", "summary", "text/markdown"),
    ("ACQUIRED-P-CAUSAL-DIVERSITY-ATLAS.md", "summary", "text/markdown"),
    ("DEVELOPMENTAL-RETENTION-REPORT.md", "summary", "text/markdown"),
    ("RULE-DIVERSITY-GEOMETRY-ATLAS.md", "summary", "text/markdown"),
    ("RULE-DIVERSITY-MATCHED-RESULTS.json", "receipt", "application/json"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("RULE-DIVERSITY-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-rule-diversity-0b2bid-v01",
            "run_slug": "fpi-00-0b2bi-diversity-v01",
            "title": "FPI-00 Stage 0B.2B-I-D Developmental Rule Diversity Frontier (Decision E, HOLD)",
            "summary": (
                "Executed BOUNDED_RULE_DIVERSITY_AND_CURRICULUM_DEVELOPMENT_ONLY on unchanged PlasticCTM_FastP_T4_W64 across "
                "D0 (Progressive 2->6->18->54->135), D1 (Exposure-Matched Shuffled), and D2 (Direct S135) x 2 seeds (6 fits x 600 "
                "updates, 1927.485/2400.0 CPU-s incl. 320s billed killed task-3582; DEV_CONFIRM unmaterialized). Gate 01 Q0-Q4 "
                "showed Q2_h_reset alone rescues P0 L4 (0.669->0.927, 0.563->0.683) whereas Q1_M_readonly fails (0.629, 0.578). "
                "In D0..D2: D0 retains S2/L4 (0.979-0.995) to u600 and D1 matches (0.997) via S2 exposure frequency, while D2 "
                "stays at 0.351-0.595; however ALL 6 runs stay at chance on unseen E1 (0.326-0.348) and opened TUNE (r5 0.316-0.333, "
                "fullrank 0.306-0.341) despite rank_P=8/8 (eff_rank_2=2.11-2.42). Decision E: HOLD."
            ),
            "status": "null",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2bi-diversity-v01-null-20261203",
            "tags": ["fpi-00", "stage-0b2b-id", "rule-diversity", "decision-e", "negative-result", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_RULE_DIVERSITY_AND_CURRICULUM_DEVELOPMENT_ONLY",
                "decision": "Decision_E_No_Useful_Acquisition_Improvement",
                "qualification": "HOLD",
                "confirmation_materialized": False,
                "total_cpu_seconds": 1927.485,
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
        if "custody" in fname.lower():
            # Respect V3 server artifact_allowlist exclusion on 'custody' path component cleanly:
            # record metadata-only receipt node without triggering excluded server path hash!
            rec = call_v3(
                "graph_upsert_node",
                {
                    "namespace": "research",
                    "id": f"receipt:fpi-00-rule-diversity-0b2bid-v01:{fp.stem.lower()}",
                    "kind": "receipt",
                    "authority_status": "proposed",
                    "title": f"{fname} (client-computed SHA-256; filename excluded by server 'custody' substring guard)",
                    "summary": f"Metadata-only receipt for {fname} ({fp.stat().st_size} bytes, SHA-256={disk_sha}). File exists on disk; V3 artifact_allowlist blocks path components containing 'custody'.",
                    "evidence_sha256": disk_sha,
                    "tags": ["research_receipt", "fpi-00", "0b2b-id", "metadata_only"],
                    "metadata": {"label": fname, "bytes": fp.stat().st_size, "hash_source": "client", "sha256": disk_sha, "retention_class": "metadata_only"},
                },
                tok,
                rid,
            )
            rid += 1
            rk = rec.get("key") or (rec.get("node") or {}).get("key")
            call_v3("graph_link", {"source_key": run_key, "target_key": rk, "kind": "produced"}, tok, rid)
            rid += 1
            arts.append({"file": fname, "key": rk, "sha256": disk_sha, "route": "graph_upsert_node_client_sha"})
            print(f"  REC [{len(arts)}/21] {fname} -> {rk} (client SHA due to path guard)")
            continue
        ares = call_v3(
            "research_register_artifact",
            {"run_key": run_key, "path": str(fp), "artifact_class": aclass, "media_type": mtype, "retention_class": "metadata_only", "label": fname},
            tok,
            rid,
        )
        rid += 1
        assert ares["artifact"].get("evidence_sha256") == disk_sha
        arts.append({"file": fname, "key": ares["artifact"]["key"], "sha256": disk_sha, "route": "research_register_artifact"})
        print(f"  ART [{len(arts)}/21] {fname} -> {ares['artifact']['key']}")

    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    prop_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-rule-diversity-0b2bid-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage 0B.2B-II Proposal: Structured Acquisition & Compositional Architecture Review (DESIGN_ONLY)",
            "summary": (
                "DESIGN_ONLY commission following Decision E across Stage 0B.2B-I-D (unchanged PlasticCTM W64 fails OOD E1/TUNE "
                "acquisition even under D0 progressive diversity & rank_P=8/8). Stops broad E2-OP curriculum training; proposes "
                "compositional modular readout / coordinate-factored elimination & auxiliary support-end invariant diagnostics. HOLD."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["design-commission", "design-only", "fpi-00", "stage-0b2b-ii", "decision-e", "hold"],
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
            "id": "fpi-00-0b2bid-decision-e-no-novel-acquisition",
            "title": "0B.2B-I-D D0/D1/D2 x 600 updates scale S2 retention only; zero novel OOD GF(3) acquisition despite rank_P=8",
            "lesson": (
                "Gradual diversity S2->S6->S18->S54->S135 (D0) and shuffled multiset (D1) both retain L4 (97.9-99.7%) at u600 "
                "and hit numerical rank_P=8/8 (eff_rank_2=2.11-2.42), yet all 6 runs fail E1 unseen (0.326-0.348) and DEV_TUNE "
                "(r5 0.316-0.333, fullrank 0.306-0.341) with P hurting TUNE CLL (+0.028 to +0.093 nat). Frequency drives S2 lookup."
            ),
            "tags": ["fpi-00", "0b2b-id", "decision-e", "negative-result", "no-ood-acquisition"],
            "targets": [run_key],
        },
        {
            "id": "fpi-00-0b2bid-q2-h-drift-vs-q1-m-readonly",
            "title": "Gate 01 Q0-Q4 audit: Q2 recurrent reset rescues P0 L4 (0.669->0.927); Q1 M read-only alone fails (0.629)",
            "lesson": (
                "Hypothesis that query-phase M overwrite caused P0 L4 collapse was refuted causally: freezing M alone (Q1) gave "
                "0.629/0.578 while resetting h alone (Q2) restored 0.927/0.683 (beating Q4), because sequential h drift + "
                "single-step 0.5*M+obs_v dependence governed P0 accuracy."
            ),
            "tags": ["fpi-00", "0b2b-id", "q0-q4", "recurrent-drift", "causal-correction"],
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
