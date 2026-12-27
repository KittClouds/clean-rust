"""Independent verification & statistical report for ABSOLUTE SHTUKA II (S02–S05).

Usage:
    python -I -B oracles/verify_shtuka.py receipts
"""
import csv
import math
import os
import sys
from collections import defaultdict

d = sys.argv[1]

def load(name):
    with open(os.path.join(d, name), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

# ---- S02: Enablement Observatory & Normalizer 3-Regime Audit ----
print("=== STAGE S02: ENABLEMENT OBSERVATORY & NORMALIZER 3-REGIME AUDIT ===")
print(open(os.path.join(d, "s02_summary.txt"), encoding="utf-8").read().strip())
s02n = load("s02_normalizer.csv")
pnames = ["SWAP_PAIRS", "REV4", "ROTL1"]
fnames = ["LOCAL_NONNORM", "MIXED_OVERLAP", "CONJ_CLOSED"]
regimes_seen = set()
for r in s02n:
    regimes_seen.add(r["regime_full"])
    print(f"  {pnames[int(r['perm_id'])]:11s} x {fnames[int(r['family_id'])]:14s} | full={r['regime_full']:15s} ({r['overlap_full']}/{r['h_dp_size']}) | restr8={r['regime_restr8']:15s} ({r['overlap_restr8']}) | hw_only={r['regime_hw_only']:15s} ({r['overlap_hw_only']})")
assert regimes_seen == {"IDENTICAL", "PARTIAL_OVERLAP", "DISJOINT"}, f"missing regimes: {regimes_seen}"

# ---- S03: Autonomous Developmental Discovery ----
print("\n=== STAGE S03: AUTONOMOUS DEVELOPMENTAL DISCOVERY (Charged C_lifecycle, Sealed 8-Input Holdout) ===")
s03 = load("s03_discovery.csv")
by_l = defaultdict(list)
for r in s03:
    by_l[r["learner"]].append(r)

for subset_name, pred in (
    ("ALL canonical targets", lambda r: True),
    ("ZERO-STANDALONE enablement", lambda r: int(r["is_enablement"]) == 1),
    ("STRICT ORDER-DEPENDENT enab", lambda r: int(r["is_order_dep"]) == 1),
):
    print(f"  -- {subset_name} --")
    for lname in ("GREEDY_ACC", "BRUTE_ENUM", "DIOSCURI_ENUM", "ENABLEMENT_SEEKER"):
        q = [r for r in by_l[lname] if pred(r)]
        if not q:
            continue
        solved = sum(int(r["solved"]) for r in q)
        acc = 100.0 * sum(int(r["holdout_right"]) for r in q) / (8 * len(q))
        cost = sum(int(r["c_lifecycle"]) for r in q) / len(q)
        print(f"    {lname:18s} n={len(q):2d} solved={solved:2d}/{len(q):2d} ({100*solved/len(q):5.1f}%) holdout_acc={acc:5.1f}% mean_C_lifecycle={cost:6.1f}")

# Check cost savings ENABLEMENT_SEEKER vs BRUTE_ENUM & DIOSCURI_ENUM on enablement subset
en_b = [int(r["c_lifecycle"]) for r in by_l["BRUTE_ENUM"] if int(r["is_enablement"]) == 1]
en_d = [int(r["c_lifecycle"]) for r in by_l["DIOSCURI_ENUM"] if int(r["is_enablement"]) == 1]
en_s = [int(r["c_lifecycle"]) for r in by_l["ENABLEMENT_SEEKER"] if int(r["is_enablement"]) == 1]
print(f"  COST SAVINGS on enablement: SEEKER vs BRUTE {100*(sum(en_s)-sum(en_b))/sum(en_b):+.1f}% | SEEKER vs DIOSCURI {100*(sum(en_s)-sum(en_d))/sum(en_d):+.1f}%")

# ---- S04: Sole-Representation Palindromia Reflection ----
print("\n=== STAGE S04: SOLE-REPRESENTATION PALINDROMIA REFLECTION (ZERO Shadow Copy + Obsolete Trap) ===")
s04 = load("s04_reflection.csv")
by_p = defaultdict(list)
for r in s04:
    assert int(r["pal_bit_errors"]) == 0, f"Palindromia bit error on {r}"
    by_p[r["policy"]].append(r)
for pname in ("REACQUIRE_ALWAYS", "NAIVE_REUSE", "SOLE_PAL_REFLECT"):
    q = by_p[pname]
    a1 = sum(int(r["phase_a1_ok"]) for r in q)
    b1 = sum(int(r["phase_b_ok"]) for r in q)
    ct = sum(int(r["phase_c_trap_ok"]) for r in q)
    a2 = sum(int(r["phase_a2_ok"]) for r in q)
    tr = sum(int(r["trap_rejected"]) for r in q)
    tc = sum(int(r["total_cost"]) for r in q) / len(q)
    a2c = sum(int(r["a2_cost"]) for r in q) / len(q)
    rw = sum(int(r["rewinds_paid"]) for r in q) / len(q)
    print(f"  {pname:18s} A1={a1}/{len(q)} B={b1}/{len(q)} C_TRAP={ct}/{len(q)} (rej={tr}/{len(q)}) A2={a2}/{len(q)} | mean_total_C={tc:6.1f} A2_C={a2c:5.1f} rewinds={rw:.1f}")

c_rea = sum(int(r["a2_cost"]) for r in by_p["REACQUIRE_ALWAYS"])
c_pal = sum(int(r["a2_cost"]) for r in by_p["SOLE_PAL_REFLECT"])
print(f"  A2 RETURN COST REDUCTION (SOLE_PAL_REFLECT vs REACQUIRE_ALWAYS): {100*(c_pal-c_rea)/c_rea:+.1f}% | pal_bit_errors=0")

# ---- S05: Complete 2^3 = 8-Arm Vascular Bus Factorial ----
print("\n=== STAGE S05: COMPLETE 2^3 = 8-ARM VASCULAR BUS FACTORIAL (22 Tiles x 4 Sieges x 8 Arms = 704 Battles) ===")
s05 = load("s05_bus_factorial.csv")
assert len(s05) == 22 * 4 * 8
for r in s05:
    assert int(r["gel_ledger_err"]) == 0
    assert int(r["backscattered"]) == 0
    assert int(r["elz_prob_ppm"]) == 1_000_000
    if int(r["mask_vce"]) == 0:
        assert int(r["delivered"]) == 0

names8 = {0: "000_CLAD", 1: "100_V", 2: "010_C", 3: "110_VC", 4: "001_E", 5: "101_VE", 6: "011_CE", 7: "111_VCE"}
by_ms = defaultdict(lambda: defaultdict(list))
for r in s05:
    by_ms[int(r["mask_vce"])][r["siege"]].append(r)

sieges = ("CALM_BUS", "CRATER_SIEGE", "BOMB_BYZANTINE", "CRATER_AND_BOMB")
print(f"  {'ARM':10s} {'CALM':>7s} {'CRATER':>7s} {'BOMB':>7s} {'CR+BM':>7s} | {'|Omega|':>7s} {'E_in_avg':>9s} {'E_dmp':>7s} {'det_tot':>7s}")
omega = {}
for m in range(8):
    accs = []
    e_all, d_all, det_all = [], [], 0
    viab = set()
    for sg in sieges:
        q = by_ms[m][sg]
        acc = 100.0 * sum(int(r["council_right"]) for r in q) / (1024 * len(q))
        accs.append(acc)
        if acc >= 70.0:
            viab.add(sg)
        e_all.extend(int(r["e_injected"]) for r in q)
        d_all.extend(int(r["e_damped"]) for r in q)
        det_all += sum(int(r["bombs_detonated"]) for r in q)
    omega[m] = viab
    print(f"  {names8[m]:10s}" + "".join(f"{a:7.1f}" for a in accs) + f" | {len(viab):4d}/4   {sum(e_all)/len(e_all):9.1f} {sum(d_all)/len(d_all):7.1f} {det_all:7d}")

# Explicitly check strict viable-domain expansion Omega_{f*g} > Omega_f U Omega_g!
print("\n=== STRICT VIABLE-DOMAIN EXPANSION CHECK (tau = 70%) ===")
for a, b, ab in ((1, 2, 3), (1, 4, 5), (2, 4, 6), (3, 4, 7), (5, 2, 7), (6, 1, 7)):
    union = omega[a] | omega[b]
    strict = (union < omega[ab])
    print(f"  {names8[a]} U {names8[b]} ({len(union)}/4) -> {names8[ab]} ({len(omega[ab])}/4): STRICT_EXPANSION={strict} new={sorted(omega[ab] - union)}")

print("\nSHTUKA_II_A001_ORACLE_OK=true")
