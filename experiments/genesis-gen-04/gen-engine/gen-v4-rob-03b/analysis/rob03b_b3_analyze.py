"""ROB-03B B3 analysis: functional capacity on the controlled instrument (V01).
Inputs: instrument/rob03b_b3_worlds_v01.json (query_meta), instrument/rob03b_b3_truth_v01.json,
        raw/b3_c128_fresh_v01.json (candidate), raw/b3_p32w1h_fresh_v01.json (parent W1-H).
Root is the independent unit. No pass/fail threshold on utility; descriptive contrasts only."""
import json, struct, statistics as st
from pathlib import Path
from collections import defaultdict

BASE = Path(__file__).resolve().parent.parent
inst = BASE / "instrument"
raw = BASE / "raw"
worlds = json.load(open(inst / "rob03b_b3_worlds_v01.json"))["worlds"]
truth = json.load(open(inst / "rob03b_b3_truth_v01.json"))
cand = json.load(open(raw / "b3_c128_fresh_v01.json"))
par = json.load(open(raw / "b3_p32w1h_fresh_v01.json"))

def f32(bits):
    return struct.unpack("<f", struct.pack("<I", bits))[0]

def analyse(run):
    rows = []
    recs = {r["qid"]: r for r in run["records"]}
    for w in worlds:
        root = w["world_id"]
        t = truth[root]["needs"]
        for qm in w["query_meta"]:
            r = recs[qm["qid"]]
            ni, cls = str(qm["need"]), qm["class"]
            n = t[ni]
            m = n["m"]
            if r["refusal"] is not None:
                rows.append(dict(root=root, need=int(ni), cls=cls, width=qm["width"], m=m, k=n["k"],
                                 accepted=False, refusal=r["refusal"]))
                continue
            D = set(r["delivered"])
            E = set(r["inventory"])
            C = {x[0] for x in r["scored"]}
            cov = {x[0]: f32(x[1]) for x in [[a, b] for a, b in r["touched"]]} if False else {}
            touched = {a: f32(b) for a, b in r["touched"]}
            wit = n["witness"]
            def stage(d):
                if d in D: return "delivered"
                if d not in E: return "not_eligible"
                if d not in C: return "eligible_not_scored"
                return "scored_not_delivered"
            wit_stage = [stage(d) for d in wit]
            rows.append(dict(
                root=root, need=int(ni), cls=cls, width=qm["width"], m=m, k=n["k"], accepted=True,
                refusal=None, group_count=r["group_count"],
                obligation_coverage=sum(1 for d in wit if d in D) * n["B"] / m,
                witnesses_delivered=sum(1 for d in wit if d in D),
                near_miss_delivered=sum(1 for d in n["near_miss"] if d in D),
                decoy_delivered=sum(1 for d in n["decoy"] if d in D),
                decoy_pool=sum(1 for d in n["decoy"] if d in C),
                distractorA_delivered=sum(1 for d in n["distractorA"] if d in D),
                distractorB_delivered=sum(1 for d in n["distractorB"] if d in D),
                background_delivered=sum(1 for i, role in enumerate(truth[root]["passage_roles"])
                                         if role["role"] == "background" and i in D),
                eligible_E=len(E), scored_C=len(C), delivered_D=len(D),
                witness_stage=wit_stage,
                touched_witness_cov_min=min((touched[d] for d in wit if d in touched), default=None),
                admitted_distractor_cov_max=max((touched[d] for d in n["distractorA"] + n["distractorB"]
                                                 if d in C and d in touched), default=None),
            ))
    return rows

cr = analyse(cand)
pr = analyse(par)

