"""ROB-03A A2-A7 analysis over the frozen native run records. Read-only: consumes raw native output and
the frozen ledger; no native code is executed here.

Outputs: receipts and analysis tables under gen-v4-rob-03a/analysis_out.
"""
import json
import math
import os
import re
import struct
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
INST = os.path.join(ROOT, "instrument")
RAW = os.path.join(ROOT, "raw")
OUT = os.path.join(ROOT, "analysis_out")
os.makedirs(OUT, exist_ok=True)


def f32(bits):
    return struct.unpack("<f", struct.pack("<I", bits))[0]


def idf(n, df):
    return math.log(1.0 + (n - df + 0.5) / (df + 0.5))


def load():
    worlds = {w["world_id"]: w for w in json.load(open(os.path.join(INST, "rob03a_worlds_v02.json"), encoding="utf-8"))["worlds"]}
    ledger = {e["qid"]: e for e in json.load(open(os.path.join(INST, "rob03a_ledger_v02.json"), encoding="utf-8"))["entries"]}
    fresh = {r["qid"] + "|" + r["world"]: r for r in json.load(open(os.path.join(RAW, "native_fresh_v02.json"), encoding="utf-8"))["records"]}
    shared = {r["qid"] + "|" + r["world"]: r for r in json.load(open(os.path.join(RAW, "native_shared_v02.json"), encoding="utf-8"))["records"]}
    return worlds, ledger, fresh, shared


def key(qid, wid):
    return qid + "|" + wid


def same_state(a, b):
    return (a["refusal"] == b["refusal"] and a["menu"] == b["menu"] and a["delivered"] == b["delivered"]
            and a["scored"] == b["scored"] and a["touched"] == b["touched"] and a["group_count"] == b["group_count"])


def boundary_of(rec, ext):
    """Earliest stage at which a passage leaves the ladder (order: touched, inventory, K_A, scored, menu, delivered)."""
    touched = {x[0] for x in rec["touched"]}
    if ext not in touched:
        return "accessibility (untouched)"
    inv = rec["inventory"]
    if ext not in inv:
        return "eligibility (touched, not eligible)"
    if inv.index(ext) >= 150:
        return "acquisition cap K_A"
    scored = {x[0] for x in rec["scored"]}
    if ext not in scored:
        return "structural depth K_R"
    if ext not in rec["menu"]:
        return "menu"
    if ext not in rec["delivered"]:
        return "packing"
    return "delivered"


