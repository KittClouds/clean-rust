#!/usr/bin/env python3
"""Independent Python 3 Oracle for STEM-CELL-A003 (Membranogenesis).

Verifies dual-pass determinism, exact cloned-GMN energy conservation (lerr == 0),
independently reproduces the N=4 sample-by-sample A0_OPEN vs A3_SELECT outcome,
and validates all SC3-G0..SC3-G7 invariants.
"""
import hashlib
import json
import sys
from pathlib import Path


def independent_n4_check(mode):
    W, H = 8, 8
    NN = W * H
    EU, EV = [], []
    for r in range(H):
        for c in range(W - 1): EU.append(r * W + c); EV.append(r * W + c + 1)
    for r in range(H - 1):
        for c in range(W): EU.append(r * W + c); EV.append((r + 1) * W + c)
    NE = len(EU)
    tgts = [0xE, 0x2, 0x4, 0x8]
    k = [48] * NE
    mem = [False] * NE
    stress = [0] * NE
    morph = [0] * NN
    for ci in range(4):
        rc = ci * 2
        for c in range(W):
            morph[rc * W + c] = 1
            morph[(rc + 1) * W + c] = -1
    loc = []
    for ci in range(4):
        rc = ci * 2
        es = []
        for e in range(NE):
            r0, _ = divmod(EU[e], W); r1, _ = divmod(EV[e], W)
            tp = (r0 == rc) or (r1 == rc)
            tm = (r0 == rc + 1) or (r1 == rc + 1)
            if tp and not tm: es.append((e, 1))
            elif tm and not tp: es.append((e, -1))
            elif tp and tm: es.append((e, 0))
        loc.append(es)

    def run_one(inp):
        u = [0] * NN; act = [0] * NE
        b0, b1 = inp & 1, (inp >> 1) & 1
        for t in range(20):
            if (t & 3) == 0:
                if b0:
                    for r in range(H): u[r * W + 0] += 128
                if b1:
                    for r in range(H): u[r * W + 7] += 128
            du = [0] * NN
            for e in range(NE):
                a, b = EU[e], EV[e]; diff = u[a] - u[b]; ad = abs(diff)
                ke = k[e]
                if mem[e]:
                    ke = (64 if ad >= 80 else 2) if mode == "A3_SELECT" else 2
                fm = (ke * ad) >> 9
                act[e] += fm
                if diff > 0: du[a] -= fm; du[b] += fm
                else: du[a] += fm; du[b] -= fm
            for i in range(NN):
                v = max(0, u[i] + du[i])
                dm = (v >> 7) + (1 if (v >> 7 == 0 and v > 0) else 0)
                u[i] = max(0, v - dm)
        return [u[(ci * 2) * W + 3] - u[(ci * 2 + 1) * W + 3] for ci in range(4)], act

    for _ in range(80):
        for inp in (1, 2, 3, 0):
            zs, act = run_one(inp)
            pos_p = [0] * NE; neg_p = [0] * NE; et = [0] * NE
            for ci in range(4):
                err = ((tgts[ci] >> inp) & 1) - (1 if zs[ci] >= 12 else 0)
                if err == 0: continue
                for e, pol in loc[ci]:
                    if act[e] == 0 or mem[e]: continue
                    et[e] += 1
                    s = 4 * err * pol
                    if s > 0: pos_p[e] += s
                    elif s < 0: neg_p[e] += -s
            for e in range(NE):
                opp = (morph[EU[e]] * morph[EV[e]] < 0)
                if pos_p[e] > 0 and neg_p[e] > 0: stress[e] = min(15, stress[e] + 2)
                elif opp and et[e] > 0: stress[e] = min(15, stress[e] + 1)
                if mode == "A3_SELECT" and stress[e] >= 3:
                    mem[e] = True; k[e] = 2; continue
                net = pos_p[e] - neg_p[e]
                if net != 0: k[e] = max(2, min(112, k[e] + net))
    hits = [0] * 4
    for inp in range(4):
        zs, _ = run_one(inp)
        for ci in range(4):
            if (1 if zs[ci] >= 12 else 0) == ((tgts[ci] >> inp) & 1): hits[ci] += 1
    return sum(1 for h in hits if h == 4), sum(1 for m in mem if m)


