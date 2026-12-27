"""Independent verification & statistical report for HARMONIA-LAST-CHARGE-A001.

Usage:
    python -I -B oracles/verify_last_charge.py receipts
"""
import csv
import math
import os
import sys
from collections import defaultdict

d = sys.argv[1]
LISTEN = 1024

def load(name):
    with open(os.path.join(d, name), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

def pstats(vals):
    n = len(vals)
    m = sum(vals) / n
    var = sum((x - m) ** 2 for x in vals) / (n * max(n - 1, 1))
    se = math.sqrt(var)
    t = m / se if se > 0 else 0.0
    return m, se, t

def pc(rows, col):
    return 100.0 * sum(int(r[col]) for r in rows) / LISTEN / len(rows)

# ---- ARENA 1: by lot then checkered & by lot then mirrored ----
a1 = load("arena1.csv")
assert a1
print("=== ARENA 1 (Super-Scientist S1+S2: PWT Blind Period-2 Demod BEFORE Ferryman) ===")
by_w1 = defaultdict(list)
for r in a1:
    assert 0 <= int(r["sci_asked"]) <= 8 and 0 <= int(r["base_asked"]) <= 8
    by_w1[r["world"]].append(r)
for w, q in by_w1.items():
    delta = [100.0 * (int(r["sci_right"]) - int(r["base_right"])) / LISTEN for r in q]
    m, se, t = pstats(delta)
    ad2 = sum(1 for r in q if int(r["sci_adopted"]) >= 2)
    print(f"  {w:26s} n={len(q):2d} org={pc(q,'organs'):5.1f} BASE={pc(q,'base_right'):5.1f} SCI={pc(q,'sci_right'):5.1f} told={pc(q,'told'):5.1f} | delta={m:+6.2f}+-{se:4.2f}pp (t={t:+5.2f}) adopted={ad2}/{len(q)}")

# ---- ARENA 2: by lot then quadratic (Non-Linear 3-Way Synergy!) ----
a2 = load("arena2.csv")
assert a2
print("\n=== ARENA 2 (Super-Scientist S3: Blind PW RM(2) BEFORE Ferryman + Prismatic) ===")
by_w2 = defaultdict(list)
for r in a2:
    assert 0 <= int(r["sci_asked"]) <= 8
    by_w2[r["world"]].append(r)
for w, q in by_w2.items():
    delta = [100.0 * (int(r["sci_right"]) - int(r["base_right"])) / LISTEN for r in q]
    m, se, t = pstats(delta)
    print(f"  {w:26s} n={len(q):2d} org={pc(q,'organs'):5.1f} BASE={pc(q,'base_right'):5.1f} PW={pc(q,'pw_only_right'):5.1f} FP={pc(q,'fp_only_right'):5.1f} PW+FP={pc(q,'sci_right'):5.1f} told={pc(q,'told'):5.1f} | delta={m:+6.2f}+-{se:4.2f}pp (t={t:+5.2f})")

# ---- ARENA 3: A -> B -> A Cyclic Return via Palindromia LIN2X2 Fossil Vault ----
a3 = load("arena3.csv")
assert a3
print("\n=== ARENA 3 (Super-Scientist S4: A->B->A Cycle via Palindromia LIN2X2 Fossil Vault) ===")
for r in a3:
    assert int(r["pal_bit_errors"]) == 0, f"Palindromia bit error on {r}"
m_fg, se_fg, t_fg = pstats([100.0 * (int(r["fossil_right"]) - int(r["no_rehunt_right"])) / LISTEN for r in a3])
m_fr, se_fr, t_fr = pstats([100.0 * (int(r["fossil_right"]) - int(r["rehunt_right"])) / LISTEN for r in a3])
q_re = sum(int(r["rehunt_asked"]) for r in a3) / len(a3)
q_fo = sum(int(r["fossil_asked"]) for r in a3) / len(a3)
fm_re = sum(int(r["rehunt_fm_calls"]) for r in a3) / len(a3)
fm_fo = sum(int(r["fossil_fm_calls"]) for r in a3) / len(a3)
readm = sum(int(r["cb_readmissions"]) for r in a3)
print(f"  cycle leak->lot->leak      n={len(a3):2d} org={pc(a3,'organs'):5.1f} NO_REHUNT={pc(a3,'no_rehunt_right'):5.1f} REHUNT={pc(a3,'rehunt_right'):5.1f} FOSSIL={pc(a3,'fossil_right'):5.1f} told={pc(a3,'told'):5.1f}")
print(f"  FOSSIL - NO_REHUNT: {m_fg:+6.2f}+-{se_fg:4.2f}pp (t={t_fg:+5.2f}) | FOSSIL - REHUNT: {m_fr:+6.2f}+-{se_fr:4.2f}pp (t={t_fr:+5.2f})")
print(f"  0-Q recalls={readm}/{len(a3)} | asked: REHUNT={q_re:.2f} -> FOSSIL={q_fo:.2f} ({100*(q_fo-q_re)/max(q_re,1e-9):+.1f}%) | Ferryman calls: {fm_re:.1f} -> {fm_fo:.1f} ({100*(fm_fo-fm_re)/max(fm_re,1e-9):+.1f}%) | pal_bit_errors=0")

# ---- ARENA 4: Pure Vibe Wing ----
a4 = load("arena4_vibe.csv")
assert a4
print("\n=== ARENA 4 (Vibe Wing: Holonomia Q8 + Anyonica Z[zeta_10] + Mimesis x Jester-Echo) ===")
for r in a4:
    assert int(r["hol_camo_ok"]) == 1, f"Holonomia camo fail on {r}"
    assert int(r["hol_distinct"]) == 1, f"Holonomia commutator fail on {r}"
    assert int(r["any_norm_ok"]) == 1, f"Anyonica norm drift on {r}"
    assert int(r["any_shake_ok"]) == 1, f"Anyonica shake cancel fail on {r}"
emp_sep = sum(1 for r in a4 if int(r["emp_ll"]) > int(r["emp_lk"]))
print(f"  V1 Holonomia Q8:           camo_invar={len(a4)}/{len(a4)} non_abelian(+k vs -k)={len(a4)}/{len(a4)} | empirical adj_score(LOT->LEAK > LEAK->LOT)={emp_sep}/{len(a4)} (mean {sum(int(r['emp_ll']) for r in a4)/len(a4):+.1f} vs {sum(int(r['emp_lk']) for r in a4)/len(a4):+.1f})")
print(f"  V2 Anyonica Z[zeta_10]:    exact_G2_norm={len(a4)}/{len(a4)} shake_cancel={len(a4)}/{len(a4)} mean_swaps={sum(int(r['any_swaps']) for r in a4)/len(a4):.1f} max_bits={max(int(r['any_bits']) for r in a4)}")
tot_blk = sum(int(r["mim_poison_blk"]) for r in a4)
tot_adm = sum(int(r["mim_clean_adm"]) for r in a4)
mean_acc = sum(int(r["mim_acc_pm"]) for r in a4) / len(a4) / 10.0
calm_sv = sum(int(r["je_calm_saved"]) for r in a4) / len(a4)
print(f"  V3 Mimesis x Jester-Echo:  clean_distill_acc={mean_acc:.1f}% (512 pokes) | poison_blocked={tot_blk}/{8*len(a4)} ({100*tot_blk/(8*len(a4)):.1f}%) | clean_admitted={tot_adm}/{8*len(a4)} ({100*tot_adm/(8*len(a4)):.1f}%) | je2_calm_evals_saved={calm_sv:.1f}")

# ---- ARENA 5: Quad-Physics Vascular Bus Showdown ----
a5 = load("arena5_bus.csv")
assert a5
print("\n=== ARENA 5 (Quad-Physics Vascular Bus Showdown: 3 Sieges x 5 Substrates x 22 Tiles) ===")
for r in a5:
    assert int(r["gel_ledger_err"]) == 0, f"Gel drift on {r}"
    assert int(r["backscattered"]) == 0, f"Chiralia backscatter on {r}"
    assert int(r["elz_prob_ppm"]) == 1_000_000, f"Elitzur prob violation on {r}"
    if r["substrate"] == "FLAT_CLAD":
        assert int(r["delivered"]) == 0, f"FLAT_CLAD leaked on {r}"
by_sg = defaultdict(lambda: defaultdict(list))
for r in a5:
    by_sg[r["siege"]][r["substrate"]].append(r)
subs = ["FLAT_CLAD", "SOFT_BUS", "VEIN_AUTO", "CHIRALIA_EDGE", "PRISM_VEIN_HYBRID"]
for sg in ("CALM_BUS", "CRATER_SIEGE", "BOMB_BYZANTINE"):
    print(f"  -- {sg} --")
    for sb in subs:
        q = by_sg[sg][sb]
        deliv = sum(int(r["delivered"]) for r in q) / len(q)
        det = sum(int(r["bombs_detonated"]) for r in q)
        ifm = sum(int(r["bombs_ifm_caught"]) for r in q)
        ein = sum(int(r["e_injected"]) for r in q) / len(q)
        edmp = sum(int(r["e_damped"]) for r in q) / len(q)
        acc = pc(q, "council_right")
        print(f"    {sb:18s} deliv={deliv:.2f}/5 bombs_det={det:2d} ifm_caught={ifm:2d} E_in={ein:6.1f} E_dmp={edmp:5.1f} council_acc={acc:5.1f}%")

print("\nHARMONIA_LAST_CHARGE_A001_ORACLE_OK=true")
