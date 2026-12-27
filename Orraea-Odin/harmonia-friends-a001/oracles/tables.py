"""All figures and independent integrity checks for harmonia-friends-a001.

Usage:
    python -I -B oracles/tables.py receipts/lives.csv
"""
import csv
import math
import sys
from collections import Counter, defaultdict

ARMS = ["INVENTS", "F", "P", "R", "RF", "RP", "FP", "RFP", "BY_CHANCE", "LESSON"]
SHOW = ["alone", "organs", "told"] + ARMS
LISTEN = 1024

with open(sys.argv[1], newline="", encoding="utf-8") as f:
    rows = list(csv.DictReader(f))

assert rows, "empty CSV"
for r in rows:
    for k in list(r.keys()):
        if k in ("tile", "kind", "world") or k.endswith(("_says", "_idea")):
            continue
        r[k] = int(r[k])
    assert 0 <= r["still_words"] <= 256, f"still_words out of bounds: {r}"
    for w in ("alone", "organs", "told") + tuple(ARMS):
        assert 0 <= r[w] <= LISTEN, f"{w} out of bounds: {r}"
    assert 0 <= r["RFP_asked"] <= 8, f"RFP_asked exceeded budget: {r}"
    assert 0 <= r["BY_CHANCE_asked"] <= 8, f"BY_CHANCE_asked exceeded budget: {r}"
    assert r["F_asked"] == 0 and r["R_asked"] == 0 and r["RF_asked"] == 0 and r["INVENTS_asked"] == 0
    assert r["LESSON_asked"] == 0
    # When not adopted (new == 0), score must equal organs baseline
    for a in ARMS:
        if r[f"{a}_new"] == 0:
            assert r[a] == r["organs"], f"{a} new=0 but {r[a]} != {r['organs']} on {r['tile']}/{r['world']}/life={r['life']}"

def pc(q, w):
    return 100.0 * sum(r[w] for r in q) / LISTEN / len(q)

def gain(q, a, b):
    d = [100.0 * (r[a] - r[b]) / LISTEN for r in q]
    m = sum(d) / len(d)
    var = sum((x - m) ** 2 for x in d) / (len(d) * max(len(d) - 1, 1))
    return m, math.sqrt(var)

def line(name, q):
    print(f"{name:30s}{len(q):5d}" + "".join(f"{pc(q, w):7.1f}" for w in SHOW)
          + f" | ask RFP={sum(r['RFP_asked'] for r in q)/len(q):.2f} CH={sum(r['BY_CHANCE_asked'] for r in q)/len(q):.2f} FP={sum(r['FP_asked'] for r in q)/len(q):.2f} RP={sum(r['RP_asked'] for r in q)/len(q):.2f}")

def by(key):
    g = defaultdict(list)
    for r in rows:
        g[r[key]].append(r)
    return g

hdr = f"{'percent right':30s}{'lives':>5s}" + "".join(f"{('CHANCE' if w == 'BY_CHANCE' else w):>7s}" for w in SHOW)
print(hdr)
line("ALL", rows)

kinds = by("kind")
print("\nBY KIND")
for k in ("WELL", "SHORT", "LONG", "LOT", "LOT_AND_RULE", "BEYOND"):
    if k in kinds:
        line(k, kinds[k])

worlds = by("world")
print("\nBY WORLD")
for k, q in worlds.items():
    line(k, q)

tiles = by("tile")
print("\nBY TILE (met=1 first Harmonia, met=0 second Harmonia)")
for k in sorted(tiles.keys(), key=lambda t: (-tiles[t][0]["met"], t)):
    q = tiles[k]
    tag = f"{k} (m={q[0]['met']})"
    line(tag, q)

# Check repeated-word (still_words > 25) wall
print("\nTHE WALL (harmed worlds: SHORT, LONG, LOT, LOT_AND_RULE, BEYOND)")
harmed = [r for r in rows if r["kind"] != "WELL"]
for label, lo, hi in (("0..25 (<=10% still)", 0, 25), ("26..128 (10..50% still)", 26, 128), ("129..256 (>50% still)", 129, 256)):
    q = [r for r in harmed if lo <= r["still_words"] <= hi]
    if q:
        line(label, q)

print("\nBY KIND, OUTSIDE THE WALL (still_words <= 25)")
for k in ("SHORT", "LONG", "LOT", "LOT_AND_RULE", "BEYOND"):
    q = [r for r in kinds.get(k, []) if r["still_words"] <= 25]
    if q:
        line(k + " (outside)", q)

print("\nBY WORLD, OUTSIDE THE WALL (still_words <= 25)")
for k, q in worlds.items():
    if q[0]["kind"] == "WELL":
        continue
    qo = [r for r in q if r["still_words"] <= 25]
    if qo:
        line(k, qo)