def summarise(rows, label):
    print(f"== {label}")
    keys = sorted({(r["need"], r["cls"]) for r in rows if r["accepted"]})
    for need, cls in keys:
        sel = [r for r in rows if r["accepted"] and r["need"] == need and r["cls"] == cls]
        if not sel: continue
        width = sel[0]["width"]
        cov = [r["obligation_coverage"] for r in sel]
        wd = sum(r["witnesses_delivered"] for r in sel)
        nmd = sum(r.get("near_miss_delivered", 0) for r in sel)
        dcd = sum(r.get("decoy_delivered", 0) for r in sel)
        mdA = sum(r["distractorA_delivered"] for r in sel)
        mdB = sum(r["distractorB_delivered"] for r in sel)
        E = st.mean(r["eligible_E"] for r in sel)
        print(f"need {need} m={sel[0]['m']} k={sel[0]['k']} {cls} width={width:3d} roots={len(sel)} "
              f"cov_mean={st.mean(cov):.3f} cov_min={min(cov):.3f} witnesses={wd} nearmiss={nmd} decoys={dcd} distA={mdA} distB={mdB} E_mean={E:.1f}")

summarise(cr, "candidate C128 (fresh)")
summarise(pr, "parent W1-H P32 (fresh; accepted only)")

# Availability
acc = defaultdict(lambda: [0, 0])
for r in cr:
    acc[r["cls"]][0 if r["accepted"] else 1] += 1
print("candidate availability (accepted, refused):", dict(acc))
acc = defaultdict(lambda: [0, 0])
for r in pr:
    acc[r["cls"]][0 if r["accepted"] else 1] += 1
print("parent availability (accepted, refused):", dict(acc))

# Witness stage decomposition (candidate, undelivered witnesses)
stages = defaultdict(int)
for r in cr:
    if r["accepted"]:
        for s in r["witness_stage"]:
            stages[(r["cls"], s)] += 1
print("candidate witness stage counts by class:")
for k in sorted(stages): print("  ", k, stages[k])

# Per-root contrasts (root is unit): mean coverage per root for each (need, class) with width > 32 vs baselines
def root_cov(rows, need, cls):
    out = {}
    for r in rows:
        if r["accepted"] and r["need"] == need and r["cls"] == cls:
            out[r["root"]] = r["obligation_coverage"]
    return out

contrasts = {}
for need in range(len(truth["dev1"]["needs"])):
    W1 = root_cov(cr, need, "W1"); W2 = root_cov(cr, need, "W2"); W3 = root_cov(cr, need, "W3"); W4 = root_cov(cr, need, "W4")
    roots = sorted(W1)
    def diff(a, b):
        return [a[r] - b[r] for r in roots if r in a and r in b]
    contrasts[need] = {
        "W3_minus_W1": diff(W3, W1), "W2_minus_W1": diff(W2, W1), "W4_minus_W1": diff(W4, W1),
        "W3r_minus_W1": diff(root_cov(cr, need, "W3r"), W1),
        "W4_minus_W3": diff(W4, W3)}
    print(f"need {need}: mean(W3r-W1)={st.mean(contrasts[need]['W3r_minus_W1']):+.3f} mean(W3-W1)={st.mean(contrasts[need]['W3_minus_W1']):+.3f} "
          f"mean(W2-W1)={st.mean(contrasts[need]['W2_minus_W1']):+.3f} "
          f"mean(W4-W1)={st.mean(contrasts[need]['W4_minus_W1']):+.3f} "
          f"mean(W4-W3)={st.mean(contrasts[need]['W4_minus_W3']):+.3f}")

# Admission-bar evidence: admitted vs excluded coverage in candidate rows (min admitted witness coverage)
admitted_min = [r["touched_witness_cov_min"] for r in cr if r["accepted"] and r["touched_witness_cov_min"] is not None]
print("touched witness coverage min per query (median, min):", round(st.median(admitted_min), 4), round(min(admitted_min), 4))

out = {"schema": "rob03b.b3_analysis/v1", "candidate_rows": cr, "parent_rows": pr, "contrasts": contrasts,
       "availability_candidate": {k: v for k, v in acc.items()}}
json.dump(out, open(BASE / "analysis_out" / "rob03b_b3_analysis_v01.json", "w"), indent=1, default=str)
print("wrote analysis_out/rob03b_b3_analysis_v01.json")