def main():
    worlds, ledger, fresh, shared = load()
    qids = list(ledger.values())
    report = {"schema": "rob03a.analysis/v01", "queries": len(qids)}

    # A2 integrity: observation parity and fresh-versus-shared history effect
    parity_fail = [k for k, r in fresh.items() if not r["parity_obs_on_off"]]
    hist_diff = [k for k in fresh if not same_state(fresh[k], shared[k])]
    report["integrity"] = {"obs_on_off_mismatches_fresh": len(parity_fail),
                           "obs_on_off_mismatches_shared": sum(1 for r in shared.values() if not r["parity_obs_on_off"]),
                           "fresh_vs_shared_state_differences": len(hist_diff),
                           "fresh_vs_shared_examples": [{"key": k, "family": ledger[k.split("|")[0]]["family"]} for k in hist_diff[:10]]}

    # refusals
    refus = Counter()
    for e in qids:
        r = fresh[key(e["qid"], e["world"])]
        refus[(e["family"], r["refusal"] or "accepted")] += 1
    report["refusals_by_family"] = {f"{k[0]}|{k[1]}": v for k, v in sorted(refus.items()) if k[1] != "accepted"}

    # group count versus raw tokens
    gc = []
    for e in qids:
        r = fresh[key(e["qid"], e["world"])]
        if r["refusal"] is None:
            raw = len(e["text"].split())
            gc.append((e["family"], raw, r["group_count"]))
    report["group_count_vs_whitespace_tokens"] = {
        "identical_all": sum(1 for _, a, b in gc if a == b), "differ": sum(1 for _, a, b in gc if a != b),
        "differ_by_family": dict(Counter(f for f, a, b in gc if a != b))}

    # E0 invariance: identical effective state with the original
    e0 = defaultdict(lambda: [0, 0])
    e0_fail = []
    for e in qids:
        if e["class"] != "E0":
            continue
        base = ledger.get(e["qid"].rsplit(":", 1)[0] + ":orig")
        if base is None:
            continue
        a = fresh[key(e["qid"], e["world"])]
        b = fresh[key(base["qid"], base["world"])]
        ok = same_state(a, b)
        e0[e["family"]][0 if ok else 1] += 1
        if not ok:
            e0_fail.append({"qid": e["qid"], "family": e["family"]})
    report["E0_invariance"] = {fam: {"identical": v[0], "differ": v[1]} for fam, v in e0.items()}
    report["E0_differences"] = e0_fail[:20]

    # F: dilution (coverage) predictions. Predicted C'(d) = sum_{groups matched by d} w_j / sum_j w_j,
    # with w_j = idf(n, df_j) for in-lexicon tokens and 0 for OOV tokens (VisibleOnly, V02 parent).
    dil = defaultdict(lambda: {"docs": 0, "exact_within_1e-6": 0, "max_abs_residual": 0.0, "sum_abs_residual": 0.0})
    dil_examples = []
    for e in qids:
        if e["family"] not in ("T07a", "T07b", "T08a", "T08b", "T06a", "T04a", "T01a", "T02a", "T03a"):
            continue
        base = ledger.get(e["qid"].rsplit(":", 1)[0] + ":orig")
        wid = e["world"]
        texts = [p["text"] for p in worlds[wid]["passages"]]
        n = len(texts)
        post = defaultdict(set)
        for i, t in enumerate(texts):
            for tok in set(re.findall(r"[a-z0-9_]+", t.lower())):
                post[tok].add(i)
        def predicted(qtext):
            toks = re.findall(r"[A-Za-z0-9_]+", qtext.lower())
            ws = []
            for tok in toks:
                df = len(post.get(tok, ()))
                ws.append((tok, idf(n, df) if df > 0 else 0.0))
            W = sum(w for _, w in ws)
            if W <= 0:
                return {}
            cov = defaultdict(float)
            for tok, w in ws:
                for d in post.get(tok, ()):
                    cov[d] += w / W
            return cov
        rec = fresh[key(e["qid"], wid)]
        if rec["refusal"] is not None or base is None:
            continue
        pred = predicted(e["text"])
        obs = {x[0]: f32(x[1]) for x in rec["touched"]}
        if len(obs) == 0:
            continue
        for d, c in obs.items():
            if c >= 1.0 - 1e-6:
                continue
            p = pred.get(d, 0.0)
            res = c - p
            s = dil[e["root_kind"] + "|" + e["family"]]
            s["docs"] += 1
            s["exact_within_1e-6"] += 1 if abs(res) < 1e-6 else 0
            s["max_abs_residual"] = max(s["max_abs_residual"], abs(res))
            s["sum_abs_residual"] += abs(res)
    report["dilution_coverage_residuals"] = dict(dil)
    report["dilution_note"] = ("Predictor is literal-only (w_j = idf for in-lexicon tokens, 0 for OOV). It is exact on controlled roots "
                               "(no stemmed credit). Natural residuals are expected from stem credit (STEM_DEFAULT quality 0.80) that the predictor does not model.")
    # K_A binding check and group-count differences
    maxE = max((len(r["inventory"]) for r in fresh.values() if r["refusal"] is None), default=0)
    report["acquisition_cap"] = {"max_eligible_E": maxE, "queries_with_E_ge_150": sum(1 for r in fresh.values() if len(r["inventory"]) >= 150)}
    report["group_count_differs_examples"] = sorted({ledger[k.split("|")[0]]["text"] for k, r in fresh.items()
        if r["refusal"] is None and ledger[k.split("|")[0]]["family"] == "orig" and len(ledger[k.split("|")[0]]["text"].split()) != r["group_count"]})

    # G: boundary residuals (strong and contextual relevance, original versus transformed)
    bnd = defaultdict(Counter)
    recov = defaultdict(Counter)
    for e in qids:
        if e["family"] == "orig" or e["family"] == "D":
            continue
        base = ledger.get(e["qid"].rsplit(":", 1)[0] + ":orig")
        if base is None:
            continue
        a = fresh[key(base["qid"], base["world"])]
        b = fresh[key(e["qid"], e["world"])]
        if b["refusal"] is not None:
            bnd[e["family"]]["refused"] += len([x for x in base["strong"] if x in a["delivered"]])
            continue
        strong = set(e["strong"])
        lost = [x for x in a["delivered"] if x in strong and x not in b["delivered"]]
        gained = [x for x in b["delivered"] if x in strong and x not in a["delivered"]]
        for x in lost:
            bnd[e["family"]][boundary_of(b, x)] += 1
        for x in gained:
            recov[e["family"]][boundary_of(a, x)] += 1
    report["strong_loss_boundaries"] = {k: dict(v) for k, v in bnd.items()}
    report["strong_gain_origin_boundaries"] = {k: dict(v) for k, v in recov.items()}

    # F/H: utility per query and family-level robustness (D definitions from the plan)
    util = {}
    for e in qids:
        r = fresh[key(e["qid"], e["world"])]
        if r["refusal"] is not None:
            us = uc = 0
        else:
            us = sum(1 for x in r["delivered"] if x in set(e["strong"]))
            uc = sum(1 for x in r["delivered"] if x in set(e["context"]) and x not in set(e["strong"]))
        util[e["qid"]] = {"strong_delivered": us, "context_delivered": uc, "refused": r["refusal"] is not None,
                          "family": e["family"], "class": e["class"], "world": e["world"], "partition": e["partition"],
                          "root_kind": e["root_kind"], "origin_orig": e["qid"].rsplit(":", 1)[0] + ":orig"}
    fam_stats = defaultdict(lambda: {"n": 0, "mean_strong": 0.0, "refusals": 0})
    for q, u in util.items():
        s = fam_stats[(u["root_kind"], u["family"], u["class"])]
        s["n"] += 1
        s["mean_strong"] += u["strong_delivered"]
        s["refusals"] += 1 if u["refused"] else 0
    report["utility_by_family"] = {"|".join(k): {"n": v["n"], "mean_strong_delivered": round(v["mean_strong"] / v["n"], 3), "refusals": v["refusals"]}
                                   for k, v in sorted(fam_stats.items())}
    # worst-family loss relative to original, within each origin query family
    loss = []
    for q, u in util.items():
        if u["family"] in ("orig", "D"):
            continue
        base = util.get(u["origin_orig"])
        if base is None:
            continue
        loss.append({"qid": q, "family": u["family"], "class": u["class"], "root_kind": u["root_kind"],
                     "delta_strong": u["strong_delivered"] - base["strong_delivered"]})
    report["delta_strong_vs_original_by_family"] = {}
    agg = defaultdict(list)
    for l in loss:
        agg[(l["root_kind"], l["family"], l["class"])].append(l["delta_strong"])
    for k, v in sorted(agg.items()):
        report["delta_strong_vs_original_by_family"]["|".join(k)] = {
            "n": len(v), "mean": round(sum(v) / len(v), 3), "min": min(v), "max": max(v),
            "unchanged": sum(1 for x in v if x == 0), "lost_some": sum(1 for x in v if x < 0), "gained_some": sum(1 for x in v if x > 0)}

    # H: resource (operation-count proxies exported by the native observation path)
    res = defaultdict(lambda: defaultdict(list))
    for e in qids:
        r = fresh[key(e["qid"], e["world"])]
        if r["refusal"] is not None:
            continue
        base = ledger.get(e["qid"].rsplit(":", 1)[0] + ":orig")
        if base is None:
            continue
        b = fresh[key(base["qid"], base["world"])]
        for name, x, y in (("touched", len(r["touched"]), len(b["touched"])),
                           ("eligible_E", len(r["inventory"]), len(b["inventory"])),
                           ("scored", len(r["scored"]), len(b["scored"])),
                           ("delivered", len(r["delivered"]), len(b["delivered"]))):
            if y > 0:
                res[(e["root_kind"], e["family"])][name].append(x / y)
    report["resource_amplification_median_vs_original"] = {
        "|".join(k): {n: round(sorted(v)[len(v) // 2], 3) for n, v in d.items()} for k, d in sorted(res.items())}


    # Acquisition-prefix reconstruction (C14): scored set equals the first min(E, K_A, K_R) inventory identities.
    recon_ok = recon_bad = bind_cases = 0
    for k, r in fresh.items():
        if r["refusal"] is not None:
            continue
        E = len(r["inventory"])
        if E >= 150:
            bind_cases += 1
        exp = set(r["inventory"][:min(E, 150, 24)])
        if set(x[0] for x in r["scored"]) == exp:
            recon_ok += 1
        else:
            recon_bad += 1
    report["admitted_prefix_reconstruction"] = {"queries_checked": recon_ok + recon_bad, "exact": recon_ok,
                                                "failures": recon_bad, "queries_with_E_ge_K_A": bind_cases}

    # A6 family robustness over the E-class formulations of each original query (original included)
    fam_rob = []
    origins = {e["qid"]: e for e in qids if e["family"] == "orig" and e["class"] == "orig"}
    for oq, oe in origins.items():
        members = [oq] + [e["qid"] for e in qids if e["qid"].startswith(oq.rsplit(":", 1)[0] + ":") and e["class"] in ("E0", "E1")]
        vals = [util[m]["strong_delivered"] for m in members if m in util]
        if not vals:
            continue
        u0 = util[oq]["strong_delivered"]
        fam_rob.append({"origin": oq, "root_kind": oe["root_kind"], "members": len(vals),
                        "U_min": min(vals), "U_mean": round(sum(vals) / len(vals), 3), "D_max": u0 - min(vals)})
    report["family_robustness_E_classes"] = {
        "families": len(fam_rob),
        "by_root_kind": {k: {"families": sum(1 for f in fam_rob if f["root_kind"] == k),
                              "mean_Dmax": round(sum(f["D_max"] for f in fam_rob if f["root_kind"] == k) / max(1, sum(1 for f in fam_rob if f["root_kind"] == k)), 3),
                              "families_with_loss": sum(1 for f in fam_rob if f["root_kind"] == k and f["D_max"] > 0)} for k in ("controlled", "natural", "boundary")},
        "per_family": fam_rob}

    with open(os.path.join(OUT, "rob03a_analysis_v02.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, indent=1, ensure_ascii=False)
    print(json.dumps({k: report[k] for k in ("integrity", "refusals_by_family", "E0_invariance")}, indent=1)[:3000])


if __name__ == "__main__":
    main()
