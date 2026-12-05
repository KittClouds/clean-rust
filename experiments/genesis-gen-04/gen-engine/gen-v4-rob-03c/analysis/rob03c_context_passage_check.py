"""ROB-03C C1 audit: independent structural check of the controlled-root partial-term passages.

Re-derives, from the frozen worlds and ledger only, whether each controlled root satisfies the construction
rules that the judgments depend on. Does not run the engine. Writes receipts/ROB03C_CONTEXT_PASSAGE_CHECK_V01.json.
"""
import json, os, re, collections

HERE = os.path.dirname(os.path.abspath(__file__))
FLIGHT = os.path.abspath(os.path.join(HERE, ".."))
W = json.load(open(os.path.join(FLIGHT, "instrument", "rob03c_worlds_v01.json"), encoding="utf-8"))["worlds"]
L = json.load(open(os.path.join(FLIGHT, "instrument", "rob03c_ledger_v01.json"), encoding="utf-8"))["entries"]
KEY_POOL = ["orinth", "veskar", "tulmic", "quorel", "brandt", "isolex", "marrow", "pelkin", "dravon", "sulfar",
            "kestrel", "lumen", "vantage", "ferrox", "norvane", "cistel"]

def toks(t):
    return set(re.findall(r"[a-z0-9]+", t.lower()))

conventions = []
report = {"schema": "rob03c.context_passage_check/v01", "worlds": {}, "violations": []}
for w in W:
    if not w["world_id"].startswith("ctrl-"):
        continue
    texts = [p["text"] for p in w["passages"]]
    partial = [i for i, t in enumerate(texts) if t.startswith("Partial note ")]
    # terms of this root from the first main query text (A B qa)
    q = next(e for e in L if e["world"] == w["world_id"] and e["qid"].endswith(":main:orig"))
    A, B, qa = q["text"].split()[:3]
    viol = []
    per_term = collections.Counter()
    for i in partial:
        tk = toks(texts[i])
        hits = [t for t in (A, B, qa) if t in tk]
        if len(hits) != 1:
            viol.append(("partial_term_count", w["world_id"], i, hits))
        per_term[hits[0] if hits else None] += 1
        if any(k in tk for k in KEY_POOL if k not in (A, B, qa)):
            viol.append(("partial_has_other_key", w["world_id"], i))
    # strong passages must contain the required terms of their need
    strong_main = set(q["strong"])
    for i in strong_main:
        tk = toks(texts[i])
        if not ({A, B, qa} <= tk):
            viol.append(("strong_missing_terms", w["world_id"], i))
    # every partial passage must be labelled context for every query of the root
    # Convention inherited from ROB-03A: for the main_constraint family the context list is the strong_qa set
    # (the D passages were never context for that query). Partial passages therefore carry grade 0 there.
    # Reported separately as a convention, not as a violation.
    for e in L:
        if e["world"] != w["world_id"]:
            continue
        missing = [i for i in partial if i not in set(e["context"])]
        if missing and ":main_constraint:" in e["qid"]:
            conventions.append(("partial_grade0_main_constraint", e["qid"], len(missing)))
            continue
        if missing:
            viol.append(("partial_not_context", e["qid"], len(missing)))
            break
    report["worlds"][w["world_id"]] = {
        "passages": len(texts), "partial": len(partial), "partial_per_query_term": dict(per_term),
        "strong_main": len(strong_main)}
    report["violations"].extend(viol)

report["violation_count"] = len(report["violations"])
report["conventions"] = {"count": len(conventions), "kind": "partial passages grade 0 for main_constraint (ROB-03A convention)", "roots": sorted({c[1].split(":")[0] for c in conventions})}
out = os.path.join(FLIGHT, "receipts", "ROB03C_CONTEXT_PASSAGE_CHECK_V01.json")
os.makedirs(os.path.dirname(out), exist_ok=True)
json.dump(report, open(out, "w", encoding="utf-8"), indent=1)
print("controlled worlds", len(report["worlds"]), "violations", report["violation_count"])
