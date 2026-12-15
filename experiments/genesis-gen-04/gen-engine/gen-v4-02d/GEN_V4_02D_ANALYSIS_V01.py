"""GEN-V4-02D structural-depth decoupling: offline analysis (stdlib only).
Joins frozen relevance judgments after replay. Writes GEN_V4_02D_RESULTS_V01.json.
Arms: D0 = V3-A (depth 10); D1 = fixed depth 24; D2 = dynamic Tier-1 protection; D3 = historical V3-AB.
"""
import hashlib
import json
import math
import random
import statistics
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
RAW = HERE / "raw"
ENG = HERE.parent
S01_QREL = ENG.parent.parent / "neon-standalone" / "instrument" / "s01_exhaustive_qrels_frozen.json"
R23_QREL = ENG / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json"
R23_COMP = ENG / "gate4-v02" / "judgments_v02" / "FINAL_COMPONENTS_R23.json"
R23_CORPUS = ENG / "gate4-v02" / "selection_v02" / "G4V2_AUTHOR_VIEW_R23_V01.json"
G4_RAW = ENG / "gate4-v02" / "results" / "GATE4_V02_RUN_R23_RAW.json"
S01_REG = ENG / "results" / "GEN_V3_MATH_RESULTS_V01.json"
ARMS = ["D0", "D1", "D2", "D3"]
NAMED = [("Q10", "G4V2-DOC-057"), ("Q44", "G4V2-DOC-139"), ("Q51", "G4V2-DOC-009"), ("Q56", "G4V2-DOC-199")]
BOOT = 10000
SEED = 20261202


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def load_qrels(pop):
    g = defaultdict(dict)
    if pop == "S01":
        for j in json.loads(S01_QREL.read_text(encoding="utf-8"))["judgments"]:
            g[j["query_id"]][int(j["doc_id"].split("-")[1]) - 1] = j["grade"]
    else:
        for r in json.loads(R23_QREL.read_text(encoding="utf-8"))["qrels"]:
            g[r["query_id"]][int(r["doc_id"].split("-")[-1]) - 1] = r["grade"]
    return g


def bytes_of(corpus_docs):
    return {i: len(d["title"].encode()) + len(d["text"].encode()) for i, d in enumerate(corpus_docs)}


