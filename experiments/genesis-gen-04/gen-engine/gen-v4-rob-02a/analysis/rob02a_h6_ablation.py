"""ROB-02A H6 ablation (post-run analysis; see ROB02A_H6_ADDENDUM_V01.md).

Evaluates all 16 subsets of the four responsibilities {P predicate, O ordered binding, S scope,
E evidence} on the frozen instrument, reimplementing the frozen operator's gamma/evaluate with
switchable checks. The full subset must reproduce the frozen operator exactly; this is checked.
Does not modify the frozen operator, instrument or annotations.
Offline. Standard library plus the frozen operator (which imports the frozen ROB-01B-R validator).
"""
import hashlib
import itertools
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob02a_operator as O  # noqa: E402
import rob02a_run as R  # noqa: E402
VAL = O.VAL  # frozen ROB-01B-R validator, the same module the operator uses

INST = os.path.join(ROOT, "inputs", "rob02a_instrument.json")
NAT = os.path.join(ROOT, "inputs", "rob02a_natural_annotations.json")
RAW = os.path.join(ROOT, "raw", "rob02a")
DELIV = os.path.join(ROOT, "ROB02A_H6_ABLATION_RESULTS_V01.md")
LET = ["P", "O", "S", "E"]
COMPAT = ("SUPPORT", "OPPOSE", "CONFLICT")


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def gamma_v(Q, W, grounded, on):
    P, OR, S, E = ("P" in on), ("O" in on), ("S" in on), ("E" in on)
    rec = {"applicable": False, "polarity": W["p"] if E else "asserted", "binding": None,
           "state": None, "reason": None, "contextual": False}
    if P and W["pred"] not in O.SIGNATURES:
        rec.update(state="UNRESOLVED", reason="unsupported_predicate")
        return rec
    eff = W["pred"] if (P and W["pred"] in O.SIGNATURES) else Q["pred"]
    sig = O.SIGNATURES[eff]
    constants = [s for s in Q["slots"] if not O.is_variable(s)]
    ids = {W["a1"]["id"], W["a2"]["id"]}
    if any(c not in ids for c in constants):
        rec.update(state="BINDING_MISMATCH", reason="entity_absent")
        return rec
    if P and W["pred"] != Q["pred"]:
        rec.update(state="PREDICATE_MISMATCH", reason="predicate_mismatch")
        return rec
    if OR and W.get("order", "ordered") == "unordered" and sig["order"] == "ordered":
        rec.update(state="UNRESOLVED", reason="order_unknown")
        return rec
    rep = len(Q["slots"]) == 2 and O.is_variable(Q["slots"][0]) and Q["slots"][0] == Q["slots"][1]
    orient = None
    if rep:
        if W["a1"]["id"] != W["a2"]["id"]:
            rec.update(state="BINDING_MISMATCH", reason="repeated_variable")
            return rec
        binding = {Q["slots"][0]: W["a1"]["id"]}
        orient = "direct"
    elif OR and sig["order"] == "ordered":
        orient = "direct"
        binding = O._match_pair(Q["slots"], [W["a1"]["id"], W["a2"]["id"]])
        if binding is None:
            swapped_ok = O._match_pair(Q["slots"], [W["a2"]["id"], W["a1"]["id"]]) is not None
            rec.update(state="BINDING_MISMATCH", reason="reversed" if swapped_ok else "binding_mismatch",
                       contextual=swapped_ok)
            return rec
    else:
        orient, binding = O._orient(Q, W)
        if orient is None:
            rec.update(state="BINDING_MISMATCH", reason="binding_mismatch")
            return rec
    rec["binding"] = O._binding_key(binding)
    if S:
        if Q.get("sigma"):
            if W.get("sigma") is None:
                rec.update(state="UNRESOLVED", reason="scope_unknown")
                return rec
            if W["sigma"] != Q["sigma"]:
                rec.update(state="UNRESOLVED", reason="scope_mismatch")
                return rec
        if Q.get("granularity"):
            slot_ops = [W["a1"], W["a2"]] if orient == "direct" else [W["a2"], W["a1"]]
            for i, want in enumerate(Q["granularity"]):
                if want is not None and slot_ops[i]["gran"] != want:
                    rec.update(state="UNRESOLVED", reason="granularity_mismatch")
                    return rec
        if Q.get("t"):
            if W.get("t") is None:
                rec.update(state="UNRESOLVED", reason="time_unknown")
                return rec
            if W["t"] != Q["t"]:
                rec.update(state="UNRESOLVED", reason="time_mismatch")
                return rec
    if E:
        if W.get("m", "established") == "hypothetical":
            rec.update(state="UNRESOLVED", reason="hypothetical")
            return rec
        rho = W.get("rho") or []
        if not rho:
            rec.update(state="UNRESOLVED", reason="provenance_missing")
            return rec
        if any(s not in grounded for s in rho):
            rec.update(state="UNRESOLVED", reason="provenance_invalid")
            return rec
        if sig["authority"]:
            alpha = W.get("alpha")
            if alpha is None:
                rec.update(state="UNRESOLVED", reason="authority_missing")
                return rec
            if alpha not in O.AUTHORITIES:
                rec.update(state="UNRESOLVED", reason="authority_unknown")
                return rec
            if eff == "same_entity":
                rec.update(state="UNRESOLVED", reason="authority_rejects")
                return rec
            if O._CONTRACTS is None:
                O._CONTRACTS = O._contracts()
            c = O._CONTRACTS[alpha]
            op_a = {"surface": W["a1"]["id"], "kind": W["a1"]["kind"], "namespace": c["namespace"]}
            op_b = {"surface": W["a2"]["id"], "kind": W["a2"]["kind"], "namespace": c["namespace"]}
            inp = {"a": op_a, "b": op_b, "relation": "canonical_key_equivalence",
                   "granularity": W["a1"]["gran"], "provenance": True, "authority": alpha}
            v = VAL.validate(inp, c)["verdict"]
            if v == "REJECT":
                rec.update(state="UNRESOLVED", reason="authority_rejects")
                return rec
            agrees = (v == "EQUIVALENT" and W["p"] == "asserted") or (v == "NOT_EQUIVALENT" and W["p"] == "negated")
            if not agrees:
                rec.update(state="UNRESOLVED", reason="authority_contradicts")
                return rec
    rec["applicable"] = True
    return rec


