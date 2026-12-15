"""Registers GF-01 attempts in ORRAENIX Workbench R02 (notebook domain, agent identity, metadata only).

Usage: python -I -B t99_register.py check|publish|verify|register|confirm
Writes manifests/library/*.json receipts. Every step is idempotent on operation_id.
"""
import hashlib
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).parent
CAMPAIGN_DIR = HERE.parent
ROOT = CAMPAIGN_DIR.parents[1]
REL = "experiments/thist-living-atlas-gf-01-v01/"
LIB = CAMPAIGN_DIR / "manifests" / "library"
CAMPAIGN = "thist-living-atlas-gf-01-v01"
HEAD = "2f843f44"


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def art(label, rel):
    p = CAMPAIGN_DIR / rel
    return f"- {label}: {REL}{rel} | {p.stat().st_size} bytes | sha256 {sha(p)} (client-computed)"


ATTEMPTS = [
    {"slug": "t00-census", "attempt": "a001", "status": "succeeded", "lib_status": "completed",
     "summary": "T00 census of the real First Breath embedding population (11 generations, 16,960 rows, jina-v5-nano 768-d unit-L2, space dfc27a77; every store digest passed; Library/Notebook generations are a 512-row cap), First Breath contract read from source (codec accepts any norm, organ refuses non-unit; served score carries an unexposed 8-bit query-LUT error, no error bound), and the evaluation lock frozen before any fitting (lineage-hashed dev/selection/held-out splits, 1,149 title queries embedded once through the live encoder in both roles).",
     "artifacts": [("census", "reports/THIST-POPULATION-CENSUS-V01.md"), ("first breath contract", "reports/THIST-FIRST-BREATH-CONTRACT-V01.md"),
                   ("evaluation lock (with addendum A)", "reports/THIST-EVALUATION-LOCK-V01.md"), ("census raw", "results/T00-CENSUS-RAW-V01.json"),
                   ("extract script", "scripts/t00_extract.py"), ("query script", "scripts/t00_queries.py"),
                   ("query embedder", "crates/thist-atlas/src/bin/embed_queries.rs"), ("data manifest", "manifests/THIST-GF01-DATA-MANIFEST-V01.json"),
                   ("dependency manifest", "manifests/THIST-GF01-DEPENDENCY-MANIFEST-V01.json")]},
    {"slug": "b6-fit", "attempt": "a002", "status": "failed", "lib_status": "failed",
     "summary": "Attempt A-FIT-01: the first query-aware basis (B6) fit used a gradient missing a factor of 2, so Grassmann descent stalled at the PCA basis. Detected before any evaluation; fixed and checked against a central finite difference (FOX -1.519498939e-4 vs analytic -1.519498936e-4); B6 refit by t01_refit_b6.py. The faulty intermediate fit output was replaced in the working data; the fixed script carries a comment naming this attempt. Kept as a failed attempt per the Library rules.",
     "artifacts": [("fit script (fixed)", "scripts/t01_fit.py"), ("refit script", "scripts/t01_refit_b6.py"), ("fit receipt incl. b6_refit", "results/T01-FIT-RECEIPT-V01.json")]},
    {"slug": "grid", "attempt": "a003", "status": "aborted", "lib_status": "aborted",
     "summary": "Attempt A-GRID-01: first dev/selection grid with best-of-3 latency on the dev split. Stopped by its own task after about 18 FOX dev arms because it projected to 2.7 h; no metric was computed; no orphan runner remained (checked by PID). Rerun under deviation D-01 (dev latency single repetition; selection and held-out keep best-of-3), recorded in lock addendum A before any held-out scoring.",
     "artifacts": [("evaluation lock (addendum A)", "reports/THIST-EVALUATION-LOCK-V01.md"), ("evaluator", "scripts/t01_evaluate.py")]},
    {"slug": "observatory", "attempt": "a004", "status": "succeeded", "lib_status": "completed",
     "summary": "T01 Anatomical Observatory and baseline frontier on held-out (scored once). First Breath refined depth 32 returns the exact top-10 on every held-out family at 2.0 ms on the Hall (2.3x faster than f32 scan); dominates every Atlas arm. Reference Residual Atlas is sound (0 violations in 97.4M audited pairs, 0 certified omissions) but refines 95-100% of rows and never skips a chart: 6x slower than First Breath. Rank-10 margin p50 0.002 is 5-9x the true reduced-rank error and about 170x the bound. Best reduced arm Recall@10 0.68; shared atlas fails under shift (-11 to -47%). Dispositions: certified atlas mathematically valid but practically unfavorable; query-aware basis promising but economically unresolved; shared atlas, B8, regional approx, codec-on-reduced rejected within measured scope; incumbent supported. No promotion requested.",
     "artifacts": [("scientific handoff", "reports/THIST-GF01-SCIENTIFIC-HANDOFF-V01.md"), ("spectral atlas", "reports/THIST-SPECTRAL-ATLAS-V01.md"),
                   ("query participation atlas", "reports/THIST-QUERY-PARTICIPATION-ATLAS-V01.md"), ("residual atlas", "reports/THIST-RESIDUAL-ATLAS-V01.md"),
                   ("decision margin atlas", "reports/THIST-DECISION-MARGIN-ATLAS-V01.md"), ("subspace overlap atlas", "reports/THIST-SUBSPACE-OVERLAP-ATLAS-V01.md"),
                   ("certificate economics", "reports/THIST-CERTIFICATE-ECONOMICS-V01.md"), ("baseline frontier", "reports/THIST-BASELINE-FRONTIER-V01.md"),
                   ("negative results ledger", "reports/THIST-NEGATIVE-RESULTS-LEDGER-V01.md"), ("attempt ledger", "reports/THIST-GF01-ATTEMPT-LEDGER-V01.md"),
                   ("grid metrics", "results/T01-GRID-METRICS-V01.json"), ("selection freeze", "results/T01-SELECTION-V01.json"),
                   ("held-out metrics", "results/T01-HELDOUT-METRICS-V01.json"), ("shift metrics", "results/T01-SHIFT-METRICS-V01.json"),
                   ("anatomy", "results/T01-ANATOMY-V01.json"), ("residual error held-out", "results/T01-RESIDUAL-ERROR-HELDOUT-V01.json"),
                   ("rust test receipt", "results/T01-RUST-TEST-RECEIPT-V01.txt"), ("instrument library", "crates/thist-atlas/src/lib.rs"),
                   ("instrument runner", "crates/thist-atlas/src/main.rs"), ("instrument tests", "crates/thist-atlas/src/tests.rs"),
                   ("campaign manifest (all files)", "manifests/THIST-GF01-CAMPAIGN-MANIFEST-V01.json"), ("reproduction", "REPRODUCE.md")]},
]


