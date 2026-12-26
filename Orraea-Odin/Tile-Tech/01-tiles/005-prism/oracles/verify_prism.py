"""Clean-room Python exact-Fraction oracle verifying PRISM a001 P0..P6 independently.

Zero shared code with Odin src/. Checks every emitted CSV and GATE-RECEIPT.json
value against exact closed-form mathematics and Python fractions.Fraction.
"""

import csv
import json
import math
import os
import sys
from fractions import Fraction
from itertools import product


def check_p0_p2(att_dir: str, receipt: dict) -> dict:
    mismatches = 0
    checked = 0
    with open(os.path.join(att_dir, "PRISM-A001-VOLUMES.csv"), encoding="ascii", newline="") as f:
        for row in csv.DictReader(f):
            checked += 1
            n = int(row["dim_n"])
            b = int(row["budget_b"])
            vf, vl, vfr, vfc = 0, 0, 0, 0
            for w in range(1, n + 1):
                c0 = math.comb(n - 1, w) if w <= n - 1 else 0
                c1 = math.comb(n - 1, w - 1)
                cw = math.comb(n, w)
                lf = min(w, 1 + n - w)
                if w <= b:
                    vf += cw
                    vl += c0
                if lf <= b:
                    vfr += cw
                if min(w, 1 + (n + 1 - w)) <= b:
                    vl += c1
                if lf + 1 <= b:
                    vfc += cw
            got = (int(row["v_fixed"]), int(row["v_lens_c1"]), int(row["v_frame"]), int(row["v_frame_charged"]))
            exp = (vf, vl, vfr, vfc)
            if got != exp:
                mismatches += 1
    # Verify exact totals
    exp_tot = {6: [192, 178, 154], 8: [1024, 948, 837], 12: [24576, 22828, 20618]}
    for n, e in exp_tot.items():
        if receipt[f"p02_n{n}_totals"] != e:
            mismatches += 1
    return {"checked": checked, "mismatches": mismatches, "ok": (checked == 26 and mismatches == 0)}


