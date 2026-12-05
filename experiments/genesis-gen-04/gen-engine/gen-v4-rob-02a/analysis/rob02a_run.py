"""ROB-02A runner (offline). Run after the operator, instrument and natural annotations are frozen.

Experiment A: compatibility states and bearing for arms B, P, O, S, F on controlled dev/audit roots,
              plus natural annotated panel, plus ID-substitution control.
Experiment B: conditional selection probe (k = 8, reserved k_r = floor(k/4)) on crowded menus.
Resource:     operator check counts per arm.
"""
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob02a_operator as O  # noqa: E402

INST = os.path.join(ROOT, "inputs", "rob02a_instrument.json")
NAT = os.path.join(ROOT, "inputs", "rob02a_natural_annotations.json")
RAW = os.path.join(ROOT, "raw", "rob02a")

HN_TYPES = {"reversed_direction", "predicate_substitution", "hypothetical", "namespace_substitution",
            "stale_revision", "untimed", "missing_provenance", "provenance_substitution",
            "correspondence_destruction", "hidden_premise_twin", "different_revision_disagreement",
            "repeated_variable_inconsistent", "granularity_substitution", "denial_contradicted_by_authority",
            "unsupported_predicate", "explicit_denial", "conflict_pair_member", "exact_support",
            "duplicate_of_strong", "licensed_inverse", "unrelated_partner"}
COMPAT = ("SUPPORT", "OPPOSE", "CONFLICT")
ARMS = ["B", "P", "O", "S"]
K, KR = 8, 8 // 4


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def qdict(q):
    return {"pred": q["pred"], "slots": q["slots"], "sigma": q.get("sigma"),
            "granularity": q.get("granularity"), "t": q.get("t")}


def relevant_strong(rec, q):
    if rec["state"] not in COMPAT:
        return False
    if q["kind"] == "verify":
        return True
    b = dict(rec["binding"] or ())
    vals = set(b.values())
    return bool(vals & set(q["answers"]))


def run_query(q, grounded):
    Qd = qdict(q)
    menu = q["menu"]
    states = O.evaluate(Qd, menu, set(grounded))
    arm_bear = {}
    for a in ARMS:
        arm_bear[a] = {w["wid"]: O.arm_bearing(a, Qd, w) for w in menu}
    out = []
    for w in menu:
        rec = states[w["wid"]]
        ref = w["reference"]
        fbear = rec["state"] in COMPAT and (q["kind"] == "verify" or relevant_strong(rec, q))
        out.append({"wid": w["wid"], "qid": q["qid"], "stratum": None, "wtype": w.get("type") or w.get("text", "")[:0],
                    "ref_state": ref["state"], "ref_reason": ref["reason"], "ref_rel": ref["rel"],
                    "f_state": rec["state"], "f_reason": rec["reason"], "f_bear": fbear,
                    "binding": [list(x) for x in (rec["binding"] or ())],
                    "arm": {a: arm_bear[a][w["wid"]] for a in ARMS}})
    return out


def prf(pred, lab):
    tp = sum(1 for p, l in zip(pred, lab) if p and l)
    fp = sum(1 for p, l in zip(pred, lab) if p and not l)
    fn = sum(1 for p, l in zip(pred, lab) if not p and l)
    prec = tp / (tp + fp) if tp + fp else None
    rec_ = tp / (tp + fn) if tp + fn else None
    f1 = 2 * prec * rec_ / (prec + rec_) if prec and rec_ else (0.0 if tp + fp + fn else None)
    return {"tp": tp, "fp": fp, "fn": fn, "precision": prec, "recall": rec_, "f1": f1}


def summarize_A(rows):
    lab = [r["ref_rel"] == "strong" for r in rows]
    out = {"n": len(rows), "strong_labels": sum(lab)}
    for a in ARMS + ["F"]:
        pred = [r["f_bear"] if a == "F" else r["arm"][a] for r in rows]
        out[a] = prf(pred, lab)
        hn = [r for r in rows if r["wtype"] in HN_TYPES and r["ref_rel"] != "strong"]
        out[a]["hard_negative_false_bearing"] = sum(1 for r in hn if (r["f_bear"] if a == "F" else r["arm"][a]))
        out[a]["hard_negative_n"] = len(hn)
    st = [r for r in rows]
    out["F_state_exact"] = sum(1 for r in st if r["f_state"] == r["ref_state"])
    out["F_state_reason_exact"] = sum(1 for r in st if r["f_state"] == r["ref_state"] and r["f_reason"] == r["ref_reason"])
    commits = [r for r in st if r["f_state"] in COMPAT and r["ref_state"] not in COMPAT]
    out["F_unsupported_commitments"] = len(commits)
    out["F_unsupported_by_type"] = {}
    for r in commits:
        out["F_unsupported_by_type"][r["wtype"]] = out["F_unsupported_by_type"].get(r["wtype"], 0) + 1
    out["F_mismatches"] = [{"wid": r["wid"], "ref": [r["ref_state"], r["ref_reason"]], "got": [r["f_state"], r["f_reason"]]}
                           for r in st if (r["f_state"], r["f_reason"]) != (r["ref_state"], r["ref_reason"])]
    return out


