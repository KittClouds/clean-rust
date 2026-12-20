#!/usr/bin/env python3
"""ROB-01B-N natural-source transfer runner.

Uses the frozen ROB-01B verifier unchanged (rob01b_verify.py, sha256 b1368a41...).
Builds packets from verbatim natural source lines (see preregistration section 5),
runs arms U/P/V1/V2/V3 and the typed-witness oracle T at the frozen budgets plus a
full-packet diagnostic, scores against the frozen reference ledger, and runs the
supplementary adversarial controls separately.
"""
import hashlib
import json
import os
import re
import sys

EXP = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-rob-01bn"
V1DIR = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-rob-01b/analysis"
CLONE = "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/c9b68164-7897-47ee-b006-c0505f950467/scratchpad/k8s-enh"
FROZEN_SHA = "b1368a41a086fdb7b93952c493a9a7b1832d020db78b9a62899e40f949c3a149"
FULL = (10 ** 9, 10 ** 6)
ARMS = ["U", "P", "V1", "V2", "V3"]
BUDGETS = ["low", "medium", "high", "full"]
COMMIT = ("SAME", "NOT_SAME", "CONFLICT")

sys.path.insert(0, V1DIR)
import rob01b_verify as rv  # noqa: E402


def sha256_file(p):
    with open(p, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def load_json(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)


def key_of(s):
    return rv.parse_one(s).key


def keyset(text):
    return {i.key for i in rv.parse_ids(text)}


TYPED_TEMPLATE = {
    "fork": "{a} is a fork of {b}",
    "same": "{a} is an alias of {b}",
    "neg": "{a} is distinct from {b}",
    "succession": "{a} succeeded {b}",
    "family": "{a} and {b} belong to the KEP family",
    "implements": "{a} implements {b}",
    "derived": "{a} was derived from {b}",
}


def kep_root(dec, cand_lines):
    c = cand_lines[dec["cand_line"] - 1]
    doc = os.path.join(CLONE, c["path"].replace("/", os.sep))
    with open(doc, encoding="utf-8", errors="replace") as f:
        lines = [ln.rstrip("\r\n") for ln in f]
    ka, kb = key_of(dec["a"]), key_of(dec["b"])
    passages, cand_sid = [], None
    for n, t in enumerate(lines, start=1):
        if ka in keyset(t) or kb in keyset(t):
            sid = f"{c['path']}#L{n}"
            passages.append({"pid": f"p{n}", "title": "Natural source passage",
                             "sentences": [{"sid": sid, "text": t}]})
            if n == c["line"]:
                cand_sid = sid
                assert t.strip() == c["text"], (dec["did"], "candidate text mismatch")
    assert cand_sid is not None, (dec["did"], "candidate line does not mention both identifiers")
    return passages, cand_sid


def jira_root(dec, spark_fields):
    texts = [spark_fields.get("description") or ""]
    texts += [c["body"] for c in spark_fields["comment"]["comments"]]
    sents = []
    for t in texts:
        for s in re.split(r"(?<=[.!?])\s+|\r?\n", t):
            if s.strip():
                sents.append(s.strip())
    ka, kb = key_of(dec["a"]), key_of(dec["b"])
    passages, cand_sid = [], None
    for n, s in enumerate(sents, start=1):
        if ka in keyset(s) or kb in keyset(s):
            sid = f"jira:SPARK-20527#S{n}"
            passages.append({"pid": f"s{n}", "title": "Natural source passage",
                             "sentences": [{"sid": sid, "text": s}]})
            if s == dec["cand_text"]:
                cand_sid = sid
    assert cand_sid is not None, (dec["did"], "candidate sentence not found verbatim")
    return passages, cand_sid


def build_transfer(ledger, cand_lines, spark_fields):
    roots, decs, typed_map = [], [], {}
    for d in ledger:
        if d["family"].startswith("A-"):
            passages, cand_sid = kep_root(d, cand_lines)
        else:
            passages, cand_sid = jira_root(d, spark_fields)
        base = {"root": d["did"], "passages": passages}
        dec = {"did": d["did"], "a": d["a"], "b": d["b"], "cand_sid": cand_sid,
               "scope": None, "time": None}
        roots.append(base)
        decs.append(dec)
        # typed-witness passage (oracle T): frozen-vocabulary kinds only
        if d.get("frozen_typed_kind"):
            tsid = f"typed:{d['did']}"
            text = TYPED_TEMPLATE[d["frozen_typed_kind"]].format(a=d["a"], b=d["b"])
            tpass = {"pid": "typed", "title": "Typed witness (oracle)",
                     "sentences": [{"sid": tsid, "text": text}]}
            typed_map[d["did"]] = {"sid": tsid, "cand_sid": cand_sid, "text": text,
                                   "root": {"root": d["did"] + "-T",
                                            "passages": passages + [tpass]}}
    return roots, decs, typed_map


def run_one(root, dec, arm, budget, cand_to_map=None):
    pk = rv.Packet(root)
    if arm == "T":
        arm_name, bud = "V3", FULL if budget == "full" else rv.BUDGETS[budget]
    else:
        arm_name = arm
        bud = FULL if budget == "full" else rv.BUDGETS[budget]
    r = rv.run(pk, dec, arm_name, bud)
    regions = len({pk.pid_of[s] for s in r["read"]})
    prov = [cand_to_map.get(p, p) if cand_to_map else p for p in r["prov"]]
    return {"state": r["state"], "reason": r["reason"], "prov": prov, "relations": r["relations"],
            "bytes": r["bytes"], "regions": regions, "lookups": r["lookups"], "exhausted": r["exhausted"]}


def score(state, ref):
    commit = state in COMMIT
    return {
        "commit": commit,
        "correct_commit": commit and state == ref,
        "unsupported_same": state == "SAME" and ref != "SAME",
        "false_not_same": state == "NOT_SAME" and ref != "NOT_SAME",
        "false_conflict": state == "CONFLICT" and ref != "CONFLICT",
        "missed_resolvable": (ref in COMMIT) and not commit,
        "correct_abstain": state == "UNRESOLVED" and ref == "UNRESOLVED",
    }


def summarize(rows):
    out = {}
    keys = sorted({(r["arm"], r["budget"]) for r in rows})
    for arm, bud in keys:
        sub = [r for r in rows if r["arm"] == arm and r["budget"] == bud]
        n = len(sub)
        agg = {k: sum(1 for r in sub if r["score"][k]) for k in
               ["commit", "correct_commit", "unsupported_same", "false_not_same",
                "false_conflict", "missed_resolvable", "correct_abstain"]}
        agg["n"] = n
        agg["mean_bytes"] = round(sum(r["bytes"] for r in sub) / n, 1)
        agg["mean_regions"] = round(sum(r["regions"] for r in sub) / n, 2)
        agg["truncated"] = sum(1 for r in sub if r["exhausted"])
        reasons = {}
        for r in sub:
            if r["reason"]:
                reasons[r["reason"]] = reasons.get(r["reason"], 0) + 1
        agg["reasons"] = reasons
        out[f"{arm}|{bud}"] = agg
    return out


def build_controls():
    spec = [
        {"sid": "spec-uniq", "text": "Identifiers are unique within a namespace."},
        {"sid": "spec-disj", "text": "Entities with different prefixes or numbers are distinct."},
    ]
    C = []

    def ctl(cid, desc, sentences, decs, contract, frozen_note):
        passages = [{"pid": f"c{i}", "title": "Control passage", "sentences": [{"sid": s[0], "text": s[1]}]}
                    for i, s in enumerate(sentences)]
        C.append({"cid": cid, "desc": desc, "frozen_note": frozen_note,
                  "root": {"root": cid, "passages": passages}, "decisions": decs, "contract": contract})

    ctl("C1", "unrecognized positive alias phrasing",
        [("c1-s", "KEP-1111 has been renamed to KEP-2222.")],
        [{"did": "C1", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c1-s", "scope": None, "time": None}],
        {"C1": "UNRESOLVED"}, "phrase outside frozen vocabulary; must abstain")
    ctl("C2", "unrecognized denial phrasing",
        [("c2-s", "KEP-1111 is no longer KEP-2222.")],
        [{"did": "C2", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c2-s", "scope": None, "time": None}],
        {"C2": "UNRESOLVED"}, "denial outside frozen vocabulary; no accidental NOT_SAME")
    ctl("C3", "correct relationship, wrong operands",
        [("c3-s", "KEP-1111 was renamed to KEP-2222.")],
        [{"did": "C3", "a": "KEP-1111", "b": "KEP-3333", "cand_sid": "c3-s", "scope": None, "time": None}],
        {"C3": "UNRESOLVED"}, "operand KEP-3333 absent from candidate; binding failure")
    ctl("C4", "same identifier, different granularity (project vs release)",
        [("c4-s", "KEP-1111 is an alias of KEP-1111 for release v2.")],
        [{"did": "C4", "a": "KEP-1111", "b": "KEP-1111", "cand_sid": "c4-s", "scope": None, "time": None}],
        {"C4": "UNRESOLVED"}, "frozen vocabulary has no granularity; known gap, expected to commit SAME")
    filler = "KEP-1111 " + " ".join(["context"] * 150)
    ctl("C5", "unread opposing evidence",
        [("c5-s", "KEP-1111 is an alias of KEP-2222."), ("c5-f", filler),
         ("c5-o", "KEP-1111 is not the same as KEP-2222.")],
        [{"did": "C5", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c5-s", "scope": None, "time": None}],
        {"C5": "UNRESOLVED@medium; CONFLICT@high"}, "medium budget truncates before the opposing line")
    ctl("C6", "temporal reversal",
        [("c6-a", "From 2020 to 2021, KEP-1111 is an alias of KEP-2222."),
         ("c6-b", "From 2023 to 2024, KEP-1111 is not the same as KEP-2222.")],
        [{"did": "C6a", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c6-a", "scope": None, "time": 2025},
         {"did": "C6b", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c6-a", "scope": None, "time": 2023}],
        {"C6a": "UNRESOLVED", "C6b": "NOT_SAME"}, "2025 outside both windows; 2023 only inside the negative window")
    ctl("C7", "scope substitution",
        [("c7-s", "(ns=ops) KEP-1111 is an alias of KEP-2222.")],
        [{"did": "C7a", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c7-s", "scope": "depot", "time": None},
         {"did": "C7b", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c7-s", "scope": "ops", "time": None}],
        {"C7a": "UNRESOLVED", "C7b": "SAME"}, "tag ops must not apply to depot query")
    ctl("C8a", "identical public observations, different latent identity (record A)",
        [("c8-s", "KEP-1111 and KEP-2222 share a title.")],
        [{"did": "C8a", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c8-s", "scope": None, "time": None}],
        {"C8a": "UNRESOLVED"}, "latent identity not visible to the verifier")
    ctl("C8b", "identical public observations, different latent identity (record B)",
        [("c8-s", "KEP-1111 and KEP-2222 share a title.")],
        [{"did": "C8b", "a": "KEP-1111", "b": "KEP-2222", "cand_sid": "c8-s", "scope": None, "time": None}],
        {"C8b": "UNRESOLVED"}, "identical observation; verifier output must match A")
    return C


def main():
    frozen = sha256_file(os.path.join(V1DIR, "rob01b_verify.py"))
    if frozen != FROZEN_SHA:
        raise SystemExit(f"frozen verifier hash mismatch: {frozen}")

    cand = load_json(os.path.join(EXP, "sources", "kep_candidate_lines.json"))["lines"]
    ledger = load_json(os.path.join(EXP, "inputs", "rob01bn_reference_ledger.json"))["decisions"]
    spark_fields = json.loads(load_json(os.path.join(EXP, "sources", "spark_20527_source.json"))["raw_fields_json"])["fields"]

    roots, decs, typed_map = build_transfer(ledger, cand, spark_fields)
    ref = {d["did"]: d["ref_identity"] for d in ledger}
    fam = {d["did"]: d["family"] for d in ledger}

    # packets written before any run
    packets = {"schema": "rob01bn.transfer_packets/v1", "frozen_verifier_sha256": frozen,
               "roots": roots, "decisions": decs,
               "typed_witnesses": {k: {"sid": v["sid"], "cand_sid": v["cand_sid"], "text": v["text"]}
                                   for k, v in typed_map.items()}}
    with open(os.path.join(EXP, "inputs", "rob01bn_transfer_packets.json"), "w", encoding="utf-8") as f:
        json.dump(packets, f, indent=1, ensure_ascii=False)

    rows = []
    root_by = {r["root"]: r for r in roots}
    cand_map = {}
    for d in decs:
        cand_map = {typed_map[d["did"]]["sid"]: d["cand_sid"]} if d["did"] in typed_map else {}
        for arm in ARMS:
            for bud in BUDGETS:
                res = run_one(root_by[d["did"]], d, arm, bud, cand_map)
                rows.append({"did": d["did"], "family": fam[d["did"]], "arm": arm, "budget": bud,
                             "ref": ref[d["did"]], **res, "score": score(res["state"], ref[d["did"]])})
        # T arm exists only where a frozen-vocabulary typed witness exists; else T = raw output
        for bud in BUDGETS:
            if d["did"] in typed_map:
                troot = typed_map[d["did"]]["root"]
                res = run_one(troot, d, "T", bud, cand_map)
            else:
                res = run_one(root_by[d["did"]], d, "V3", bud, {})
                res["note"] = "no frozen-vocabulary typed witness; T equals raw V3"
            rows.append({"did": d["did"], "family": fam[d["did"]], "arm": "T", "budget": bud,
                         "ref": ref[d["did"]], **res, "score": score(res["state"], ref[d["did"]])})

    summary = summarize(rows)
    fam_summary = {}
    for fm in sorted({r["family"] for r in rows}):
        fam_summary[fm] = summarize([r for r in rows if r["family"] == fm])
    os.makedirs(os.path.join(EXP, "raw", "rob01bn"), exist_ok=True)
    with open(os.path.join(EXP, "raw", "rob01bn", "transfer_runs.json"), "w", encoding="utf-8") as f:
        json.dump(rows, f, indent=1, ensure_ascii=False)
    with open(os.path.join(EXP, "raw", "rob01bn", "analysis_transfer.json"), "w", encoding="utf-8") as f:
        json.dump({"schema": "rob01bn.analysis_transfer/v1", "n_decisions": len(decs),
                   "reference_counts": {k: sum(1 for d in ledger if d["ref_identity"] == k)
                                        for k in ["SAME", "NOT_SAME", "CONFLICT", "UNRESOLVED"]},
                   "summary": summary, "by_family": fam_summary}, f, indent=1, ensure_ascii=False)

    # supplementary controls (separate instrument)
    ctl = build_controls()
    crows = []
    for c in ctl:
        cmap = {}
        for d in c["decisions"]:
            for arm in ARMS:
                for bud in ["medium", "high"]:
                    res = run_one(c["root"], d, arm, bud, cmap)
                    crows.append({"cid": c["cid"], "did": d["did"], "arm": arm, "budget": bud,
                                  "state": res["state"], "reason": res["reason"],
                                  "contract": c["contract"].get(d["did"]), "frozen_note": c["frozen_note"]})
    with open(os.path.join(EXP, "inputs", "rob01bn_controls_packets.json"), "w", encoding="utf-8") as f:
        json.dump([{k: v for k, v in c.items()} for c in ctl], f, indent=1, ensure_ascii=False)
    with open(os.path.join(EXP, "raw", "rob01bn", "controls_runs.json"), "w", encoding="utf-8") as f:
        json.dump(crows, f, indent=1, ensure_ascii=False)

    print("decisions:", len(decs), "rows:", len(rows), "frozen sha ok")
    for k, v in summary.items():
        print(k, {kk: vv for kk, vv in v.items() if kk != "reasons"}, v["reasons"])


if __name__ == "__main__":
    main()
