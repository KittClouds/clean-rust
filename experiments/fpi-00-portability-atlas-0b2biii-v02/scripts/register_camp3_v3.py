from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP_DIR = Path(r"c:\code land\clean-rust\experiments\fpi-00-portability-atlas-0b2biii-v02")
CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")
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


# All 65 existing deliverables (1..65); #66 EVIDENCE-CUSTODY-AND-READBACK-MANIFEST.json registered separately after live readback
DELIVERABLES_65 = [
    ("CAMP-III-PORTABILITY-CHARTER.md", "design", "text/markdown"),
    ("CROSS-SEED-TRANSPORT-EXECUTION-CONTRACT.md", "design", "text/markdown"),
    ("HISTORICAL-RESEARCH-INHERITANCE.md", "summary", "text/markdown"),
    ("EXTERNAL-LITERATURE-AND-METHOD-PROVENANCE.md", "summary", "text/markdown"),
    ("TRANSPLANTATION-PREDECESSOR-RECONCILIATION.md", "summary", "text/markdown"),
    ("FROZEN-CHECKPOINT-INTEGRITY.json", "receipt", "application/json"),
    ("MATHEMATICAL-INSTRUMENT-QUALIFICATION.json", "receipt", "application/json"),
    ("OPERATOR-AND-UPDATE-COVARIANCE-THEOREMS.md", "summary", "text/markdown"),
    ("READER-REACHABILITY-AND-NORM-FEASIBILITY.md", "summary", "text/markdown"),
    ("INDEPENDENT-MATHEMATICAL-VERIFIER-RECEIPTS.json", "receipt", "application/json"),
    ("ALIGNMENT-CALIBRATION-POPULATION-LOCK.json", "receipt", "application/json"),
    ("FRESH-GEOMETRY-DEVELOPMENTAL-POPULATION-LOCK.json", "receipt", "application/json"),
    ("RULE-NOVELTY-AND-PARTITION-FIREWALL.json", "receipt", "application/json"),
    ("POPULATION-DEPENDENCY-AND-DUPLICATION-AUDIT.md", "summary", "text/markdown"),
    ("STATISTICAL-PRECISION-PREFLIGHT.md", "summary", "text/markdown"),
    ("PAIRED-SUPPORT-ACQUISITION-TRACES.jsonl", "log", "application/x-ndjson"),
    ("CROSS-SEED-COMPUTATIONAL-ANATOMY.md", "summary", "text/markdown"),
    ("OBSERVED-SPAN-AND-IDENTIFIABILITY-ATLAS.md", "summary", "text/markdown"),
    ("OPERAND-AND-ERROR-TARGET-GEOMETRY.json", "receipt", "application/json"),
    ("READER-CONTRAST-INTERFACE-CENSUS.json", "receipt", "application/json"),
    ("SIGNED-PERMUTATION-ALIGNMENT-RECEIPTS.json", "receipt", "application/json"),
    ("ORTHOGONAL-GAUGE-MAP-RECEIPTS.json", "receipt", "application/json"),
    ("TWO-SIDED-MATRIX-ALIGNMENT-RECEIPTS.json", "receipt", "application/json"),
    ("NONORTHOGONAL-ALIGNMENT-RECEIPTS.json", "receipt", "application/json"),
    ("VECTORIZED-RIDGE-TRANSPORT-RECEIPTS.json", "receipt", "application/json"),
    ("MINIMUM-NORM-READER-BRIDGE-RECEIPTS.json", "receipt", "application/json"),
    ("HYBRID-GAUGE-READER-BRIDGE-RECEIPTS.json", "receipt", "application/json"),
    ("SHAM-AND-SHUFFLED-ALIGNMENT-CONTROLS.json", "receipt", "application/json"),
    ("TRANSPORT-MAP-INTEGRITY-MANIFEST.json", "receipt", "application/json"),
    ("ALIGNMENT-FIT-AND-HELDOUT-CHECK-ATLAS.md", "summary", "text/markdown"),
    ("G00-G15-MATCHED-TRANSPORT-RESULTS.json", "receipt", "application/json"),
    ("CROSS-SEED-DIRECTIONAL-TRANSFER-ATLAS.md", "summary", "text/markdown"),
    ("DONOR-FUNCTION-FIDELITY-ATLAS.md", "summary", "text/markdown"),
    ("OPERATOR-ACTION-RESIDUAL-ATLAS.md", "summary", "text/markdown"),
    ("LOCAL-UPDATE-COMMUTATOR-ATLAS.md", "summary", "text/markdown"),
    ("READER-EXECUTION-COMPATIBILITY-ATLAS.md", "summary", "text/markdown"),
    ("CONDITIONAL-EXACT-DONOR-ATLAS.md", "summary", "text/markdown"),
    ("EXHAUSTIVE-AFFINE-FUNCTION-EXECUTION-ATLAS.md", "summary", "text/markdown"),
    ("INDEPENDENT-HISTORY-FUNCTIONAL-EQUIVALENCE.md", "summary", "text/markdown"),
    ("ROUNDTRIP-STATE-AND-FUNCTION-CYCLE-ATLAS.md", "summary", "text/markdown"),
    ("REJECTION-COVERAGE-AND-INTENT-TO-TRANSFER.md", "summary", "text/markdown"),
    ("RECIPIENT-RESTORATION-AND-ISOLATION-RECEIPTS.json", "receipt", "application/json"),
    ("READER-VISIBLE-AND-NULLSPACE-ANATOMY.md", "summary", "text/markdown"),
    ("SINGULAR-TRUNCATION-FUNCTIONAL-ATLAS.md", "summary", "text/markdown"),
    ("OPERATOR-VERSUS-READER-COMPATIBILITY.md", "summary", "text/markdown"),
    ("COMPACT-EXECUTION-REPRESENTATION-ATLAS.md", "summary", "text/markdown"),
    ("PRIOR-VERSUS-ACQUIRED-INFORMATION-TRANSFER.md", "summary", "text/markdown"),
    ("COMPILATION-AND-GAUGE-EQUIVALENCE-BOUNDARIES.md", "summary", "text/markdown"),
    ("PORTABILITY-LIFECYCLE-RESOURCE-FRONTIER.md", "summary", "text/markdown"),
    ("TRANSPORT-PAYLOAD-AND-RESIDENT-MEMORY-CENSUS.json", "receipt", "application/json"),
    ("CALIBRATION-AMORTIZATION-AND-BREAK-EVEN.md", "summary", "text/markdown"),
    ("ORDINARY-COMPUTATIONAL-COMPARATOR-ATLAS.md", "summary", "text/markdown"),
    ("DEPENDENCE-AWARE-STATISTICAL-RESULTS.json", "receipt", "application/json"),
    ("WORST-CASE-AND-FAILURE-STRATIFICATION.md", "summary", "text/markdown"),
    ("INDEPENDENT-RESULT-RECONSTRUCTION-RECEIPTS.json", "receipt", "application/json"),
    ("RESOURCE-LEDGER.jsonl", "log", "application/x-ndjson"),
    ("NEGATIVE-DATA-LEDGER.md", "log", "text/markdown"),
    ("CAMP-III-PORTABILITY-DISPOSITION.json", "receipt", "application/json"),
    ("COMPUTATIONAL-PORTABILITY-ATLAS.md", "summary", "text/markdown"),
    ("ESTABLISHED-UNRESOLVED-AND-REFUTED-CLAIMS.md", "summary", "text/markdown"),
    ("CROSS-LABORATORY-RESEARCH-INHERITANCE.md", "summary", "text/markdown"),
    ("PROSPECTIVE-III-H1-CONTINUATION-DESIGN.md", "design", "text/markdown"),
    ("PROSPECTIVE-CROSS-ARCHITECTURE-TRANSFER-DESIGN.md", "design", "text/markdown"),
    ("PROPOSED-NEXT-EXPEDITION.md", "design", "text/markdown"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
]


def main() -> None:
    tok = _token()
    rid = 1

    # 1. Register billed failed dev attempt first (honest ledger, never overwrite!)
    fail_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-portability-atlas-0b2biii-v02",
            "run_slug": "fpi-00-0b2biii-gauge-v02-dev-task4305",
            "title": "FPI-00 Camp III Failed Dev Invocation (task-4305: missing scipy, 0.5 CPU-s billed)",
            "summary": "Initial test execution aborted immediately with ModuleNotFoundError: No module named 'scipy' (0.5 CPU-s billed). Resolved via pure-NumPy Hungarian O(n^3) matcher in camp3_core.py.",
            "status": "failed",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2biii-gauge-v02-dev-task4305-20261203",
            "tags": ["fpi-00", "camp-iii", "failed-dev-run", "task-4305"],
            "provenance": {"produced_by": "antigravity", "billed_cpu_seconds": 0.5, "qualification": "HOLD"},
        },
        tok,
        rid,
    )
    rid += 1
    fail_run_key = fail_res["run"]["key"]
    print("FAIL_RUN_KEY:", fail_run_key)

    # 2. Register primary Camp III run
    run_res = call_v3(
        "research_register_run",
        {
            "campaign": "fpi-00-portability-atlas-0b2biii-v02",
            "run_slug": "fpi-00-0b2biii-gauge-v02",
            "title": "FPI-00 Camp III The Portability Atlas: Cross-Seed Functional & Operator Transport (Decisions B+C+E+F, HOLD)",
            "summary": (
                "Executed BOUNDED_COMPREHENSIVE_CROSS_SEED_H0_PORTABILITY_ATLAS_ONLY across frozen K_M11 u300 seeds 20261204 <-> 20261205 "
                "(0 new fits, 54 DEV_CONFIRM sealed, 50.6407/1800.0 CPU-s, Gate 15 Verifier PASS with 10/10 failure injections & normal-eq solver parity). "
                "Cross-seed orthogonal operator transport fails Screen S2 & S4 (Decision A refuted: Z/E sample Gram diff 0.7138/0.6988, G05 Pop_C_Gn acc 0.4150 vs donor 0.6067/0.5428, action err 0.48-0.52; G07 GL cond > 3.4M rejected). "
                "Exact Min-Norm Reader Bridge (G09, P2) & Hybrid Bridge (G10, P2) succeed via full-row-rank 10x256 readers (04->05 Pop_C_Gn 0.6067 at 100% cov, 0.0 TV; 05->04 0.5288 intent / 0.5323 accepted at 97.8% cov, 2/89 >4.0 norm rejected; G10 retains 90.7%-93.1% gauge nullspace at <=2.98e-7 prob diff). "
                "Portable R-Soft G13 hits 0.6110/0.5492 (100% cov, 60B+36B); Exact GF(3) hits 1.0000 in 0.0781s (30B). Class P2 supported, Class P3 empty, HOLD."
            ),
            "status": "succeeded",
            "review": {"kind": "ai_only", "reviewers": ["antigravity"]},
            "request_id": "fpi-00-0b2biii-gauge-v02-20261203",
            "tags": ["fpi-00", "camp-iii", "portability-atlas", "decision-b", "decision-c", "decision-e", "decision-f", "hold"],
            "provenance": {
                "produced_by": "antigravity",
                "authorization": "BOUNDED_COMPREHENSIVE_CROSS_SEED_H0_PORTABILITY_ATLAS_ONLY",
                "qualification": "HOLD",
                "neural_training_executed": False,
                "confirmation_materialized": False,
                "total_cpu_seconds": 50.6407,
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
    print("RUN_KEY:", run_key)

    # 3. Register all 65 deliverables on disk (recording any V3 path-allowlist filename collision cleanly)
    arts = {}
    excluded_arts = {}
    for idx, (fname, aclass, mtype) in enumerate(DELIVERABLES_65, 1):
        fp = EXP_DIR / fname
        assert fp.exists(), f"Missing {fp}"
        disk_sha = sha256_file(fp)
        try:
            ares = call_v3(
                "research_register_artifact",
                {"run_key": run_key, "path": str(fp), "artifact_class": aclass, "media_type": mtype, "retention_class": "metadata_only", "label": fname},
                tok,
                rid,
            )
            rid += 1
            assert ares["artifact"].get("evidence_sha256") == disk_sha, f"SHA mismatch {fname}"
            ak = ares["artifact"]["key"]
            arts[fname] = {"key": ak, "sha256": disk_sha, "bytes": fp.stat().st_size}
        except RuntimeError as exc:
            rid += 1
            excluded_arts[fname] = {"reason": str(exc), "sha256": disk_sha, "bytes": fp.stat().st_size}
            print(f"  EXCLUDED [{idx}/65] {fname}: {exc}", flush=True)
        if idx % 15 == 0 or idx >= 62:
            print(f"  ART [{idx}/65] {fname} (reg={len(arts)}, excl={len(excluded_arts)})", flush=True)

    # 4. Upsert DESIGN_ONLY Proposed Next Expedition & Prospective Design container
    prop_fp = EXP_DIR / "PROPOSED-NEXT-EXPEDITION.md"
    design_res = call_v3(
        "graph_upsert_node",
        {
            "namespace": "research",
            "id": "design:fpi-00-portability-atlas-0b2biii-v02:proposed-next-expedition",
            "kind": "note",
            "authority_status": "proposed",
            "title": "FPI-00 Stage III-H1 Adaptive Continuation vs Cross-Architecture Design (DESIGN_ONLY, HOLD)",
            "summary": (
                "DESIGN_ONLY commission following Camp III (FPI-00-0B2BIII-GAUGE-V02: Decisions B+C+E+F supported, Decision A orthogonal operator transport refuted). "
                "Since G09 discards 63-70% of state energy (246-dim nullspace) while G10 preserves 91-93% of gauge nullspace at identical H0 execution (<=3e-7), "
                "proposes Stage III-H1 to test whether G10 improves post-transplant adaptive continuation over G09 despite the ~0.54 step-t=3 update commutator."
            ),
            "source_uri": str(prop_fp),
            "evidence_sha256": sha256_file(prop_fp),
            "tags": ["fpi-00", "camp-iii", "design-commission", "design-only", "iii-h1", "hold"],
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
    call_v3("graph_link", {"source_key": run_key, "target_key": design_key, "kind": "produced"}, tok, rid); rid += 1
    call_v3("graph_link", {"source_key": run_key, "target_key": fail_run_key, "kind": "derived_from"}, tok, rid); rid += 1
    pred_iiit0 = "research:run:fpi-00-transplantation-0b2biii-v01:fpi-00-0b2biii-transplant-v01:a001"
    call_v3("graph_link", {"source_key": run_key, "target_key": pred_iiit0, "kind": "derived_from"}, tok, rid); rid += 1
    for df in ("PROPOSED-NEXT-EXPEDITION.md", "PROSPECTIVE-III-H1-CONTINUATION-DESIGN.md", "PROSPECTIVE-CROSS-ARCHITECTURE-TRANSFER-DESIGN.md"):
        call_v3("graph_link", {"source_key": design_key, "target_key": arts[df]["key"], "kind": "produced"}, tok, rid); rid += 1

    # 5. Record Empirical Pain Signals
    pain1 = call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2biii-v02-cross-seed-nonisometry-and-gl-explosion",
            "title": "Camp III: Cross-seed Z/E sample Gram non-isometry (0.7138/0.6988) breaks O(16) operator transport and E_post eff_rank ~3.8 explodes GL(16) (cond >3.4M)",
            "lesson": "Independently trained K_M11 u300 seeds do not converge to orthogonally conjugate internal coordinates: G05 leaves 48-52% action RMS error and 126-138% reader incompatibility, update commutator is 0.5389/0.5371 per step, and E_post conditioning (20k-65k) explodes unorthogonalized GL inverses beyond cond_cap=100.",
            "tags": ["fpi-00", "camp-iii", "operator-incompatibility", "gram-nonisometry", "pain_signal"],
            "targets": [run_key, arts["ORTHOGONAL-GAUGE-MAP-RECEIPTS.json"]["key"], arts["NONORTHOGONAL-ALIGNMENT-RECEIPTS.json"]["key"]],
        },
        tok,
        rid,
    )
    rid += 1
    pain2 = call_v3(
        "graph_record_pain",
        {
            "id": "fpi-00-0b2biii-v02-norm-infeasibility-and-task4305-scipy",
            "title": "Camp III: Reader Bridge 05->04 norm ceiling (>4.0) rejects 2/89 Pop_C_Gn & 7/216 04->05 K; task-4305 missing scipy (0.5s)",
            "lesson": "Cross-seed Reader Bridge hits 100% linear reachability (rank=10) yet encounters asymmetric norm rejections (2/89 05->04 Gn norms 4.3892, 4.0614; 7/216 04->05 K) which must stay P_installed=0 under intent-to-transfer accounting rather than clipping. Also avoid scipy assumptions on base Python by keeping pure-NumPy solvers.",
            "tags": ["fpi-00", "camp-iii", "norm-infeasibility", "dependency-hygiene", "pain_signal"],
            "targets": [run_key, fail_run_key, arts["MINIMUM-NORM-READER-BRIDGE-RECEIPTS.json"]["key"]],
        },
        tok,
        rid,
    )
    rid += 1

    cons = call_v3("graph_verify_consistency", {}, tok, rid); rid += 1
    chk = call_v3("graph_checkpoint", {}, tok, rid)

    receipt = {
        "fail_run_key": fail_run_key,
        "run_key": run_key,
        "design_key": design_key,
        "pain_keys": [pain1.get("key") or (pain1.get("node") or {}).get("key"), pain2.get("key") or (pain2.get("node") or {}).get("key")],
        "artifacts_registered_count": len(arts),
        "artifacts_excluded_count": len(excluded_arts),
        "excluded_artifacts": excluded_arts,
        "artifacts": arts,
        "consistency": cons,
        "checkpoint": chk,
    }
    (CACHE_DIR / "v3_registration_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print("V3 REGISTRATION COMPLETE:", json.dumps({
        "run_key": run_key,
        "fail_run_key": fail_run_key,
        "design_key": design_key,
        "artifacts": len(arts),
        "consistent": cons.get("consistent"),
        "handoff_key": arts["SCIENTIST-HANDOFF.md"]["key"],
        "prop_key": arts["PROPOSED-NEXT-EXPEDITION.md"]["key"],
    }, indent=2))


if __name__ == "__main__":
    main()
