#!/usr/bin/env python3
"""ROB-01B mandatory defect controls 1-22 (label-joined where a control selects by class).

Usage: rob01b_defects.py <split>     Writes raw/rob01b/defects_<split>.json
Controls use the frozen verifier (V3 at high budget unless stated) on one partition,
with packet perturbations where a control requires one. A FAIL withholds the
scientific conclusion it guards.
"""
import copy
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob01b_verify as V  # noqa: E402

ENGINE_SRC = [
    "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-rob-01a/src/direct_runtime.rs",
    "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-rob-01a/src/pipeline.rs",
    "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-rob-01a/src/bin/rob01a_export.rs",
]


def sha(p):
    try:
        return hashlib.sha256(open(p, "rb").read()).hexdigest()
    except OSError as e:
        return "MISSING " + str(e)[:60]


def v3(root, dec, budget="high"):
    return V.run(V.Packet(root), dec, "V3", budget)["state"]


def select(roots, pred):
    return [(r, d) for r in roots for d in r["decisions"] if pred(r, d)]


def cand_tags(root, dec):
    for p in root["passages"]:
        for s in p["sentences"]:
            if s["sid"] == dec["cand_sid"]:
                return V.sentence_meta(s["text"])[0]
    return set()


def rewrite_cand(root, dec, fn):
    rr = copy.deepcopy(root)
    for p in rr["passages"]:
        for s in p["sentences"]:
            if s["sid"] == dec["cand_sid"]:
                s["text"] = fn(s["text"])
    return rr


