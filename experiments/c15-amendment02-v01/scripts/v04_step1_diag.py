"""15A-v04 Step 1: read-only diagnosis of retired v03's 55 shared runs >=16 words, plus blind G_16 component census.
No split label is read or used in the component census. Writes only into c15-amendment02-v01/results."""
import gzip, hashlib, importlib.util, json, os, sys, time
from collections import Counter, defaultdict
T0 = time.process_time()
ROOT = r"c:\code land\clean-rust"
EXP = ROOT + r"\experiments"
spec = importlib.util.spec_from_file_location("v03b", EXP + r"\omega-book-v03\scripts\build_omega_book_v03.py")
v03 = importlib.util.module_from_spec(spec); spec.loader.exec_module(v03)  # defines functions only; main() not invoked
manifest, mbytes = v03.read_locked_source_manifest()
items, texts = v03.load_old_items(manifest)           # canonicalized texts (RFC canonicalizer applied), no writes
toks = {i["item_id"]: v03.tokenize(texts[i["item_id"]]) for i in items}
fam = {i["item_id"]: i["split_group"] for i in items}
N = 16
# 16-gram doc frequency (exact tuples)
occ = defaultdict(set)
for iid, t in toks.items():
    for k in range(len(t) - N + 1):
        occ[tuple(t[k:k + N])].add(iid)
shared = {g: s for g, s in occ.items() if len(s) > 1}
# --- v03 run witnesses
pre = json.load(open(EXP + r"\omega-book-v03\run-15a-v03-a002\15A-V03-PRESEAL-RECEIPT-V01.json", encoding="utf-8"))
runs = pre["long_shared_runs"]["run_witnesses"]
rows = []
for r in runs:
    a = toks[r["dev_item"]]; s = r["dev_token_start"]; n = r["word_count"]
    seg = a[s:s + n]
    # df of the first and the middle 16-gram of the run
    dfs = [len(occ[tuple(seg[k:k + N])]) for k in range(0, max(1, n - N + 1))]
    rows.append({"dev_item": r["dev_item"], "confirm_item": r["confirm_item"], "words": n, "max_df": max(dfs), "min_df": min(dfs),
                 "preview": " ".join(seg[:14])})
rows.sort(key=lambda x: -x["words"])
# --- blind G16 census: union-find over families, glue = shared 16-gram
parent = {f: f for f in set(fam.values())}
def find(x):
    while parent[x] != x:
        parent[x] = parent[parent[x]]; x = parent[x]
    return x
glue_edges = Counter()
for g, s in shared.items():
    fs = sorted({fam[i] for i in s})
    for f in fs[1:]:
        ra, rb = find(fs[0]), find(f)
        if ra != rb: parent[ra] = rb
    for f in fs[1:]:
        glue_edges[(fs[0], f)] += 1
comps = defaultdict(list)
for f in parent: comps[find(f)].append(f)
members = defaultdict(int); 
for i in items: members[find(fam[i["item_id"]])] += 1
census = sorted(([sorted(v), sum(members[find(x)] for x in [v[0]])] for v in comps.values()), key=lambda z: -z[1])
census = [{"families": c, "items": n} for c, n in census]
# df distribution of shared 16-grams
dfdist = Counter(len(s) for s in shared.values())
out = {"schema": "C15-15A-V04-DIAG-V03-RUNS-v1", "read_only": True, "n_runs_v03": len(rows), "runs_top20": rows[:20],
       "runs_df_ge3": sum(1 for r in rows if r["max_df"] >= 3), "runs_words_ge100": sum(1 for r in rows if r["words"] >= 100),
       "shared_16gram_unique": len(shared), "shared_16gram_df_distribution": dict(sorted(dfdist.items())),
       "g16_components": census, "families": len(parent), "items": len(items),
       "cpu_seconds": round(time.process_time() - T0, 3)}
os.makedirs(EXP + r"\c15-amendment02-v01\results", exist_ok=True)
with open(EXP + r"\c15-amendment02-v01\results\15A-V04-DIAG-V03-RUNS-V01.json", "w", encoding="utf-8") as f:
    json.dump(out, f, indent=1, ensure_ascii=False)
print("runs", len(rows), "df>=3:", out["runs_df_ge3"], "words>=100:", out["runs_words_ge100"])
for r in rows[:8]: print(r["words"], r["max_df"], r["dev_item"], "|", r["confirm_item"], "|", r["preview"])
print("shared16 unique", len(shared), "df dist", dict(sorted(dfdist.items())))
print("families", len(parent), "components", len(census))
for c in census[:8]: print(c["items"], c["families"][:6], "..." if len(c["families"]) > 6 else "")
print("cpu", out["cpu_seconds"])
