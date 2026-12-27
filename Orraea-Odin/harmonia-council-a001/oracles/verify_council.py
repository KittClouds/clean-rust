"""Independent verification and ablation analysis for harmonia-council-a001.

Usage:
    python -I -B oracles/verify_council.py receipts/lives.csv
"""
import csv
import math
import sys
from collections import defaultdict

ARMS = [
    "FRIENDS_BASE", "PLUS_PW", "PLUS_PWT", "PLUS_QM", "PLUS_SP", "PLUS_BL_CB",
    "COUNCIL_CLAD", "COUNCIL_SOFT", "COUNCIL_VEIN",
]
LISTEN = 1024

with open(sys.argv[1], newline="", encoding="utf-8") as f:
    rows = list(csv.DictReader(f))

assert rows, "empty CSV"
for r in rows:
    for k in list(r.keys()):
        if k in ("tile", "kind", "world", "pwt_mode"):
            continue
        r[k] = int(r[k])
    assert 0 <= r["still_words"] <= 256
    assert 0 <= r["alone"] <= LISTEN
    assert 0 <= r["organs"] <= LISTEN
    assert 0 <= r["told"] <= LISTEN
    for a in ARMS:
        assert 0 <= r[a] <= LISTEN, f"{a}={r[a]} out of bounds on {r['tile']}/{r['world']}"
        assert 0 <= r[f"{a}_asked"] <= 8, f"{a}_asked={r[f'{a}_asked']} exceeded 8 on {r['tile']}/{r['world']}"
    # Hard invariants across ALL lives:
    assert r["sp_nviol"] == 0, f"Spectre norm violation on {r['tile']}/{r['world']}: {r['sp_nviol']}"
    for lay in ("FLAT_CLAD", "SOFT_BUS", "VEIN_AUTO"):
        assert r[f"{lay}_err"] == 0, f"{lay} gel ledger drift={r[f'{lay}_err']}"
    # Physical cutoff invariant: FLAT_CLAD must block every lane and fall back to organs!
    assert r["FLAT_CLAD_rxv"] == 0, f"FLAT_CLAD leaked {r['FLAT_CLAD_rxv']} packets!"
    assert r["COUNCIL_CLAD"] == r["organs"], f"COUNCIL_CLAD bypassed gel on {r['tile']}/{r['world']}"

def pc(q, w):
    return 100.0 * sum(r[w] for r in q) / LISTEN / len(q)

def pdelta(q, a, b):
    d = [100.0 * (r[a] - r[b]) / LISTEN for r in q]
    m = sum(d) / len(d)
    var = sum((x - m) ** 2 for x in d) / (len(d) * max(len(d) - 1, 1))
    se = math.sqrt(var)
    t = m / se if se > 0 else 0.0
    return m, se, t

def show_group(name, q):
    print(f"{name:26s}{len(q):4d}{pc(q,'organs'):6.1f}{pc(q,'told'):6.1f}"
          + "".join(f"{pc(q, a):7.1f}" for a in ARMS))

short = ["BASE", "PW", "PWT", "QM", "SP", "BLCB", "CLAD", "SOFT", "VEIN"]
print(f"{'WORLD':26s}{'n':>4s}{'org':>6s}{'told':>6s}" + "".join(f"{s:>7s}" for s in short))
show_group("ALL", rows)
worlds = defaultdict(list)
for r in rows:
    worlds[r["world"]].append(r)
print()
for w, q in worlds.items():
    show_group(w, q)

print("\n=== PAIRED DELTAS VS FRIENDS_BASE (mean +- SE pp) ===")
for a in ARMS[1:]:
    m, se, t = pdelta(rows, a, "FRIENDS_BASE")
    print(f"  ALL {a:14s} - BASE: {m:+6.2f} +- {se:4.2f} pp (t={t:+5.2f})")