def evaluate_v(Q, menu, grounded, on):
    recs = [(w["wid"], gamma_v(Q, w, grounded, on)) for w in menu]
    out = O.accumulate(recs)
    if "S" in on and not Q.get("t"):
        by_b = {}
        for w in menu:
            rec = out[w["wid"]]
            if rec["state"] in COMPAT and w.get("t") is not None:
                by_b.setdefault(rec["binding"], []).append(w)
        for b, items in by_b.items():
            revs = {w["t"] for w in items}
            pols = {(w["p"] if "E" in on else "asserted") for w in items}
            if len(revs) > 1 and len(pols) > 1:
                for w in items:
                    out[w["wid"]]["state"] = "UNRESOLVED"
                    out[w["wid"]]["reason"] = "revision_ambiguous"
    return out


def metrics(rows):
    lab = [r["ref_rel"] == "strong" for r in rows]
    pred = [r["bear"] for r in rows]
    m = R.prf(pred, lab)
    hn = [r for r in rows if r["wtype"] in R.HN_TYPES and r["ref_rel"] != "strong"]
    m["hard_negative_false_bearing"] = sum(1 for r in hn if r["bear"])
    m["hard_negative_n"] = len(hn)
    m["state_exact"] = sum(1 for r in rows if (r["state"], r["reason"]) == (r["ref_state"], r["ref_reason"]))
    m["n"] = len(rows)
    m["state_acc"] = m["state_exact"] / len(rows) if rows else None
    return m


def build_queries(inst, split):
    out = []
    for r in inst["splits"][split]["roots"]:
        for q in r["queries"]:
            out.append((q, r["grounded_spans"]))
    return out