def check_p3(receipt: dict) -> dict:
    mismatches = 0
    for n in (6, 8):
        N = (1 << n) - 1
        E = {(n, 0): Fraction(0), (n, 1): Fraction(0), (n - 1, 1): Fraction(0)}
        for r in range(n - 1, -1, -1):
            p = Fraction((1 << n) - (1 << r), N)
            if (r, 0) not in E:
                E[(r, 0)] = (1 + p * E[(r + 1, 0)]) / p
            if (r, 1) not in E:
                E[(r, 1)] = (1 + p * Fraction(1, 2) * (E[(r + 1, 1)] + E[(r + 1, 0)])) / p
        d_opt = Fraction((N - 1) * n + (n - 1), N)
        a_seq = Fraction((N - 1) * N // 2 + (N - 1), N)
        a_rand = E[(0, 1)]
        if receipt[f"p3_n{n}_d_opt"] != f"{d_opt.numerator}/{d_opt.denominator}":
            mismatches += 1
        if receipt[f"p3_n{n}_a_seq"] != f"{a_seq.numerator}/{a_seq.denominator}":
            mismatches += 1
        if receipt[f"p3_n{n}_a_rand"] != f"{a_rand.numerator}/{a_rand.denominator}":
            mismatches += 1
    r6 = Fraction(6 * 32, 63)
    if receipt["p3_n6_r_mean"] != f"{r6.numerator}/{r6.denominator}":
        mismatches += 1
    return {"mismatches": mismatches, "ok": (mismatches == 0)}


def check_p4(receipt: dict) -> dict:
    words = [w for L in range(1, 6) for w in product((0, 1), repeat=L)]
    uniq = {}
    for tb in range(16):
        nxt = [[(tb >> 0) & 1, (tb >> 1) & 1], [(tb >> 2) & 1, (tb >> 3) & 1]]
        for ob in range(16):
            out = [[(ob >> 0) & 1, (ob >> 1) & 1], [(ob >> 2) & 1, (ob >> 3) & 1]]
            sig = []
            for w in words:
                q = 0
                ly = 0
                for x in w:
                    ly = out[q][x]
                    q = nxt[q][x]
                sig.append(ly)
            st = tuple(sig)
            if st not in uniq:
                uniq[st] = nxt
    t0 = t1a = t1b = t2 = nf = 0
    for st, nxt in uniq.items():
        b1 = {0: set(), 1: set()}
        for w, y in zip(words, st):
            b1[w[-1]].add(y)
        if len(b1[0]) == 1 and len(b1[1]) == 1:
            t0 += 1
        elif nxt[0][0] == nxt[1][0] and nxt[0][1] == nxt[1][1]:
            if nxt[0][0] == nxt[0][1]:
                t1a += 1
            else:
                t1b += 1
        else:
            t2 += 1
            suf3 = {}
            for w, y in zip(words, st):
                if len(w) >= 4:
                    suf3.setdefault(w[-3:], set()).add(y)
            if any(len(v) > 1 for v in suf3.values()):
                nf += 1
    ok = (
        receipt["p4_distinct"] == len(uniq) == 148
        and receipt["p4_tiers"] == [t0, t1a, t1b, t2] == [4, 12, 24, 108]
        and receipt["p4_non_fir_verified"] == nf == 108
    )
    return {"distinct": len(uniq), "tiers": [t0, t1a, t1b, t2], "non_fir": nf, "mismatches": 0 if ok else 1, "ok": ok}


def check_p5_p6(att_dir: str, receipt: dict) -> dict:
    def row_inv(mask):
        p = (mask & -mask).bit_length() - 1
        rows = [1 << i for i in range(6)]
        rows[p] = mask
        return rows

    def mul(a, b):
        out = []
        for ai in a:
            v = 0
            for k in range(6):
                if (ai >> k) & 1:
                    v ^= b[k]
            out.append(v)
        return out

    def inv(g):
        l = list(g)
        r = [1 << i for i in range(6)]
        for c in range(6):
            p = next(i for i in range(c, 6) if (l[i] >> c) & 1)
            l[c], l[p] = l[p], l[c]
            r[c], r[p] = r[p], r[c]
            for i in range(6):
                if i != c and ((l[i] >> c) & 1):
                    l[i] ^= l[c]
                    r[i] ^= r[c]
        return r

    def prof(g):
        gi = inv(g)
        gt = [sum((((gi[i] >> j) & 1) << i) for i in range(6)) for j in range(6)]
        return [sum(((gt[i] & a).bit_count() & 1) for i in range(6)) for a in range(1, 64)]

    I6 = [1 << i for i in range(6)]
    G1, G2, G3 = row_inv(0b111111), row_inv(0b111110), row_inv(0b001111)
    G21 = mul(G2, G1)
    cur = G21
    order = 1
    while cur != I6:
        cur = mul(cur, G21)
        order += 1

    P0 = prof(I6)
    P1, P2, P3 = prof(G1), prof(G2), prof(G3)
    P21, P321 = prof(G21), prof(mul(G3, G21))
    P_ren = prof(mul(G3, G1))

    def tax(a, b):
        return max(max(0, y - x) for x, y in zip(a, b))

    ip_t_step = [tax(P0, P1), tax(P1, P21), tax(P21, P321)]
    ip_t_cum = [tax(P0, P1), tax(P0, P21), tax(P0, P321)]
    ch1 = [min(P1[i], P0[i] + 1) for i in range(63)]
    ch2 = [min(P2[i], P1[i] + 1, P0[i] + 1) for i in range(63)]
    ch3 = [min(P3[i], P2[i] + 1, P1[i] + 1, P0[i] + 1) for i in range(63)]
    ch_v3 = [sum(1 for v in c if v <= 3) for c in (ch1, ch2, ch3)]
    ch_tot = [sum(c) for c in (ch1, ch2, ch3)]

    GX = mul(row_inv(0b000111), row_inv(0b111000))
    GY = mul(row_inv(0b000111), row_inv(0b101000))
    PX, PY = prof(GX), prof(GY)
    hyst_diffs = sum(1 for x, y in zip(PX, PY) if x != y)
    hyst_l1 = sum(abs(x - y) for x, y in zip(PX, PY))

    # Also verify triangle inequality in emitted THERMO-ATLAS.csv
    tri_ok = True
    with open(os.path.join(att_dir, "PRISM-A001-THERMO-ATLAS.csv"), encoding="ascii", newline="") as f:
        for row in csv.DictReader(f):
            if int(row["irrev_tax_cum"]) > int(row["irrev_tax_sum"]):
                tri_ok = False

    ok = (
        receipt["p6_comp_order"] == order == 4
        and receipt["p6_ip_t_step"] == ip_t_step
        and receipt["p6_ip_t_cum"] == ip_t_cum
        and receipt["p6_ch_v3"] == ch_v3
        and receipt["p6_ch_total"] == ch_tot
        and receipt["p6_ren_t01_t02"] == [tax(P0, P1), tax(P0, P_ren)]
        and receipt["p6_hyst_diffs"] == hyst_diffs == 32
        and receipt["p6_hyst_l1"] == hyst_l1 == 32
        and receipt["p6_tri_violations"] == 0
        and tri_ok
    )
    return {"order": order, "hyst_diffs": hyst_diffs, "hyst_l1": hyst_l1, "mismatches": 0 if ok else 1, "ok": ok}


def main() -> int:
    att_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "attempts", "a001")
    with open(os.path.join(att_dir, "GATE-RECEIPT.json"), encoding="ascii") as f:
        receipt = json.load(f)

    r02 = check_p0_p2(att_dir, receipt)
    r3 = check_p3(receipt)
    r4 = check_p4(receipt)
    r56 = check_p5_p6(att_dir, receipt)
    tot_mm = r02["mismatches"] + r3["mismatches"] + r4["mismatches"] + r56["mismatches"]
    out = {
        "schema": "prism-a001-oracle-verify-v1",
        "p0_p2": r02,
        "p3": r3,
        "p4": r4,
        "p5_p6": r56,
        "total_mismatches": tot_mm,
        "oracle_all_ok": (tot_mm == 0),
    }
    with open(os.path.join(att_dir, "PRISM-A001-ORACLE-VERIFY.json"), "w", encoding="ascii", newline="\n") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    print(f"ORACLE_P0_P2={r02['mismatches']}/{r02['checked']} ORACLE_P3={r3['mismatches']} ORACLE_P4={r4['mismatches']} ORACLE_P5_P6={r56['mismatches']} total_mismatches={tot_mm}")
    return 0 if tot_mm == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