print("\n=== TARGET-WORLD DELTAS (each organ on its own exact target!) ===")
targets = [
    ("quadratic crosstalk", "PLUS_PW"),
    ("by lot then checkered", "PLUS_PW"),
    ("by lot then checkered", "PLUS_PWT"),
    ("mirrored every other tick", "PLUS_PWT"),
    ("switch calm-leak-lot", "PLUS_BL_CB"),
    ("switch calm-leak-lot", "COUNCIL_VEIN"),
    ("by lot", "PLUS_SP"),
    ("by lot then leaking", "PLUS_SP"),
    ("a foreign tongue", "PLUS_QM"),
    ("calm", "COUNCIL_VEIN"),
    ("leaking", "COUNCIL_VEIN"),
    ("by lot", "COUNCIL_VEIN"),
    ("by lot then leaking", "COUNCIL_VEIN"),
]
for wn, a in targets:
    if wn in worlds:
        m, se, t = pdelta(worlds[wn], a, "FRIENDS_BASE")
        print(f"  {wn:26s} {a:14s} - BASE: {m:+6.2f} +- {se:4.2f} pp (t={t:+5.2f})")

print("\n=== PERFECT CELL M2_GEL COMMUNICATION LAYOUTS (averaged per life) ===")
for lay, arm in (("FLAT_CLAD", "COUNCIL_CLAD"), ("SOFT_BUS", "COUNCIL_SOFT"), ("VEIN_AUTO", "COUNCIL_VEIN")):
    ein = sum(r[f"{lay}_ein"] for r in rows) / len(rows)
    edmp = sum(r[f"{lay}_edmp"] for r in rows) / len(rows)
    eabs = sum(r[f"{lay}_eabs"] for r in rows) / len(rows)
    rxv = sum(r[f"{lay}_rxv"] for r in rows) / len(rows)
    rxe = sum(r[f"{lay}_rxe"] for r in rows) / len(rows)
    vein = sum(r[f"{lay}_vein"] for r in rows) / len(rows)
    soft = sum(r[f"{lay}_soft"] for r in rows) / len(rows)
    clad = sum(r[f"{lay}_clad"] for r in rows) / len(rows)
    acc = pc(rows, arm)
    fid = (100.0 * rxe / rxv) if rxv > 0 else 0.0
    print(f"  {lay:10s} acc={acc:5.1f}%  rx_valid={rxv:.2f}/5  codec_exact={fid:5.1f}%  E_in={ein:6.1f}  E_dmp={edmp:5.1f}  E_abs={eabs:5.1f}  lanes(V/S/C)={vein:.2f}/{soft:.2f}/{clad:.2f}")

# Print energy savings VEIN_AUTO vs SOFT_BUS
e_soft = sum(r["SOFT_BUS_ein"] for r in rows)
e_vein = sum(r["VEIN_AUTO_ein"] for r in rows)
print(f"  ENERGY DELTA (VEIN_AUTO vs SOFT_BUS): {100.0*(e_vein - e_soft)/e_soft:+.1f}%")

# Organ telemetry summary
print("\n=== ORGAN TELEMETRY ===")
print(f"  PW active repairs:    {sum(1 for r in rows if r['PLUS_PW_ad'] == 2)}/{len(rows)} (quad_cross={sum(1 for r in worlds['quadratic crosstalk'] if r['PLUS_PW_ad'] == 2)}/{len(worlds['quadratic crosstalk'])})")
print(f"  PWT splits adopted:   {sum(1 for r in rows if r['PLUS_PWT_ad'] == 3)}/{len(rows)} (mirrored={sum(1 for r in worlds['mirrored every other tick'] if r['PLUS_PWT_ad'] == 3)}/{len(worlds['mirrored every other tick'])})")
print(f"  QM obstructed flags:  {sum(1 for r in rows if r['qm_obs'] == 1)}/{len(rows)}")
print(f"  SP norm violations:   {sum(r['sp_nviol'] for r in rows)} (MUST BE 0)")
print(f"  BL shifts detected:   total={sum(r['bl_shifts'] for r in rows)} (switch={sum(r['bl_shifts'] for r in worlds['switch calm-leak-lot'])})")
print(f"  CB laws adm/ref/conf: {sum(r['cb_adm'] for r in rows)}/{sum(r['cb_ref'] for r in rows)}/{sum(r['cb_conf'] for r in rows)}")
print(f"  PW WHT-flat flags:    {sum(r['pw_flat'] for r in rows)} (foreign={sum(r['pw_flat'] for r in worlds['a foreign tongue'])}/{len(worlds['a foreign tongue'])})")
print(f"  HARMONIA_COUNCIL_A001_ORACLE_OK=true rows={len(rows)}")