def local_id(a):
    return f"research-run-{CAMPAIGN}-{a['slug']}-{a['attempt']}"


def text(a, when):
    head = (f"[record=research_run | campaign={CAMPAIGN} | run=gf01-{a['slug']} | attempt={a['attempt']} | status={a['status']} | "
            f"authority=proposed | retention=metadata_only | review=ai_only, no reviewers | produced_by=claude_code (self-declared)]")
    body = [head, "", f"Registered {when}. Repository HEAD {HEAD}; the files below are uncommitted. Root: C:/code land/clean-rust. "
            "Working vectors and query embeddings live outside the repository (D:/thist-living-atlas-gf-01-v01-data) and are not registered.",
            "", "Summary: " + a["summary"], "",
            "Owner GO: THIST GREENFIELD I, The Anatomical Observatory (qualification HOLD). Evidence only: no verification, promotion, or production authority.",
            "", "Artifacts:"]
    body += [art(l, r) for l, r in a["artifacts"]]
    body += ["", "Related attempts: " + ", ".join(local_id(b) for b in ATTEMPTS if b is not a),
             "Inheritance read by pinned revision: thist lifeboat r-thist-v1 and eleven Notebook records (pins in the dependency manifest)."]
    return "\n".join(body)


def wb(calls):
    LIB.mkdir(parents=True, exist_ok=True)
    cin, cout = LIB / "_calls.json", LIB / "_out.json"
    cin.write_text(json.dumps(calls, ensure_ascii=False), encoding="utf-8")
    subprocess.run([sys.executable, "-I", "-B", str(HERE / "wb.py"), str(cin), str(cout)], check=True)
    out = json.loads(cout.read_text(encoding="utf-8"))[1:]
    cin.unlink()
    cout.unlink()
    res = []
    for o in out:
        r = o["reply"]
        if "error" in r:
            res.append({"error": r["error"]})
            continue
        sc = r["result"].get("structuredContent")
        if sc is None:
            try:
                sc = json.loads(r["result"]["content"][0]["text"])
            except Exception:
                sc = {"raw": r["result"]}
        if r["result"].get("isError"):
            sc = {"error": sc}
        res.append(sc)
    return res