print("\nPAIRED GAINS (mean +- SE percentage points)")
pairs = [
    ("ALL", rows, "RFP", "INVENTS"),
    ("ALL", rows, "RFP", "RF"),
    ("ALL", rows, "RFP", "RP"),
    ("ALL", rows, "RFP", "FP"),
    ("ALL", rows, "RFP", "BY_CHANCE"),
    ("ALL", rows, "RFP", "LESSON"),
    ("ALL", rows, "R", "INVENTS"),
    ("ALL", rows, "FP", "F"),
    ("ALL", rows, "FP", "P"),
    ("WELL", kinds.get("WELL", []), "RFP", "organs"),
    ("SHORT", kinds.get("SHORT", []), "RFP", "INVENTS"),
    ("LONG", kinds.get("LONG", []), "RFP", "INVENTS"),
    ("LOT", kinds.get("LOT", []), "RFP", "INVENTS"),
    ("LOT", kinds.get("LOT", []), "FP", "INVENTS"),
    ("LOT_AND_RULE", kinds.get("LOT_AND_RULE", []), "RFP", "FP"),
    ("LOT_AND_RULE", kinds.get("LOT_AND_RULE", []), "RFP", "RF"),
    ("LOT_AND_RULE", kinds.get("LOT_AND_RULE", []), "RFP", "RP"),
    ("LOT_AND_RULE", kinds.get("LOT_AND_RULE", []), "RFP", "INVENTS"),
    ("LOT_AND_RULE", kinds.get("LOT_AND_RULE", []), "RFP", "BY_CHANCE"),
    ("BEYOND", kinds.get("BEYOND", []), "RFP", "organs"),
]
for label, q, a, b in pairs:
    if not q:
        continue
    m, s = gain(q, a, b)
    print(f"  {label:14s} {a:9s} - {b:9s}: {m:+6.2f} +- {s:4.2f} pp")

print("\nACCEPTANCE AUDIT (RFP)")
for verdict in ("SOUNDS_BETTER", "SOUNDS_RIGHT", "NO"):
    q = [r for r in rows if r["RFP_says"] == verdict]
    if not q:
        continue
    acc = [r for r in q if r["RFP_new"] == 1]
    helped = sum(1 for r in acc if r["RFP"] - r["organs"] > 10)
    harmed_n = sum(1 for r in acc if r["RFP"] - r["organs"] < -10)
    md = (sum(r["RFP"] - r["organs"] for r in acc) / 10.24 / len(acc)) if acc else 0.0
    print(f"  {verdict:14s} total={len(q):4d} accepted={len(acc):4d} helped(+>1pt)={helped:4d} harmed(->1pt)={harmed_n:3d} mean_delta={md:+6.2f} pp")

print("\nWELL-WORLD FALSE ACCEPTANCES (all arms)")
well = kinds.get("WELL", [])
for a in ("INVENTS", "R", "F", "P", "RF", "RP", "FP", "RFP", "BY_CHANCE"):
    acc = [r for r in well if r[f"{a}_new"] == 1]
    harmed_n = sum(1 for r in acc if r[a] - r["organs"] < -10)
    print(f"  {a:10s} accepted={len(acc):3d}/{len(well)} harmed(->1pt)={harmed_n:3d} mean={gain(well, a, 'organs')[0]:+6.2f} pp")

print("\nTOP ADOPTED IDEAS BY WORLD (RFP, new=1)")
for k, q in worlds.items():
    c = Counter(r["RFP_idea"] for r in q if r["RFP_new"] == 1)
    if c:
        print(f"  {k:32s} " + "; ".join(f"{idea} ({n})" for idea, n in c.most_common(3)))

print("\nCOST & EFFORT (RFP vs controls)")
print(f"  mean Ferryman calls (RFP): {sum(r['calls'] for r in rows)/len(rows):.1f}")
print(f"  mean questions asked:      RFP={sum(r['RFP_asked'] for r in rows)/len(rows):.2f}  BY_CHANCE={sum(r['BY_CHANCE_asked'] for r in rows)/len(rows):.2f}  FP={sum(r['FP_asked'] for r in rows)/len(rows):.2f}  RP={sum(r['RP_asked'] for r in rows)/len(rows):.2f}  P={sum(r['P_asked'] for r in rows)/len(rows):.2f}")
print("  QUESTIONS SAVED (BY_CHANCE - RFP):", f"{(sum(r['BY_CHANCE_asked'] - r['RFP_asked'] for r in rows)/len(rows)):+.2f}")
print(f"  HARMONIA_FRIENDS_ORACLE_OK=true rows={len(rows)}")
