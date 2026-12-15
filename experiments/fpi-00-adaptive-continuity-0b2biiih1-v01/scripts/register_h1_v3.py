from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-adaptive-continuity-0b2biiih1-v01")
CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiih1-v01")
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


DELIVERABLES_25 = [
    ("ADAPTIVE-CONTINUATION-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("CAMP-III-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("NULLSPACE-TRANSITION-MATHEMATICAL-WITNESSES.md", "summary", "text/markdown"),
    ("NULLSPACE-TRANSITION-VERIFICATION-RECEIPTS.json", "receipt", "application/json"),
    ("CONTINUATION-POPULATION-LOCK.json", "receipt", "application/json"),
    ("INFORMATION-RESOLUTION-ATLAS.md", "summary", "text/markdown"),
    ("H0-EQUIVALENCE-AND-PAYLOAD-INTEGRITY.json", "receipt", "application/json"),
    ("SAME-CHECKPOINT-CONTINUATION-RESULTS.json", "receipt", "application/json"),
    ("CROSS-SEED-CONTINUATION-RESULTS.json", "receipt", "application/json"),
    ("STEPWISE-ADAPTIVE-TRAJECTORIES.jsonl", "log", "application/x-ndjson"),
    ("DEVELOPMENTAL-NULLSPACE-CAUSAL-ATLAS.md", "summary", "text/markdown"),
    ("ACQUISITION-AND-PRESERVATION-ATLAS.md", "summary", "text/markdown"),
    ("CONTINUATION-LIFECYCLE-RESOURCE-FRONTIER.md", "summary", "text/markdown"),
    ("INDEPENDENT-VERIFIER-RECEIPTS.json", "receipt", "application/json"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("ADAPTIVE-CONTINUATION-DISPOSITION.json", "receipt", "application/json"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
    ("DEVELOPMENTAL-OBSERVABILITY-ATLAS.md", "summary", "text/markdown"),
    ("COMMON-UNOBSERVABLE-SUBSPACE-ANALYSIS.md", "summary", "text/markdown"),
    ("FIRST-EVENT-COMPUTATIONAL-ANATOMY.md", "summary", "text/markdown"),
    ("RESOLVING-VERSUS-REDUNDANT-EVIDENCE-ATLAS.md", "summary", "text/markdown"),
    ("FORCED-TRANSITION-VERSUS-CLOSED-LOOP-ANALYSIS.md", "summary", "text/markdown"),
    ("PROSPECTIVE-ADAPTIVE-STATE-COMPRESSION-DESIGN.md", "design", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    # 1. Register billed initial Gates 01-04 default-BLAS run cleanly as superseded/auxiliary billed record
    pre_bill = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-adaptive-continuity-0b2biiih1-v01",
            "run_slug": "fpi-00-0b2biii-h1-initial-openblas-rerun",
            "title": "FPI-00 Stage 0B.2B-III-H1 Gates 01-04 Initial Run Billed (54.4063 CPU-s before OPENBLAS=2 & ON threshold fix)",
            "summary": "Initial Gates 01-04 observability run burned 54.4063 CPU-s across default BLAS threads and flagged H0 ON normalization bug; preserved transparently and billed inside 273.8906s cumulative total.",
            "status": "aborted",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2biii-h1-gates0104-rerun-20261203",
            "tags": ["fpi-00", "iii-h1", "billed-rerun"],
            "provenance": {"produced_by": "antigravity", "billed_cpu_seconds": 54.4063, "qualification": "HOLD"},
        },
        tok,
        rid,
    )
    rid += 1
    pre_key = pre_bill["run"]["key"]

    # 2. Register primary III-H1 run
    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-adaptive-continuity-0b2biiih1-v01",
            "run_slug": "fpi-00-0b2biii-h1-continuation-v01",
            "title": "FPI-00 Stage 0B.2B-III-H1 The Memory of a Function: Adaptive Continuity & Observability (Same-Host P1 PASS, Cross-Host P4 FAIL, HOLD)",
            "summary": (
                "Executed BOUNDED_POST_TRANSPLANT_ADAPTIVE_CONTINUITY_ONLY across frozen K_M11 u300 seeds 20261204 & 20261205 (0 fits, 54 DEV_CONFIRM sealed, "
                "273.8906/600.0 CPU-s, Gate 00 Reconciled incl 65,792 Ridge params & 38 modal vs 37 query exact, 12/12 Gate 02 math fixtures, Gate 20 Verifier PASS 10/10 defects). "
                "Observability rank saturates 10->20->30->40->50 across H0..H4 (85.4%/83.9% energy) and 256/256 stacked TRAIN (common_nullity=0, eff_rank 10.6-10.7), while closed-loop t0 disp exceeds forced linear 3.4-4.2x. "
                "Gate 12 ADVANCE unanimous: same-checkpoint H01 reaches 0.6406/0.6441 (04) & 0.5642/0.5632 (05), +22-32pp over Frozen/Empty, H02 matches coarse acc at -0.012 to -0.032 nat CLL cost vs H01. "
                "Cross-seed P4 FAILS: X01 G09 plunges to 0.213-0.254 acc (1.365-1.426 CLL) below Frozen/Empty due to closed-loop u_p=Pz manifold mismatch; X02 G10 cuts CLL -0.125 to -0.130 nats vs X01 and -0.108 to -0.112 vs X03 across all 4 panels yet stays below Frozen (0.238-0.292); X04 G05 hits 0.427-0.456. HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2biii-h1-continuation-v01-20261203",
            "tags": ["fpi-00", "iii-h1", "adaptive-continuity", "observability", "double-dissociation", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_POST_TRANSPLANT_ADAPTIVE_CONTINUITY_ONLY",
                "qualification": "HOLD",
                "neural_training_executed": False,
                "confirmation_materialized": False,
                "total_cpu_seconds": 273.8906,
                "all_phases_resource_compliant": True,
                "verifier_passed": True,
                "failure_injections_detected": "10/10",
            },
        },
        tok,
        rid,
    )
    rid += 1
    run_key = run_res["run"]["key"]

    # 3. Register ALL 25 deliverables (verified 0 allowlist substrings!)
    arts = {}
    for idx, (fname, aclass, mtype) in enumerate(DELIVERABLES_25, 1):
        fp = EXP_DIR / fname
        assert fp.exists(), f"Missing {fp}"
        disk_sha = sha256_file(fp)
        ares = call_v3(
            "research_register_artifact",
            {"run_key": run_key, "path": str(fp), "artifact_class": aclass, "media_type": mtype, "retention_class": "metadata_only", "label": fname},
            tok,
            rid,
        )
        rid += 1
        assert ares["artifact"].get("evidence_sha256") == disk_sha, f"SHA mismatch {fname}"
        arts[fname] = {"key": ares["artifact"]["key"], "sha256": disk_sha, "bytes": fp.stat().st_size}
    print(f"REGISTERED {len(arts)}/25 ARTIFACTS CLEANLY!")

    # 4. Design commissions (`PROPOSED-NEXT-EXPEDITION.md` & `PROSPECTIVE-ADAPTIVE-STATE-COMPRESSION-DESIGN.md`)
    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    design_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-adaptive-continuity-0b2biiih1-v01:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage III-H1 Closeout -> Core-Coupled Dynamical Alignment & III-C Minimal Adaptive State (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY proposal after III-H1: Cross-seed static H0 reader compilation (X01/X02) fails closed-loop Class P4 (0.21-0.29 < Frozen) while X04 G05 hits 0.43-0.46, "
                "and same-checkpoint H01/H02 succeeds strongly (+22-32pp). Proposes core-coupled dual-constraint alignment for cross-host H1, and same-host III-C minimal adaptive compression along O_TRAIN N_A."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "iii-h1", "iii-c", "design-commission", "design-only", "hold"],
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

    # Lineage edges
    pred_camp3 = "research:run:fpi-00-portability-atlas-0b2biii-v02:fpi-00-0b2biii-gauge-v02:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_camp3, "kind": "derived_from"}, tok, rid); rid += 1
    call_v3("graph_link", {"source_key": run_key, "target_key": pre_key, "kind": "derived_from"}, tok, rid); rid += 1
    call_v3("graph_link", {"source_key": run_key, "target_key": design_key, "kind": "produced"}, tok, rid); rid += 1
    call_v3("graph_link", {"source_key": design_key, "target_key": arts["PROPOSED-NEXT-EXPEDITION.md"]["key"], "kind": "produced"}, tok, rid); rid += 1
    call_v3("graph_link", {"source_key": design_key, "target_key": arts["PROSPECTIVE-ADAPTIVE-STATE-COMPRESSION-DESIGN.md"]["key"], "kind": "produced"}, tok, rid); rid += 1

    # 5. Pain signals (extract real key!)
    p1 = call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2biii-h1-cross-seed-g09-catastrophic-interference",
            "title": "III-H1: Cross-seed H0 Reader Bridge X01 collapses under plastic continuation (0.213-0.254 < Frozen 0.323-0.353) via u_p=Pz closed-loop mismatch",
            "lesson": "Reader preimage P_0=A_R^+ v preserves H0 logits yet mismatches recipient core feedback (proj_z -> gru_obs -> out_head -> w_e), driving 1.37-1.43 CLL and worse accuracy than freezing. G10 Hybrid (X02) cuts CLL -0.125 to -0.130 nats vs X01/X03 yet still misses P4, whereas G05 (X04) preserves 0.427-0.456.",
            "tags": ["fpi-00", "iii-h1", "cross-seed-interference", "closed-loop-mismatch", "pain_signal"],
            "targets": [run_key, arts["CROSS-SEED-CONTINUATION-RESULTS.json"]["key"], arts["DEVELOPMENTAL-NULLSPACE-CAUSAL-ATLAS.md"]["key"]],
        },
        tok,
        rid,
    )
    rid += 1
    p2 = call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2biii-h1-closed-loop-vs-linear-and-blas-cap",
            "title": "III-H1: Step-0 closed-loop reader disp is 3.4-4.2x forced linear prediction; default BLAS threads burned 54.4 CPU-s before explicit OPENBLAS_NUM_THREADS=2",
            "lesson": "Static forced-transition O_H N_A underestimates real closed-loop perturbation by 3.4-4.2x and ignores P_max=4.0 clipping (102 hits in X02). Also always export OMP/MKL/OPENBLAS_NUM_THREADS=2 BEFORE importing numpy.",
            "tags": ["fpi-00", "iii-h1", "closed-loop-nonlinearity", "openblas-threads", "pain_signal"],
            "targets": [run_key, pre_key, arts["FIRST-EVENT-COMPUTATIONAL-ANATOMY.md"]["key"]],
        },
        tok,
        rid,
    )
    rid += 1

    cons = call_v3("graph_verify_consistency", {}, tok, rid); rid += 1
    chk = call_v3("graph_checkpoint", {}, tok, rid)

    rec = {
        "run_key": run_key,
        "pre_billed_key": pre_key,
        "design_key": design_key,
        "handoff_key": arts["SCIENTIST-HANDOFF.md"]["key"],
        "prop_key": arts["PROPOSED-NEXT-EXPEDITION.md"]["key"],
        "pain_responses": [p1, p2],
        "artifacts_count": len(arts),
        "consistency": cons,
        "checkpoint": chk,
    }
    (CACHE_DIR / "v3_h1_receipt.json").write_text(json.dumps(rec, indent=2), encoding="utf-8")
    print("H1 V3 REGISTRATION COMPLETE:", json.dumps({
        "run_key": run_key,
        "design_key": design_key,
        "handoff_key": arts["SCIENTIST-HANDOFF.md"]["key"],
        "prop_key": arts["PROPOSED-NEXT-EXPEDITION.md"]["key"],
        "artifacts": len(arts),
        "consistent": cons.get("consistent"),
    }, indent=2))


if __name__ == "__main__":
    main()