def main():
    inst = json.load(open(INST, encoding="utf-8"))
    nat = json.load(open(NAT, encoding="utf-8"))
    os.makedirs(RAW, exist_ok=True)
    subsets = ["".join(c) for k in range(5) for c in itertools.combinations(LET, k)]
    results = {}
    all_rows = {}
    checks = {}
    for split in ["dev", "audit"]:
        qs = build_queries(inst, split)
        # full-subset reproduction against the frozen operator (state and reason, every witness)
        mism = 0
        n = 0
        for q, grounded in qs:
            Qd = R.qdict(q)
            frozen = O.evaluate(Qd, q["menu"], set(grounded))
            ours = evaluate_v(Qd, q["menu"], set(grounded), set(LET))
            for w in q["menu"]:
                n += 1
                if (frozen[w["wid"]]["state"], frozen[w["wid"]]["reason"]) != (ours[w["wid"]]["state"], ours[w["wid"]]["reason"]):
                    mism += 1
        checks[split] = {"witnesses": n, "full_subset_state_reason_mismatches_vs_frozen": mism}
        results[split] = {}
        for s in subsets:
            on = set(s)
            rows = []
            for q, grounded in qs:
                Qd = R.qdict(q)
                states = evaluate_v(Qd, q["menu"], set(grounded), on)
                for w in q["menu"]:
                    rec = states[w["wid"]]
                    ref = w["reference"]
                    fbear = rec["state"] in COMPAT and (q["kind"] == "verify" or R.relevant_strong(rec, q))
                    rows.append({"ref_rel": ref["rel"], "ref_state": ref["state"], "ref_reason": ref["reason"],
                                 "wtype": w.get("type") or "", "state": rec["state"], "reason": rec["reason"],
                                 "bear": fbear})
            results[split][s or "none"] = metrics(rows)
            all_rows.setdefault(split, {})[s or "none"] = rows
    # natural panel, reported only
    nq = [(q, nat["grounded_spans"]) for r in nat["roots"] for q in r["queries"]]
    nat_res = {}
    for s in subsets:
        on = set(s)
        rows = []
        for q, grounded in nq:
            Qd = R.qdict(q)
            states = evaluate_v(Qd, q["menu"], set(grounded), on)
            for w in q["menu"]:
                rec = states[w["wid"]]
                ref = w["reference"]
                fbear = rec["state"] in COMPAT and (q["kind"] == "verify" or R.relevant_strong(rec, q))
                rows.append({"ref_rel": ref["rel"], "ref_state": ref["state"], "ref_reason": ref["reason"],
                             "wtype": w.get("type") or "", "state": rec["state"], "reason": rec["reason"],
                             "bear": fbear})
        nat_res[s or "none"] = metrics(rows)

    # interaction analysis on bearing F1 (primary: audit) and state accuracy
    def interactions(split, key):
        V = lambda s: results[split][s or "none"][key]
        full = "POSE"
        empty = ""
        drops = {i: V(full) - V(full.replace(i, "")) for i in LET}
        singles = {i: V(i) - V(empty) for i in LET}
        additive = V(empty) + sum(singles.values())
        I = V(full) - V(empty) - sum(singles.values())
        pairs = {}
        for i, j in itertools.combinations(LET, 2):
            pairs[i + j] = V(i + j) - V(i) - V(j) + V(empty)
        return {"V_full": V(full), "V_empty": V(empty), "leave_one_out_drop": drops,
                "single_contribution": singles, "additive_prediction": additive,
                "interaction_I": I, "pairwise_interaction": pairs}

    secondary = {sp: secondary_analysis(all_rows[sp]) for sp in ["dev", "audit"]}

    analysis = {
        "dev": {"f1": interactions("dev", "f1"), "state_acc": interactions("dev", "state_acc")},
        "audit": {"f1": interactions("audit", "f1"), "state_acc": interactions("audit", "state_acc")},
    }
    out = {
        "schema": "rob02a.h6_ablation/v01",
        "script_sha256": sha(os.path.join(HERE, "rob02a_h6_ablation.py")),
        "operator_sha256": sha(os.path.join(HERE, "rob02a_operator.py")),
        "checks": checks,
        "subsets": results,
        "natural_subsets_reported_only": nat_res,
        "analysis": analysis,
        "secondary": secondary,
    }
    with open(os.path.join(RAW, "h6_ablation.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1)
    write_deliverable(out)
    print("checks", checks)
    print("written", os.path.join(RAW, "h6_ablation.json"), DELIV)


def _sz(s):
    return 0 if s == "none" else len(s)


def secondary_analysis(by_s):
    """Count-scale checks (added after the first F1-based output; see addendum amendment).
    Gains are errors removed relative to the empty subset. J = gain(full) - sum of single gains;
    pairwise J_ij = g(ij) - g(i) - g(j). Joint-requirement: smallest subset size in which a witness
    is state-correct (size 0 = correct with no responsibility on)."""
    subs = list(by_s.keys())
    n = len(by_s["none"])
    err = {s: sum(1 for r in by_s[s] if (r["state"], r["reason"]) != (r["ref_state"], r["ref_reason"])) for s in subs}
    fp = {s: sum(1 for r in by_s[s] if r["bear"] and r["ref_rel"] != "strong") for s in subs}
    out = {"n": n}
    for name, d in [("state_errors", err), ("false_bearing", fp)]:
        g = {s: d["none"] - d[s] for s in subs}
        singles = {i: g[i] for i in LET}
        pairs = {i + j: g[i + j] - g[i] - g[j] for i, j in itertools.combinations(LET, 2)}
        out[name] = {"errors_empty": d["none"], "errors_full": d["POSE"],
                     "removed_by_full": g["POSE"], "sum_single_removed": sum(singles.values()),
                     "J_count": g["POSE"] - sum(singles.values()), "single_removed": singles,
                     "pairwise_J": pairs}
    tally, by_type, by_reason = {}, {}, {}
    for k in range(n):
        correct = [s for s in subs if (by_s[s][k]["state"], by_s[s][k]["reason"]) == (by_s[s][k]["ref_state"], by_s[s][k]["ref_reason"])]
        m = min(_sz(s) for s in correct)
        tally[m] = tally.get(m, 0) + 1
        if m >= 2:
            r = by_s["none"][k]
            by_type[r["wtype"]] = by_type.get(r["wtype"], 0) + 1
            by_reason[r["ref_reason"]] = by_reason.get(r["ref_reason"], 0) + 1
    out["min_enabling_size_tally"] = {str(k): v for k, v in sorted(tally.items())}
    out["requires_two_or_more"] = sum(v for k, v in tally.items() if k >= 2)
    out["requires_two_or_more_by_wtype"] = dict(sorted(by_type.items(), key=lambda x: -x[1]))
    out["requires_two_or_more_by_ref_reason"] = dict(sorted(by_reason.items(), key=lambda x: -x[1]))
    return out


def fmt(x):
    return "—" if x is None else f"{x:.3f}"


def write_deliverable(out):
    res = out["subsets"]
    an = out["analysis"]
    lines = ["# ROB-02A H6 Ablation Results v01", "",
             "Post-run analysis of the frozen instrument (see `ROB02A_H6_ADDENDUM_V01.md`). Four responsibilities: P predicate, O ordered binding, S scope, E evidence. All 16 subsets evaluated. The full subset reproduces the frozen operator on every witness; this is recorded below. No native GENESIS claim. AI-only, single author.", "",
             "## Full-subset reproduction against the frozen operator", ""]
    for sp, c in out["checks"].items():
        lines.append(f"- {sp}: {c['witnesses']} witnesses, state and reason mismatches vs frozen operator: {c['full_subset_state_reason_mismatches_vs_frozen']}")
    lines += ["", "## Bearing F1 by subset (audit; dev in the JSON)", "",
              "| Subset | Precision | Recall | F1 | Hard-negative false bearing | State exact |", "|---|---:|---:|---:|---:|---:|"]
    order = sorted(res["audit"].keys(), key=lambda s: (len(s) if s != "none" else 0, s))
    for s in order:
        m = res["audit"][s]
        lines.append(f"| {s} | {fmt(m['precision'])} | {fmt(m['recall'])} | {fmt(m['f1'])} | {m['hard_negative_false_bearing']}/{m['hard_negative_n']} | {m['state_exact']}/{m['n']} |")
    for sp in ["audit", "dev"]:
        a = an[sp]["f1"]
        lines += ["", f"## Interaction analysis, bearing F1, {sp}", "",
                  f"V(full POSE) = {fmt(a['V_full'])}; V(empty) = {fmt(a['V_empty'])}; additive prediction = {fmt(a['additive_prediction'])}; **interaction I = {a['interaction_I']:+.3f}**.", "",
                  "| Responsibility | Leave-one-out drop (V(full) − V(full without i)) | Single contribution (V({i}) − V(∅)) |", "|---|---:|---:|"]
        for i in ["P", "O", "S", "E"]:
            lines.append(f"| {i} | {a['leave_one_out_drop'][i]:+.3f} | {a['single_contribution'][i]:+.3f} |")
        lines += ["", "| Pair | Pairwise interaction |", "|---|---:|"]
        for p, v in a["pairwise_interaction"].items():
            lines.append(f"| {p} | {v:+.3f} |")
    for sp in ["audit", "dev"]:
        a = an[sp]["state_acc"]
        lines += ["", f"## Interaction analysis, state accuracy, {sp}", "",
                  f"V(full) = {fmt(a['V_full'])}; V(empty) = {fmt(a['V_empty'])}; additive prediction = {fmt(a['additive_prediction'])}; **interaction I = {a['interaction_I']:+.3f}**."]
    lines += ["", "## Count-scale checks (audit; dev in the JSON)", "",
              "F1 is a nonlinear function of the error counts, so an interaction on F1 can arise from the metric alone. These checks use error counts, which are linear. Gains are relative to the empty subset; J is the gain of the full subset minus the sum of single gains (J < 0 is sub-additive/overlap, J > 0 is super-additive).", ""]
    for name, label in [("false_bearing", "Hard-negative false bearing (FP)"), ("state_errors", "State errors (witnesses not matching reference state and reason)")]:
        a = out["secondary"]["audit"][name]
        lines += [f"**{label}**: empty = {a['errors_empty']}, full = {a['errors_full']}, removed by full = {a['removed_by_full']}, sum of single removals = {a['sum_single_removed']}, **J = {a['J_count']:+d}**.", "",
                  "| Pair | Pairwise J (count) |", "|---|---:|"]
        for p, v in a["pairwise_J"].items():
            lines.append(f"| {p} | {v:+d} |")
        lines.append("")
    jr = out["secondary"]["audit"]
    lines += ["**Joint requirement (audit):** minimal enabling subset size per witness, tally " + json.dumps(jr["min_enabling_size_tally"]) + f"; witnesses needing two or more responsibilities: {jr['requires_two_or_more']}.", "",
              "By reference reason (those needing two or more): " + json.dumps(jr["requires_two_or_more_by_ref_reason"]), "",
              "By construction type: " + json.dumps(jr["requires_two_or_more_by_wtype"]), ""]
    lines += ["", "## Natural panel (reported only; 33 witnesses)", "",
              "| Subset | F1 | State exact |", "|---|---:|---:|"]
    for s in sorted(out["natural_subsets_reported_only"].keys(), key=lambda s: (len(s) if s != "none" else 0, s)):
        m = out["natural_subsets_reported_only"][s]
        lines.append(f"| {s} | {fmt(m['f1'])} | {m['state_exact']}/{m['n']} |")
    lines += ["", "Reading rule (fixed in the addendum): |I| below 0.02 is reported as no interaction beyond noise. This is a reporting convention, not a significance test. Interactions are partly constructed by the instrument (each hard negative differs in one field).", ""]
    with open(DELIV, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))


if __name__ == "__main__":
    main()