def main():
    res = {"schema": "genesis.gen_v4_02d.results/v1", "arms": {"D0": "V3-A depth 10", "D1": "fixed depth 24",
           "D2": "dynamic Tier-1 protection max(K_R, min(K1,24))", "D3": "historical V3-AB reference (identical configuration to D1 in source)"},
           "inputs_sha256": {"S01_qrels": sha(S01_QREL), "R23_qrels": sha(R23_QREL)}}
    r23_docs = json.loads(R23_CORPUS.read_text(encoding="utf-8"))["docs"]
    byte_map = bytes_of(r23_docs) if len(r23_docs) == 200 else {}
    comps = {c["query_id"]: c["components"] for c in json.loads(R23_COMP.read_text(encoding="utf-8"))["questions"]}
    g4 = json.loads(G4_RAW.read_text(encoding="utf-8"))
    s01reg = json.loads(S01_REG.read_text(encoding="utf-8"))["s01_systems"]

    # ---- parity -------------------------------------------------------------------------------
    parity = {}
    refs = {"D0": "V3-A", "D1": "V3-AB", "D3": "V3-AB"}
    for arm in ["D0", "D1", "D3"]:
        d = json.loads((RAW / f"V4_R23_{arm}.json").read_text(encoding="utf-8"))
        ref = {r["query_id"]: r for r in g4["profiles"][refs[arm]]["per_query"]}
        mm = 0
        for q in d["queries"]:
            if "refusal" in q or "refusal" in ref[q["query_id"]]:
                mm += 0 if ("refusal" in q and "refusal" in ref[q["query_id"]]) else 1
                continue
            if q["menu"] != ref[q["query_id"]]["menu"] or q["delivered"] != ref[q["query_id"]]["delivered"]:
                mm += 1
        parity[f"R23 {arm} vs frozen {refs[arm]}"] = mm
    s01_ref = {x.get("arm"): x for x in s01reg}
    for arm, name in [("D0", "V3-A"), ("D1", "V3-AB"), ("D3", "V3-AB")]:
        d = json.loads((RAW / f"V4_S01_{arm}.json").read_text(encoding="utf-8"))
        ref = {r["query_id"]: r for r in s01_ref[name]["per_query"]}
        mm = 0
        for q in d["queries"]:
            if "refusal" in q:
                mm += 1
                continue
            top = [int(x) for x in q["menu"][:10]]
            regtop = [int(str(x).split("-")[1]) - 1 for x in ref[q["query_id"]]["top10"]]
            if top != regtop:
                mm += 1
        parity[f"S01 {arm} top10 vs registered {name}"] = mm
    res["parity_mismatches"] = parity

    # ---- per arm metrics --------------------------------------------------------------------------
    out = {}
    for pop in ["S01", "R23"]:
        grades = load_qrels(pop)
        per = {}
        for arm in ARMS:
            d = json.loads((RAW / f"V4_{pop}_{arm}.json").read_text(encoding="utf-8"))
            rows = {}
            for q in d["queries"]:
                qid = q["query_id"]
                if "refusal" in q:
                    rows[qid] = {"refused": True}
                    continue
                g = grades[qid]
                deliv = set(q["delivered"])
                menu = q["menu"][:24]
                trace = q["trace"]
                inv = len(trace)
                scored = sum(1 for t in trace if t[3])
                tier1_inv = [t for t in trace if t[2] == 0]
                tier1_scored = sum(1 for t in tier1_inv if t[3])
                b4 = {t[0] for t in trace if not t[3] and g.get(t[0] - 0, 0) >= 2} if False else None
                strong = {d_ for d_, v in g.items() if v >= 2}
                rel1 = {d_ for d_, v in g.items() if v >= 1}
                rec = {
                    "refused": False,
                    "strong_total": len(strong),
                    "strong_delivered": len(deliv & strong),
                    "recall_strong_delivered": (len(deliv & strong) / len(strong)) if strong else None,
                    "relevant1_delivered": len(deliv & rel1),
                    "delivered_items": len(q["delivered"]),
                    "delivered_bytes": sum(byte_map.get(x, 0) for x in q["delivered"]),
                    "structural_evaluations": scored,
                    "inventory_size": inv,
                    "tier1_inventory": len(tier1_inv),
                    "tier1_scored": tier1_scored,
                    "strong_inventory_not_scored": sum(1 for t in trace if not t[3] and g.get(t[0], 0) >= 2),
                    "strong_delivered_ids": sorted(deliv & strong),
                    "menu_size": len(q["menu"]),
                }
                if pop == "R23" and qid in comps:
                    cover = []
                    for c in comps[qid]:
                        ids = {int(x.split("-")[-1]) - 1 for x in c["doc_ids"]}
                        cover.append(bool(ids & deliv))
                    rec["components_total"] = len(cover)
                    rec["components_covered"] = sum(cover)
                    rec["complete_multiwitness"] = all(cover)
                rows[qid] = rec
            per[arm] = {"per_query": rows, "timing": d["timing"]}
        # aggregates and paired contrasts against D0 and D1
        agg = {}
        for arm in ARMS:
            rows = per[arm]["per_query"]
            live = [r for r in rows.values() if not r.get("refused")]
            def mean(key, subset=None):
                vals = [r[key] for r in live if r.get(key) is not None and (subset is None or subset(r))]
                return (sum(vals) / len(vals)) if vals else None
            rec_strong = [r["recall_strong_delivered"] for r in live if r["recall_strong_delivered"] is not None]
            agg[arm] = {
                "answered_queries": len(live), "refused_queries": len(rows) - len(live),
                "mean_recall_strong": sum(rec_strong) / len(rec_strong) if rec_strong else None,
                "strong_delivered_total": sum(r["strong_delivered"] for r in live),
                "mean_items": mean("delivered_items"), "total_items": sum(r["delivered_items"] for r in live),
                "mean_bytes": mean("delivered_bytes"), "total_bytes": sum(r["delivered_bytes"] for r in live),
                "mean_structural_evaluations": mean("structural_evaluations"),
                "strong_inventory_not_scored_total": sum(r["strong_inventory_not_scored"] for r in live),
                "tier1_inventory_total": sum(r["tier1_inventory"] for r in live),
                "tier1_scored_total": sum(r["tier1_scored"] for r in live),
                "timing": per[arm]["timing"],
            }
            if pop == "R23":
                cq = [r for r in live if "complete_multiwitness" in r]
                agg[arm]["complete_multiwitness_rate"] = (sum(1 for r in cq if r["complete_multiwitness"]) / len(cq)) if cq else None
        # regressions and paired strong-recall differences
        contrasts = {}
        base_rows = per["D0"]["per_query"]
        for arm in ["D1", "D2", "D3"]:
            regress, gains, pairs = [], [], []
            for qid, r0 in base_rows.items():
                r1 = per[arm]["per_query"][qid]
                if r0.get("refused") or r1.get("refused"):
                    continue
                a, b = set(r0["strong_delivered_ids"]), set(r1["strong_delivered_ids"])
                lost, won = sorted(a - b), sorted(b - a)
                if lost:
                    regress.append({"query_id": qid, "lost": lost})
                if won:
                    gains.append({"query_id": qid, "gained": won})
                if r0["strong_total"]:
                    pairs.append(r1["recall_strong_delivered"] - r0["recall_strong_delivered"])
            pos_ = sum(1 for x in pairs if x > 0)
            neg_ = sum(1 for x in pairs if x < 0)
            # bootstrap over queries
            rng = random.Random(SEED)
            boots = []
            if pairs:
                for _ in range(BOOT):
                    s = 0.0
                    for _ in range(len(pairs)):
                        s += pairs[rng.randrange(len(pairs))]
                    boots.append(s / len(pairs))
                boots.sort()
                ci = [boots[int(0.025 * BOOT)], boots[int(0.975 * BOOT) - 1]]
            else:
                ci = None
            contrasts[f"{arm}_minus_D0"] = {
                "queries_with_strong": len(pairs),
                "mean_difference_recall_strong": (sum(pairs) / len(pairs)) if pairs else None,
                "ci95": ci, "wins": pos_, "losses": neg_,
                "regressions_strong_lost": regress, "gains_strong_recovered": gains,
            }
        out[pop] = {"aggregates": agg, "contrasts_vs_D0": contrasts}
    res["populations"] = out

    # ---- named witness boundary traces (R23) ---------------------------------------------------
    named = {}
    for qid, doc in NAMED:
        ext = int(doc.split("-")[-1]) - 1
        entry = {}
        for arm in ARMS:
            d = json.loads((RAW / f"V4_R23_{arm}.json").read_text(encoding="utf-8"))
            q = next(x for x in d["queries"] if x["query_id"] == qid)
            if "refusal" in q:
                entry[arm] = {"refusal": q["refusal"]}
                continue
            t = next((x for x in q["trace"] if x[0] == ext), None)
            if t is None:
                entry[arm] = {"in_inventory": False, "delivered": ext in q["delivered"], "menu": ext in q["menu"]}
            else:
                entry[arm] = {"in_inventory": True, "tier": t[2], "prerank": t[1], "structurally_scored": t[3],
                              "final_rank": t[4], "menu": ext in q["menu"], "delivered": ext in q["delivered"]}
        named[f"{qid}|{doc}"] = entry
    res["named_witness_traces"] = named

    # ---- D2 protection verification (Tier-1 inventory members under pre-structural ordering) -----
    prot = {}
    for pop in ["S01", "R23"]:
        d0 = json.loads((RAW / f"V4_{pop}_D0.json").read_text(encoding="utf-8"))
        d2 = json.loads((RAW / f"V4_{pop}_D2.json").read_text(encoding="utf-8"))
        tot_t1 = protected_d2 = beyond10_t1 = 0
        k1_values = []
        for q0, q2 in zip(d0["queries"], d2["queries"]):
            if "refusal" in q2:
                continue
            t1 = [t for t in q2["trace"] if t[2] == 0]
            k1_values.append(len(t1))
            tot_t1 += len(t1)
            protected_d2 += sum(1 for t in t1 if t[3])
            beyond10_t1 += sum(1 for t in t1 if t[1] >= 10)
        prot[pop] = {"tier1_inventory_members": tot_t1, "tier1_scored_under_D2": protected_d2,
                     "tier1_scored_fraction_under_D2": (protected_d2 / tot_t1) if tot_t1 else None,
                     "tier1_members_beyond_prerank_10": beyond10_t1,
                     "mean_K1_per_query": (sum(k1_values) / len(k1_values)) if k1_values else None}
    res["D2_tier1_protection_verification"] = prot

    (HERE / "GEN_V4_02D_RESULTS_V01.json").write_text(json.dumps(res, indent=1, ensure_ascii=False, default=str), encoding="utf-8", newline="\n")
    print(json.dumps({"parity": parity, "D2": prot}, indent=1, default=str))
    for pop in out:
        for arm in ARMS:
            a = out[pop]["aggregates"][arm]
            print(pop, arm, {k: (round(v, 3) if isinstance(v, float) else v) for k, v in a.items() if k != "timing"})


if __name__ == "__main__":
    main()