def tokens(s):
    return re.findall(r"[a-z0-9]+", s.lower())


def native_order(q, menu):
    qt = set(tokens(q["text"]))
    scored = []
    for i, w in enumerate(menu):
        score = len(qt & set(tokens(w["text"])))
        scored.append((-score, i, w))
    scored.sort(key=lambda x: (x[0], x[1]))
    return [w for _, _, w in scored]


def item_key(w):
    return w["dup_of"] or w["wid"]


def select(q, menu, arm_compat, native):
    """Reserved selector: top-KR compatible by native order, then native fill skipping duplicates."""
    chosen, keys = [], set()
    for w in native:
        if len(chosen) >= KR:
            break
        if arm_compat.get(w["wid"]) and item_key(w) not in keys:
            chosen.append(w)
            keys.add(item_key(w))
    for w in native:
        if len(chosen) >= K:
            break
        if w in chosen or item_key(w) in keys:
            continue
        chosen.append(w)
        keys.add(item_key(w))
    return chosen


def selection(split_roots, grounded_by_root):
    results = []
    for r in split_roots:
        for q in r["queries"]:
            if q["kind"] != "find" or q["qid"].endswith("-rep"):
                continue
            menu = q["menu"]
            Qd = qdict(q)
            states = O.evaluate(Qd, menu, set(grounded_by_root[r["root_id"]]))
            native = native_order(q, menu)
            base = native[:K]
            ref = {w["wid"]: w["reference"]["rel"] for w in menu}
            bydict = {w["wid"]: w for w in menu}
            answers = set(q["answers"])
            armcompat = {}
            armcompat["B"] = {w["wid"]: O.arm_bearing("B", Qd, w) for w in menu}
            armcompat["P"] = {w["wid"]: O.arm_bearing("P", Qd, w) for w in menu}
            armcompat["O"] = {w["wid"]: O.arm_bearing("O", Qd, w) for w in menu}
            armcompat["S"] = {w["wid"]: O.arm_bearing("S", Qd, w) for w in menu}
            armcompat["F"] = {w["wid"]: (states[w["wid"]]["state"] in COMPAT and relevant_strong(states[w["wid"]], q)) for w in menu}
            armcompat["NONE"] = {}

            def complete(sel):
                strong_a1 = {w["a1"]["id"] for w in sel if ref[w["wid"]] == "strong"}
                return all(a in strong_a1 for a in answers)

            def strong_keys(sel, lab):
                return {item_key(w) for w in sel if ref[w["wid"]] == lab}

            base_strong = strong_keys(base, "strong")
            base_ctx = strong_keys(base, "contextual")
            row = {"root": r["root_id"], "stratum": r["stratum"], "qid": q["qid"], "menu_size": len(menu),
                   "reference_strong_items": len({item_key(w) for w in menu if ref[w["wid"]] == "strong"}),
                   "baseline": {"strong": len(base_strong), "contextual": len(base_ctx), "complete": complete(base)},
                   "arms": {}}
            for a in ["NONE", "B", "P", "O", "S", "F"]:
                if a == "NONE":
                    continue
                sel = select(q, menu, armcompat[a], native)
                s_keys = strong_keys(sel, "strong")
                c_keys = strong_keys(sel, "contextual")
                G_s, L_s = len(s_keys - base_strong), len(base_strong - s_keys)
                G_c, L_c = len(c_keys - base_ctx), len(base_ctx - c_keys)
                row["arms"][a] = {"strong": len(s_keys), "contextual": len(c_keys),
                                  "G_strong": G_s, "L_strong": L_s, "dV_strong": G_s - L_s,
                                  "G_context": G_c, "L_context": L_c, "dV_context": G_c - L_c,
                                  "complete": complete(sel),
                                  "reserved_filled": sum(1 for w in sel[:KR] if armcompat[a].get(w["wid"]))}
            results.append(row)
    return results


def rename_root(r, pfx="z"):
    """ID-substitution control: rename every entity id consistently; variables untouched."""
    import copy
    rr = copy.deepcopy(r)
    mapping = {}

    def m(x):
        if x is None or (isinstance(x, str) and x.startswith("?")):
            return x
        if x not in mapping:
            mapping[x] = pfx + x
        return mapping[x]

    for q in rr["queries"]:
        q["slots"] = [m(s) for s in q["slots"]]
        if q.get("answers"):
            q["answers"] = [m(a) for a in q["answers"]]
        for w in q["menu"]:
            w["a1"]["id"] = m(w["a1"]["id"])
            w["a2"]["id"] = m(w["a2"]["id"])
    return rr