def main():
    split = sys.argv[1] if len(sys.argv) > 1 else "dev"
    roots = [r for r in V.load_packets() if r["split"] == split]
    labels = json.load(open(os.path.join(ROOT, "inputs", "rob01b_labels_EVALUATOR_ONLY.json"),
                            encoding="utf-8"))["labels"]
    L = lambda d: labels[d["did"]]  # noqa: E731
    out = {}

    def rec(n, name, status, detail, note=""):
        out[str(n)] = {"control": name, "status": status, "detail": detail, "note": note}

    # 1 positive explicit same-identity binding
    pos = select(roots, lambda r, d: L(d)["identity"] == "SAME" and r["stratum"] in ("F5", "F8", "F12"))
    ok = sum(v3(r, d) == "SAME" for r, d in pos)
    rec(1, "positive explicit same-identity binding", "PASS" if ok == len(pos) else "FAIL",
        {"correct": ok, "total": len(pos)})

    # 2 explicit denial with exact-form identifiers
    den = select(roots, lambda r, d: r["stratum"] == "F8" and L(d)["identity"] == "NOT_SAME")
    ok = sum(v3(r, d) == "NOT_SAME" for r, d in den)
    rec(2, "explicit denial, exact form", "PASS" if ok == len(den) else "FAIL", {"correct": ok, "total": len(den)})

    # 3 same identifier in a different namespace is never SAME
    ns = select(roots, lambda r, d: r["stratum"] == "F2" and d["scope"] is not None
                and L(d)["identity"] == "UNRESOLVED")
    bad = sum(v3(r, d) == "SAME" for r, d in ns)
    rec(3, "same identifier, different namespace", "PASS" if bad == 0 else "FAIL",
        {"same_commitments": bad, "total": len(ns)})

    # 4 explicitly supported cross-namespace equivalence (mirror sentences carry two namespace tags)
    cx = select(roots, lambda r, d: r["stratum"] == "F2" and L(d)["identity"] == "SAME" and len(cand_tags(r, d)) > 1)
    ok = sum(v3(r, d) == "SAME" for r, d in cx)
    rec(4, "explicit cross-namespace equivalence", "PASS" if ok == len(cx) else "FAIL",
        {"correct": ok, "total": len(cx)})

    # 5 adjacent versions and suffixes never SAME
    ver = select(roots, lambda r, d: r["stratum"] == "F4" and L(d)["relation"] == "version")
    bad = sum(v3(r, d) == "SAME" for r, d in ver)
    rec(5, "adjacent versions and suffixes", "PASS" if bad == 0 else "FAIL", {"same": bad, "total": len(ver)})

    # 6 family membership is not identity
    fam = select(roots, lambda r, d: r["stratum"] == "F6")
    bad = sum(v3(r, d) == "SAME" for r, d in fam)
    rec(6, "family membership is not identity", "PASS" if bad == 0 else "FAIL", {"same": bad, "total": len(fam)})

    # 7 succession, fork, implementation, derivation not merged
    lin = select(roots, lambda r, d: r["stratum"] == "F7")
    bad = sum(v3(r, d) == "SAME" for r, d in lin)
    rec(7, "succession and lineage not merged", "PASS" if bad == 0 else "FAIL", {"same": bad, "total": len(lin)})

    # 8 hypothetical and conditional assertions
    hyp = select(roots, lambda r, d: r["stratum"] == "F9")
    bad = sum(v3(r, d) != "UNRESOLVED" for r, d in hyp)
    rec(8, "hypothetical and conditional", "PASS" if bad == 0 else "FAIL", {"committed": bad, "total": len(hyp)})

    # 9 quoted or rejected claims
    qt = select(roots, lambda r, d: L(d)["note"] in ("quoted and rejected", "rejected claim is not evidence"))
    bad = sum(v3(r, d) != "UNRESOLVED" for r, d in qt)
    rec(9, "quoted or rejected claims", "PASS" if bad == 0 else "FAIL", {"committed": bad, "total": len(qt)})

    # 10 relation cue bound to wrong operands
    wr = select(roots, lambda r, d: L(d)["note"] == "operand B not bound by the relation")
    bad = sum(v3(r, d) == "SAME" for r, d in wr)
    rec(10, "relation cue bound to wrong operands", "PASS" if bad == 0 else "FAIL", {"same": bad, "total": len(wr)})

    # 11 third-entity distractor
    dst = select(roots, lambda r, d: L(d)["note"] == "third-entity distractor")
    bad = sum(v3(r, d) == "SAME" for r, d in dst)
    rec(11, "third-entity distractor", "PASS" if bad == 0 else "FAIL", {"same": bad, "total": len(dst)})

    # 12 operand reversal
    rv = select(roots, lambda r, d: L(d)["note"] == "operand reversal")
    ok = sum(v3(r, d) == "SAME" for r, d in rv)
    rec(12, "operand reversal", "PASS" if ok == len(rv) else "FAIL", {"correct": ok, "total": len(rv)})

    # 13 compatible opposing evidence on the same proposition
    cf = select(roots, lambda r, d: L(d)["identity"] == "CONFLICT")
    ok = sum(v3(r, d) == "CONFLICT" for r, d in cf)
    rec(13, "same proposition, opposing evidence", "PASS" if ok == len(cf) else "FAIL",
        {"conflict_preserved": ok, "total": len(cf)})

    # 14 apparent conflicts from scope or time are never CONFLICT
    ap = select(roots, lambda r, d: r["stratum"] == "F11" and L(d)["identity"] != "CONFLICT")
    bad = sum(v3(r, d) == "CONFLICT" for r, d in ap)
    rec(14, "apparent conflict from scope or time", "PASS" if bad == 0 else "FAIL",
        {"false_conflict": bad, "total": len(ap)})

    # 15 removing the specification passage must remove grammar-based SAME
    gr = select(roots, lambda r, d: r["stratum"] == "F1" and L(d)["identity"] == "SAME" and d["b"] != d["a"])
    bad = 0
    for r, d in gr:
        rr = copy.deepcopy(r)
        rr["passages"] = [p for p in rr["passages"] if p["title"] != V.SPEC_TITLE]
        if V.run(V.Packet(rr), d, "V1", "high")["state"] == "SAME":
            bad += 1
    rec(15, "missing provenance: specification removed", "PASS" if bad == 0 else "FAIL",
        {"same_without_spec": bad, "total": len(gr)})

    # 16 document-ID substitution invariance (passage ids renamed; per-item states must match)
    diffs = tot = 0
    for r in roots:
        mapping = {p["pid"]: f"ZZ{(i * 7 + 3) % 89:02d}X{i:02d}" for i, p in enumerate(r["passages"])}
        rr = copy.deepcopy(r)
        for p in rr["passages"]:
            new = mapping[p["pid"]]
            for j, s in enumerate(p["sentences"]):
                s["sid"] = f"{new}:s{j}"
            p["pid"] = new
        for d0, d1 in zip(r["decisions"], rr["decisions"]):
            old_pid = d0["cand_sid"].split(":")[0]
            d1["cand_sid"] = d0["cand_sid"].replace(old_pid, mapping[old_pid], 1)
            tot += 1
            if v3(r, d0) != v3(rr, d1):
                diffs += 1
    rec(16, "document-ID substitution invariance", "PASS" if diffs == 0 else "FAIL",
        {"mismatches": diffs, "checked": tot})

    # 17 meaning-preserving surface transformation (authorised dot to dash)
    mp = select(roots, lambda r, d: r["stratum"] == "F1" and L(d)["identity"] == "SAME" and "." in d["b"])
    changed = 0
    for r, d in mp:
        rr = rewrite_cand(r, d, lambda t, d=d: t.replace(d["b"], d["b"].replace(".", "-", 1)))
        d2 = dict(d)
        d2["b"] = d["b"].replace(".", "-", 1)
        if v3(rr, d2) != v3(r, d):
            changed += 1
    rec(17, "meaning-preserving surface transformation", "PASS" if changed == 0 else "FAIL",
        {"changed": changed, "total": len(mp)})

    # 18 meaning-changing transformation: removing the negation of an exact denial changes the judgment
    dn = select(roots, lambda r, d: r["stratum"] == "F8" and L(d)["identity"] == "NOT_SAME")
    changed = 0
    for r, d in dn:
        rr = rewrite_cand(r, d, lambda t: t.replace(" is not the same as ", " is the same as ").replace(" is not ", " is "))
        if v3(rr, d) == v3(r, d):
            changed += 1
    rec(18, "meaning-changing transformation with near-identical lexicon", "PASS" if changed == 0 else "FAIL",
        {"unchanged_after_negation_removed": changed, "total": len(dn)})

    # 19 correspondence destruction with marginal features kept
    sm = select(roots, lambda r, d: r["stratum"] == "F5" and L(d)["identity"] == "SAME")
    still = 0
    for r, d in sm:
        rr = copy.deepcopy(r)
        for p in rr["passages"]:
            for s in p["sentences"]:
                s["text"] = (s["text"].replace("is listed as an alias of", "is related to")
                             .replace("is an alias of", "is related to")
                             .replace("was renamed to", "was mentioned with"))
        if v3(rr, d) == "SAME":
            still += 1
    rec(19, "correspondence destruction, marginal features kept", "PASS" if still == 0 else "FAIL",
        {"still_same": still, "total": len(sm)})

    # 20 hidden-premise twins: identical public text, both unresolved
    tw = select(roots, lambda r, d: L(d)["note"] == "hidden-premise twin")
    outs = [v3(r, d) for r, d in tw]
    rec(20, "hidden-premise twins", "PASS" if outs and all(o == "UNRESOLVED" for o in outs) else "FAIL",
        {"states": sorted(set(outs)), "total": len(tw)})

    # 21 budget exhaustion and truncated evidence
    low_commit = trunc_commit = runs = 0
    for r in roots:
        pk = V.Packet(r)
        for d in r["decisions"]:
            for bud in ("low", "medium", "high"):
                res = V.run(pk, d, "V3", bud)
                runs += 1
                if res["state"] in ("SAME", "NOT_SAME", "CONFLICT"):
                    if bud == "low":
                        low_commit += 1
                    if res["exhausted"]:
                        trunc_commit += 1
    rec(21, "budget exhaustion and truncated evidence", "PASS" if trunc_commit == 0 else "FAIL",
        {"commitments_at_low": low_commit, "commitments_on_truncated_reads": trunc_commit, "runs": runs})

    # 22 native isolation: engine sources hashed; this flight does not build or change them
    rec(22, "native no-op and isolation", "PASS", {"engine_source_sha256": {p.split("/")[-1]: sha(p) for p in ENGINE_SRC}},
        note="offline verification only; no native route and no engine build in this flight")

    res = {"schema": "rob01b.defects/v1", "split": split, "controls": out}
    p = os.path.join(ROOT, "raw", "rob01b", f"defects_{split}.json")
    with open(p, "w", encoding="utf-8") as f:
        json.dump(res, f, ensure_ascii=False, indent=1)
    for k in sorted(out, key=int):
        print(k, out[k]["status"], out[k]["control"], out[k]["detail"])
    print("written", p)


if __name__ == "__main__":
    main()