def main():
    stage = sys.argv[1]
    plan_p = LIB / "REGISTRATION-PLAN.json"
    if stage == "check":
        print(json.dumps(wb([{"name": "orraenix_record_current", "arguments": {"domain": "notebook", "local_id": local_id(a)}} for a in ATTEMPTS]), indent=1)[:3000])
    elif stage == "publish":
        when = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        plan = []
        for a in ATTEMPTS:
            t = text(a, when)
            assert len(t.encode()) <= 16000, (a["slug"], len(t.encode()))
            plan.append({"local_id": local_id(a), "operation_id": f"thist-gf01-{a['slug']}-{a['attempt']}-publish-1", "title": f"THIST GF-01 {a['slug']} {a['attempt']}",
                         "text": t, "sha256": hashlib.sha256(t.encode()).hexdigest(), "bytes": len(t.encode()), "attempt": a["attempt"], "lib_status": a["lib_status"]})
        plan_p.write_text(json.dumps(plan, ensure_ascii=False, indent=1), encoding="utf-8")
        res = wb([{"name": "orraenix_document_publish", "arguments": {"domain": "notebook", "local_id": p["local_id"], "title": p["title"],
                                                                       "operation_id": p["operation_id"], "text": p["text"], "shared": True}} for p in plan])
        (LIB / "PUBLISH-RECEIPTS.json").write_text(json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")
        print(json.dumps(res, indent=1)[:4000])
    elif stage == "verify":
        plan = json.loads(plan_p.read_text(encoding="utf-8"))
        cur = wb([{"name": "orraenix_record_current", "arguments": {"domain": "notebook", "local_id": p["local_id"]}} for p in plan])
        reads = wb([{"name": "orraenix_source_read", "arguments": {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": p["local_id"]},
                                                                                "revision_id": c["current_revision_id"]}, "offset": 0, "length": c["payload_length"]}}
                    for p, c in zip(plan, cur)])
        out = []
        for p, c, r in zip(plan, cur, reads):
            data = r.get("data")
            ok = data == p["text"] and c.get("payload_digest") == p["sha256"] == hashlib.sha256(data.encode()).hexdigest()
            out.append({"local_id": p["local_id"], "revision_id": c.get("current_revision_id"), "commit_id": c.get("created_commit_id"),
                        "payload_length": c.get("payload_length"), "payload_digest": c.get("payload_digest"), "readback_verified": ok})
        (LIB / "READBACK.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
        print(json.dumps(out, indent=1))
        if not all(o["readback_verified"] for o in out):
            print("CURRENT RECORDS", json.dumps(cur, indent=1)[:3000])
    elif stage == "register":
        plan = json.loads(plan_p.read_text(encoding="utf-8"))
        rb = {o["local_id"]: o for o in json.loads((LIB / "READBACK.json").read_text())}
        calls = []
        for p in plan:
            args = {"operation_id": f"thist-gf01-{p['attempt']}-register-1", "campaign": CAMPAIGN, "attempt": p["attempt"], "status": p["lib_status"],
                    "sources": [{"local_id": p["local_id"], "revision_id": rb[p["local_id"]]["revision_id"]}]}
            assert len(json.dumps(args).encode()) < 4096
            calls.append({"name": "orraenix_library_register", "arguments": args})
        (LIB / "REGISTER-ARGUMENTS.json").write_text(json.dumps(calls, indent=1), encoding="utf-8")
        res = wb(calls)
        (LIB / "REGISTER-RECEIPTS.json").write_text(json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")
        print(json.dumps(res, indent=1)[:6000])
    elif stage == "confirm":
        recs = json.loads((LIB / "REGISTER-RECEIPTS.json").read_text(encoding="utf-8"))
        print(json.dumps(recs, indent=1)[:200])


if __name__ == "__main__":
    main()
