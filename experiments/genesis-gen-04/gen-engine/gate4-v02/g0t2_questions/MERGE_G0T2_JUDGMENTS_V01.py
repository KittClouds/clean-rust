"""G0 Tier-2 investigation: mechanical judgment merge (v01). Stdlib only. Fail-closed.

Subcommands:
  check          validate each annotator file: exactly 200 lines per question, every doc_id once,
                 valid grade or "unresolved", valid relation tag, non-empty notes for unresolved.
                 Writes nothing except a new check report.
  disagreements  build the mechanical disagreement pack for adjudication (new file only).
  freeze         merge agreed pairs with adjudicated decisions, and write the frozen judgment set,
                 the unresolved list and an agreement report. Refuses if any disagreement lacks a
                 decision. Writes new files only.

Agreement rule (protocol section 6): a pair is agreed when both annotators give the same numeric
grade. Different numeric grades, or one "unresolved" and one numeric grade, are disagreements. Two
"unresolved" grades are kept as unresolved. Relation-tag differences alone are recorded, not treated
as disagreements.
"""
import hashlib
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ANN = HERE / "annotations"
VIEW_Q = HERE / "G0T2_ANNOTATOR_QUESTION_VIEW_V01.json"
AUTH = HERE.parent / "g0t2_fresh" / "G0T2_AUTHOR_VIEW_V01.json"
ANNOTATORS = ["N1", "N2"]
TAGS = {"equivalence", "alias", "support", "contradiction", "role_reversal", "specialization",
        "modality_difference", "scope_difference", "unrelated"}
DOC_IDS = [f"G0T2-DOC-{i:03d}" for i in range(1, 201)]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def load_annotations(name):
    """Returns {query_id: {doc_id: record}} for one annotator and the list of problems."""
    out, problems = {}, []
    folder = ANN / name
    if not folder.exists():
        return out, [f"{name}: folder missing"]
    for f in sorted(folder.glob("Q*.jsonl")):
        qid = f.stem
        recs = {}
        lines = [l for l in f.read_text(encoding="utf-8").splitlines() if l.strip()]
        if len(lines) != 200:
            problems.append(f"{name}/{qid}: {len(lines)} lines, 200 required")
        for line in lines:
            try:
                r = json.loads(line)
            except json.JSONDecodeError as e:
                problems.append(f"{name}/{qid}: bad JSON line ({e})")
                continue
            d = r.get("doc_id")
            if d in recs:
                problems.append(f"{name}/{qid}: duplicate {d}")
            if d not in DOC_IDS:
                problems.append(f"{name}/{qid}: unknown doc_id {d}")
            g = r.get("grade")
            if not (g in (0, 1, 2, 3) or g == "unresolved"):
                problems.append(f"{name}/{qid}/{d}: grade {g!r} invalid")
            if r.get("relation_tag") not in TAGS:
                problems.append(f"{name}/{qid}/{d}: relation_tag {r.get('relation_tag')!r} invalid")
            if g == "unresolved" and not str(r.get("notes", "")).strip():
                problems.append(f"{name}/{qid}/{d}: unresolved without notes")
            recs[d] = r
        if set(recs) != set(DOC_IDS):
            problems.append(f"{name}/{qid}: {len(set(DOC_IDS) - set(recs))} doc_ids missing")
        out[qid] = recs
    return out, problems


def cmd_check():
    report = {"schema": "genesis.g0_tier2.annotation_check/v1", "annotators": {}}
    total_problems = []
    for n in ANNOTATORS:
        data, problems = load_annotations(n)
        report["annotators"][n] = {"question_files": len(data), "pair_records": sum(len(v) for v in data.values()),
                                   "problem_count": len(problems), "problems_first_50": problems[:50]}
        total_problems += problems
    p = HERE / "G0T2_ANNOTATION_CHECK_V01.json"
    if p.exists():
        sys.exit("FAIL: check report exists (append-only).")
    p.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: {kk: vv for kk, vv in v.items() if kk != "problems_first_50"} for k, v in report["annotators"].items()}, indent=2))
    return 0 if not total_problems else 2


