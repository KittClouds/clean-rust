"""B1 calibration builder. Produces blinded inputs for subagent passes and a private key.

Pass C1 (reassessment): 15 seeded-random D1-N1 grade-1 judgments, passages anonymised, shuffled.
Pass C2 (contrast): 15 pairs; each pair = one grade>=2 passage plus one grade-1 passage that shares the most
words with it for the same need. Passages anonymised, A/B order shuffled. No grades are shown.
The private key maps anonymous codes to original passage ids and first-pass grades. It is not given to any assessor.
"""
import json, random, re, os
B = "."
SEED = 20261203
def load(k):
    inp = {p["passage_id"]: p["text"] for p in json.load(open(f"grading/{k}_grader_input.json", encoding="utf-8"))["passages"]}
    g = {e["passage_id"]: e["grades"] for e in json.load(open(f"grading/{k}_grades.json", encoding="utf-8"))["grades"]}
    needs = {n["id"]: n["need"] for n in json.load(open(f"grading/{k}_grader_input.json", encoding="utf-8"))["information_needs"]}
    return inp, g, needs
def words(t): return set(re.findall(r"[a-z0-9]+", t.lower()))
rng = random.Random(SEED)
d1_in, d1_g, d1_need = load("D1")
d2_in, d2_g, d2_need = load("D2")

# ---- Pass C1: reassessment sample
pool = sorted(pid for pid, gr in d1_g.items() if str(gr["D1-N1"]) == "1")
sample = rng.sample(pool, 15)
c1_items, c1_key = [], []
order = list(range(15)); rng.shuffle(order)
for pos, idx in enumerate(order):
    pid = sample[idx]
    code = f"R{pos+1:02d}"
    c1_items.append({"item": code, "passage": d1_in[pid]})
    c1_key.append({"item": code, "passage_id": pid, "pilot": "D1", "need": "D1-N1", "first_pass_grade": d1_g[pid]["D1-N1"]})
c1_input = {"pass": "C1", "need_id": "D1-N1", "need": d1_need["D1-N1"], "items": c1_items}

# ---- Pass C2: contrast pairs
def pairs_for(pilot, inp, g, needs, need_id, high):
    out = []
    highs = [pid for pid, gr in g.items() if str(gr[need_id]) in high]
    lows = [pid for pid, gr in g.items() if str(gr[need_id]) == "1"]
    used = set()
    for h in sorted(highs):
        best = max((l for l in lows if l not in used), key=lambda l: len(words(inp[h]) & words(inp[l])) / max(1, len(words(inp[h]) | words(inp[l]))), default=None)
        if best is None:
            continue
        used.add(best)
        out.append({"pilot": pilot, "need_id": need_id, "contextual": h, "topical": best})
    return out
pairs = []
pairs += pairs_for("D2", d2_in, d2_g, d2_need, "D2-N1", {"2", "3"})
pairs += pairs_for("D1", d1_in, d1_g, d1_need, "D1-N1", {"2", "3"})
pairs += pairs_for("D2", d2_in, d2_g, d2_need, "D2-N2", {"2", "3"})
pairs += pairs_for("D1", d1_in, d1_g, d1_need, "D1-N2", {"2", "3"})
assert 12 <= len(pairs) <= 16, len(pairs)
c2_items, c2_key = [], []
rng2 = random.Random(SEED + 1)
for i, p in enumerate(pairs, 1):
    code = f"K{i:02d}"
    inp, need = (d2_in, d2_need) if p["pilot"] == "D2" else (d1_in, d1_need)
    flip = rng2.random() < 0.5
    a, b = (p["topical"], p["contextual"]) if flip else (p["contextual"], p["topical"])
    c2_items.append({"pair": code, "need_id": p["need_id"], "need": need[p["need_id"]], "A": inp[a], "B": inp[b]})
    c2_key.append({"pair": code, "pilot": p["pilot"], "need_id": p["need_id"], "A_passage_id": a, "B_passage_id": b,
                   "contextual_passage_id": p["contextual"], "topical_passage_id": p["topical"],
                   "first_pass_grades": {"A": (d2_g if p["pilot"]=="D2" else d1_g)[a][p["need_id"]], "B": (d2_g if p["pilot"]=="D2" else d1_g)[b][p["need_id"]]}})
c2_input = {"pass": "C2", "pairs": c2_items}

os.makedirs("grading/calibration", exist_ok=True)
json.dump(c1_input, open("grading/calibration/C1_input.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
json.dump(c2_input, open("grading/calibration/C2_input.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
json.dump({"seed": SEED, "C1_key": c1_key, "C2_key": c2_key, "note": "private: author-side only; never given to assessors"},
          open("grading/calibration/PRIVATE_KEY_calibration.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("C1 items", len(c1_items), "C2 pairs", len(c2_items))
print("pair breakdown", {k: sum(1 for p in pairs if (p['pilot'], p['need_id'])==k) for k in set((p['pilot'], p['need_id']) for p in pairs)})
