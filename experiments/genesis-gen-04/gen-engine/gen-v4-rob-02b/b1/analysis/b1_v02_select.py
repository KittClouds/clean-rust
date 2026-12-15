"""B1 V02: select four additional development roots by territory stratum. Seeded. Audit and reserve roots are not considered."""
import json, random, datetime
SEED = 20261204
part = json.load(open("receipts/B1_PARTITION_V01.json", encoding="utf-8"))
seg = json.load(open("receipts/B1_SEGMENTATION_ALL_V01.json", encoding="utf-8"))["documents"]
PILOT = {"rfc2000-const-generics", "arxiv-2409.15472v1"}
dev = {r: v for r, v in part["root_table"].items() if v["partition"] == "development" and r not in PILOT}
by_t = {}
for r, v in dev.items():
    by_t.setdefault(v["territory"], []).append(r)
rng = random.Random(SEED)
terrs = sorted(by_t)
chosen_terrs = rng.sample(terrs, 4)
selected = []
for t in chosen_terrs:
    roots = sorted(by_t[t])
    r = rng.choice(roots)
    selected.append({"root": r, "territory": t, "members": dev[r]["members"],
                     "passages": sum(seg[d]["passage_count"] for d in dev[r]["members"]),
                     "freshness": dev[r]["freshness"], "pool_size_in_territory": len(roots)})
out = {"schema": "rob02b.b1_v02_dev_selection/v01", "seed": SEED, "chosen_territory_order": chosen_terrs,
       "territories_available": {t: len(by_t[t]) for t in terrs},
       "rule": "four distinct territories drawn without replacement, one root per territory drawn uniformly; development non-pilot roots only; audit performance not referenced",
       "selected": selected,
       "banked_unused_dev_roots": sorted(r for r in dev if r not in {s["root"] for s in selected}),
       "recorded_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}
json.dump(out, open("v02/dev_selection_V02.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
for s in selected: print(s["root"], s["territory"], s["passages"], s["freshness"])
print("banked", len(out["banked_unused_dev_roots"]))