def cmd_disagreements():
    a, pa = load_annotations("N1")
    b, pb = load_annotations("N2")
    if pa or pb:
        sys.exit("FAIL: annotation files have problems; run check first.")
    out = HERE / "G0T2_DISAGREEMENT_PACK_V01.json"
    if out.exists():
        sys.exit("FAIL: disagreement pack exists (append-only).")
    dis, agreed_count, both_unres, tag_only = [], 0, 0, 0
    for qid in sorted(a):
        for d in DOC_IDS:
            ra, rb = a[qid][d], b[qid][d]
            ga, gb = ra["grade"], rb["grade"]
            if ga == "unresolved" and gb == "unresolved":
                both_unres += 1
                continue
            if isinstance(ga, int) and isinstance(gb, int) and ga == gb:
                agreed_count += 1
                if ra["relation_tag"] != rb["relation_tag"]:
                    tag_only += 1
                continue
            dis.append({"query_id": qid, "doc_id": d,
                        "N1": {"grade": ga, "relation_tag": ra["relation_tag"], "notes": ra.get("notes", ""),
                               "component_id": ra.get("component_id")},
                        "N2": {"grade": gb, "relation_tag": rb["relation_tag"], "notes": rb.get("notes", ""),
                               "component_id": rb.get("component_id")}})
    pack = {"schema": "genesis.g0_tier2.disagreement_pack/v1", "disagreements": len(dis),
            "agreed_numeric_pairs": agreed_count, "both_unresolved_pairs": both_unres,
            "agreed_grade_tag_differs_pairs": tag_only, "total_pairs": agreed_count + both_unres + len(dis),
            "items": dis}
    out.write_text(json.dumps(pack, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: v for k, v in pack.items() if k != "items"}, indent=2))
    return 0


def cmd_freeze(decisions_path):
    """decisions_path: JSON {"decisions": [{"query_id","doc_id","final_grade","final_status","reason"}]}
    final_status is agreed, adjudicated or unresolved. Every disagreement must have one decision."""
    pack = json.loads((HERE / "G0T2_DISAGREEMENT_PACK_V01.json").read_text(encoding="utf-8"))
    dec = json.loads(Path(decisions_path).read_text(encoding="utf-8"))["decisions"]
    by_key = {(d["query_id"], d["doc_id"]): d for d in dec}
    need = {(x["query_id"], x["doc_id"]) for x in pack["items"]}
    missing = need - set(by_key)
    extra = set(by_key) - need
    if missing or extra:
        sys.exit(f"FAIL: decisions do not match disagreements (missing {len(missing)}, extra {len(extra)}); nothing written.")
    a, _ = load_annotations("N1")
    b, _ = load_annotations("N2")
    frozen, unresolved = [], []
    for qid in sorted(a):
        for d in DOC_IDS:
            ra, rb = a[qid][d], b[qid][d]
            if (qid, d) in by_key:
                x = by_key[(qid, d)]
                g, status, reason = x["final_grade"], x["final_status"], x.get("reason", "")
            elif ra["grade"] == "unresolved" and rb["grade"] == "unresolved":
                g, status, reason = "unresolved", "unresolved", "both annotators unresolved"
            else:
                g, status, reason = ra["grade"], "agreed", ""
            rec = {"query_id": qid, "doc_id": d, "grade": g, "status": status, "reason": reason}
            frozen.append(rec)
            if g == "unresolved":
                unresolved.append(rec)
    if any(r["status"] == "unresolved" and r["grade"] != "unresolved" for r in frozen):
        sys.exit("FAIL: inconsistent unresolved status.")
    body = {"schema": "genesis.g0_tier2.judgments_frozen/v1", "pairs": frozen,
            "pair_count": len(frozen), "unresolved_count": len(unresolved),
            "status_counts": {s: sum(1 for r in frozen if r["status"] == s) for s in ("agreed", "adjudicated", "unresolved")},
            "annotation_label": "AI-only independent annotation and adjudication; not human-adjudicated"}
    names = {"judgments": HERE / "G0T2_JUDGMENTS_FROZEN_V01.json", "unresolved": HERE / "G0T2_UNRESOLVED_V01.json"}
    for p in names.values():
        if p.exists():
            sys.exit("FAIL: frozen judgment outputs exist (append-only).")
    names["judgments"].write_text(json.dumps(body, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    names["unresolved"].write_text(json.dumps({"schema": "genesis.g0_tier2.unresolved/v1", "items": unresolved},
                                              indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"pair_count": body["pair_count"], "status_counts": body["status_counts"],
                      "unresolved_count": body["unresolved_count"],
                      "judgments_sha256": sha(names["judgments"])}, indent=2))
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    cmd = sys.argv[1]
    if cmd == "check":
        sys.exit(cmd_check())
    if cmd == "disagreements":
        sys.exit(cmd_disagreements())
    if cmd == "freeze":
        sys.exit(cmd_freeze(sys.argv[2]))
    print("unknown command")
    sys.exit(1)