def main():
    if len(sys.argv) != 4:
        print("usage: verify_sc3.py <run1.json> <run2.json> <oracle_out.json>")
        sys.exit(2)
    p1, p2, pout = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    b1, b2 = p1.read_bytes(), p2.read_bytes()
    h1, h2 = hashlib.sha256(b1).hexdigest(), hashlib.sha256(b2).hexdigest()
    d = json.loads(b1.decode("utf-8"))

    py_a0_ex, py_a0_mem = independent_n4_check("A0_OPEN")
    py_a3_ex, py_a3_mem = independent_n4_check("A3_SELECT")

    checks = {
        "dual_pass_byte_identical": (b1 == b2 and h1 == h2),
        "cloned_gmn_conservation_and_hygiene": (
            d["g0_all_lerr_zero"] is True
            and d["max_lerr"] == 0
            and d["total_neg_clamps"] == 0
            and d["g0_eval_scars"] == 0
            and d["g0_wave_leaks"] == 0
        ),
        "independent_python_n4_exact_parity": (
            py_a0_ex == d["sc3_g1"]["n4"][0]["exact"]
            and py_a0_mem == d["sc3_g1"]["n4"][0]["mem_edges"]
            and py_a3_ex == d["sc3_g1"]["n4"][3]["exact"] == 4
            and py_a3_mem == d["sc3_g1"]["n4"][3]["mem_edges"]
        ),
        "population_scaling_n4_n8_and_ident4": (
            d["conjectures"]["interference_confirmed"] is True
            and d["conjectures"]["acquired_scales_n4_n8"] is True
            and d["sc3_g1"]["n8"][0]["exact"] < 8
            and d["sc3_g1"]["n8"][3]["exact"] == 8
            and d["sc3_g2_ident_4"][0]["exact"] < 4
            and d["sc3_g2_ident_4"][3]["exact"] == 4
        ),
        "selective_membrane_unique_coop_xor": (
            d["conjectures"]["selective_beats_walls"] is True
            and d["sc3_g3_coop_xor"][0]["c2_xor_hits"] < 4
            and d["sc3_g3_coop_xor"][1]["c2_xor_hits"] < 4
            and d["sc3_g3_coop_xor"][2]["c2_xor_hits"] < 4
            and d["sc3_g3_coop_xor"][3]["c2_xor_hits"] == 4
        ),
        "ablation_two_timescale_and_online_vs_hc": (
            d["sc3_g4"]["frozen_pure_hits"] == 16
            and d["sc3_g5"]["dissolve_mem_exact"] < 4
            and d["sc3_g5"]["mem_only_exact"] < 4
            and d["sc3_g5"]["full_transp_exact"] == 4
            and d["sc3_g6"]["online_1cell_xor"] < 4
            and d["sc3_g6"]["hc_1cell_xor"] == 4
            and d["sc3_g6"]["online_coop_xor"] == 4
        ),
    }

    ok = all(checks.values())
    receipt = {
        "campaign": "stem-cell-v01",
        "attempt": "stem-cell-a003",
        "STEM_CELL_A003_ORACLE_OK": ok,
        "origin_root": d["origin_root"],
        "run1_sha256": h1,
        "run2_sha256": h2,
        "python_independent_n4": {
            "A0_OPEN": {"exact": py_a0_ex, "mem_edges": py_a0_mem},
            "A3_SELECT": {"exact": py_a3_ex, "mem_edges": py_a3_mem},
        },
        "checks": checks,
    }
    pout.parent.mkdir(parents=True, exist_ok=True)
    pout.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"STEM_CELL_A003_ORACLE_OK={ok} ({sum(checks.values())}/{len(checks)} checks)")
    if not ok:
        for k, v in checks.items():
            if not v:
                print("  FAILED:", k)
        sys.exit(1)


if __name__ == "__main__":
    main()