def id_substitution(split_roots):
    """Re-run F on renamed roots and compare every state with the original run."""
    mismatches, n = [], 0
    for r in split_roots:
        rr = rename_root(r)
        for q, qq in zip(r["queries"], rr["queries"]):
            base = O.evaluate(qdict(q), q["menu"], set(r["grounded_spans"]))
            ren = O.evaluate(qdict(qq), qq["menu"], set(r["grounded_spans"]))
            for w in q["menu"]:
                n += 1
                if (base[w["wid"]]["state"], base[w["wid"]]["reason"]) != (ren[w["wid"]]["state"], ren[w["wid"]]["reason"]):
                    mismatches.append(w["wid"])
    return {"witnesses_compared": n, "mismatches": mismatches}


def natural_run(nat):
    rows = []
    for r in nat["roots"]:
        for q in r["queries"]:
            rows += run_query(q, nat["grounded_spans"])
    return rows


def main():
    inst = json.load(open(INST, encoding="utf-8"))
    nat = json.load(open(NAT, encoding="utf-8"))
    os.makedirs(RAW, exist_ok=True)

    freeze = {"schema": "rob02a.run_freeze/v01", "frozen_before": "first execution of analysis/rob02a_run.py",
              "files": {p: sha(os.path.join(ROOT, p)) for p in [
                  "analysis/rob02a_operator.py", "analysis/rob02a_generate.py",
                  "analysis/rob02a_natural_annotations.py", "inputs/rob02a_instrument.json",
                  "inputs/rob02a_natural_annotations.json", "analysis/rob02a_run.py"]}}
    with open(os.path.join(RAW, "run_freeze.json"), "w", encoding="utf-8") as f:
        json.dump(freeze, f, indent=1)

    summary = {"operator_sha": sha(os.path.join(HERE, "rob02a_operator.py"))}
    O.OPS["count"] = 0
    selection_out, expA, controls = {}, {}, {}
    for split in ["dev", "audit"]:
        roots = inst["splits"][split]["roots"]
        rows = []
        for r in roots:
            for q in r["queries"]:
                for row in run_query(q, r["grounded_spans"]):
                    row["stratum"] = r["stratum"]
                    row["split"] = split
                    rows.append(row)
        expA[split] = {"overall": summarize_A(rows), "by_stratum": {}}
        for s in ["R1", "R2", "R3", "R4", "R5", "R6"]:
            sub = [x for x in rows if x["stratum"] == s]
            expA[split]["by_stratum"][s] = summarize_A(sub)
        with open(os.path.join(RAW, f"exp_a_{split}_rows.json"), "w", encoding="utf-8") as f:
            json.dump(rows, f, indent=0)
        controls[split] = id_substitution(roots)
        grounded = {r["root_id"]: r["grounded_spans"] for r in roots}
        selection_out[split] = selection(roots, grounded)

    # natural panel
    nat_rows = natural_run(nat)
    expA["natural"] = summarize_A(nat_rows)
    with open(os.path.join(RAW, "natural_rows.json"), "w", encoding="utf-8") as f:
        json.dump(nat_rows, f, indent=0)

    # resource counts (operator checks), measured separately per arm over the audit instrument
    ops = {}
    for a in ARMS + ["F"]:
        O.OPS["count"] = 0
        for r in inst["splits"]["audit"]["roots"]:
            for q in r["queries"]:
                Qd = qdict(q)
                for w in q["menu"]:
                    if a == "F":
                        O.gamma(Qd, w, set(r["grounded_spans"]))
                    else:
                        O.arm_bearing(a, Qd, w)
        ops[a] = O.OPS["count"]

    with open(os.path.join(RAW, "exp_a.json"), "w", encoding="utf-8") as f:
        json.dump(expA, f, indent=1)
    with open(os.path.join(RAW, "controls_id_substitution.json"), "w", encoding="utf-8") as f:
        json.dump(controls, f, indent=1)
    with open(os.path.join(RAW, "selection.json"), "w", encoding="utf-8") as f:
        json.dump(selection_out, f, indent=1)
    with open(os.path.join(RAW, "resource_ops.json"), "w", encoding="utf-8") as f:
        json.dump({"audit_operator_checks_by_arm": ops, "note": "counts of comparisons executed by the operator; no latency claim"}, f, indent=1)
    summary.update({"exp_a_overall": {s: expA[s]["overall"] for s in ["dev", "audit"]}, "natural": expA["natural"],
                    "controls": controls, "resource_ops": ops})
    with open(os.path.join(RAW, "analysis.json"), "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=1)
    print("written", RAW)


if __name__ == "__main__":
    main()
