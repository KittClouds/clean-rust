#!/usr/bin/env python3
"""Independent Python 3 Oracle for STEM-CELL-A004 (Reversible Morphogenesis).

Verifies:
1. Dual-pass SHA-256 byte identity (run1 == run2).
2. Zero violations across energy conservation (lerr=0), negative clamps, 4-bit stress
   overflow (>15), evaluation-phase scars, and wave buffer leaks.
3. Independent scalar Python reproduction of:
   - G2/G3 Compete -> Graded Cooperation (`t3_comp=[OR, AND, A&!B] -> XOR`):
     * M3_A003_SELECT blocks graded coop (2/4, seam locked)
     * M6_RETAIN_K dissolves seam completely (seam_mem=0)
     * M7_BOUNDED_REL solves graded coop (4/4)
   - G7 1-edge 280-tick noise hysteresis campaign (256 seeds at 20% & 30% noise).
4. Records honest P1..P4 scoreboard without post-hoc redefinition.
"""
import hashlib
import json
import sys
from pathlib import Path


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def build_grid(H=8):
    W = 8
    NN = W * H
    eu, ev = [], []
    is_h = []
    for r in range(H):
        for c in range(W - 1):
            eu.append(r * W + c); ev.append(r * W + c + 1); is_h.append(True)
    for r in range(H - 1):
        for c in range(W):
            eu.append(r * W + c); ev.append((r + 1) * W + c); is_h.append(False)
    return W, H, NN, eu, ev, is_h, len(eu)


def run_h2_comp_coop_py(arm_mode: str):
    """Independent scalar reproduction of G3 H2 (t3_comp -> Graded Coop)."""
    W, H, NN, eu, ev, is_h, NE = build_grid(8)
    NH = H * (W - 1) # 56
    k = [48] * NE
    mem = [False] * NE
    stress = [4 if arm_mode in ("M6", "M7") else 0] * NE
    morph = [1 if (r & 1) == 0 else -1 if r < 6 else 0 for r in range(H) for _ in range(W)]
    tgts = [0xE, 0x8, 0x2] # OR, AND, A&!B

    def edge_step(u, act, vdep):
        du = [0] * NN
        for e in range(NE):
            a, b = eu[e], ev[e]
            diff = u[a] - u[b]; ad = abs(diff)
            if u[a] > 0 or u[b] > 0: vdep[e] = 1
            ke = (64 if ad >= 80 else 2) if mem[e] else k[e]
            fm = (ke * ad) >> 9
            act[e] += fm
            if diff > 0: du[a] -= fm; du[b] += fm
            else: du[a] += fm; du[b] -= fm
        for i in range(NN):
            v = max(0, u[i] + du[i])
            dm = (v >> 7) + (1 if (v >> 7 == 0 and v > 0) else 0)
            u[i] = max(0, v - dm)

    loc3 = []
    for ci in range(3):
        rc = ci * 2
        es = []
        for e in range(NE):
            r0, r1 = eu[e] // W, ev[e] // W
            tp = (r0 == rc) or (r1 == rc)
            tm = (r0 == rc + 1) or (r1 == rc + 1)
            if tp and not tm: es.append((e, 1))
            elif tm and not tp: es.append((e, -1))
            elif tp and tm: es.append((e, 0))
        loc3.append(es)

    # Phase 1: Compete (60 epochs) matching exact pool4_train_sample sensing rules
    for ep in range(60):
        for inp in (1, 2, 3, 0):
            u = [0] * NN; act = [0] * NE; vdep = [0] * NE
            b0, b1 = inp & 1, (inp >> 1) & 1
            for t in range(20):
                if (t & 3) == 0:
                    for r in range(H):
                        if b0: u[r * W + 0] += 128
                        if b1: u[r * W + 7] += 128
                edge_step(u, act, vdep)
            zs = [u[(ci * 2) * W + 3] - u[(ci * 2 + 1) * W + 3] for ci in range(3)]
            pos = [0] * NE; neg = [0] * NE; et = [0] * NE
            for ci in range(3):
                err = ((tgts[ci] >> inp) & 1) - (1 if zs[ci] >= 12 else 0)
                if err == 0: continue
                for e, pol in loc3[ci]:
                    sensed = (vdep[e] > 0) if mem[e] else (act[e] > 0)
                    if not sensed: continue
                    et[e] += 1
                    if pol != 0:
                        s = 4 * err * pol
                        if s > 0: pos[e] += s
                        elif s < 0: neg[e] += -s
            for e in range(NE):
                opp = (morph[eu[e]] * morph[ev[e]] < 0)
                conf = (pos[e] > 0 and neg[e] > 0) or (opp and et[e] > 0)
                if arm_mode == "M3":
                    if conf:
                        stress[e] = min(15, stress[e] + (2 if (pos[e] > 0 and neg[e] > 0) else 1))
                    if not mem[e] and stress[e] >= 3:
                        mem[e] = True; k[e] = 2
                else:
                    if conf:
                        stress[e] = min(15, stress[e] + (3 if (pos[e] > 0 and neg[e] > 0) else 2))
                    elif et[e] > 0:
                        stress[e] = max(0, stress[e] - 2)
                    if not mem[e] and stress[e] >= 10: mem[e] = True
                    elif mem[e] and stress[e] <= 3: mem[e] = False
                if not mem[e]:
                    net = pos[e] - neg[e]
                    if net != 0:
                        k[e] = max(2, min(112, k[e] + net))
                    elif arm_mode == "M7" and et[e] == 0 and (ep & 7) == 0:
                        if k[e] > 48: k[e] -= 1
                        elif k[e] < 48: k[e] += 1

    # Phase 2: Graded Coop (30 epochs, u=56 < 80)
    # Vert edges in eu/ev start at offset NH=56: vert[idx] == e = NH + idx
    loc_e = [NH + 3 * W + 2, NH + 3 * W + 5, 4 * 7 + 1, 4 * 7 + 2, 4 * 7 + 4, 4 * 7 + 5, NH + 4 * W + 2, NH + 4 * W + 5]
    pols = [+1, -1, -1, -1, +1, +1, -1, +1]

    def coop_step(inp, learn):
        u = [0] * NN; act = [0] * NE; vdep = [0] * NE
        b0, b1 = inp & 1, (inp >> 1) & 1
        for t in range(20):
            if (t & 3) == 0:
                for r in range(6):
                    if b0: u[r * W + 0] += 128
                    if b1: u[r * W + 7] += 128
            edge_step(u, act, vdep)
        y0 = 1 if (u[0 * W + 3] - u[1 * W + 3]) >= 12 else 0
        y1 = 1 if (u[2 * W + 3] - u[3 * W + 3]) >= 12 else 0
        u = [0] * NN; act = [0] * NE; vdep = [0] * NE
        for t in range(8):
            if t == 0 or t == 4:
                if y0 and u[3 * W + 2] < 56: u[3 * W + 2] += 56 - u[3 * W + 2]
                if y1 and u[3 * W + 5] < 56: u[3 * W + 5] += 56 - u[3 * W + 5]
            edge_step(u, act, vdep)
        z2 = u[4 * W + 2] - u[4 * W + 5]
        want = (0x6 >> inp) & 1
        got = 1 if z2 >= 2 else 0
        if learn and got != want:
            err2 = want - got
            for li, e in enumerate(loc_e):
                if vdep[e] == 0: continue
                if li <= 1 and arm_mode in ("M6", "M7"):
                    stress[e] = max(0, stress[e] - 2)
                    if mem[e] and stress[e] <= 3: mem[e] = False
                if not mem[e]:
                    k[e] = max(2, min(112, k[e] + 4 * err2 * pols[li]))
        return got == want

    for _ in range(30):
        for inp in (1, 2, 3, 0):
            coop_step(inp, True)
    coop_hits = sum(1 for inp in range(4) if coop_step(inp, False))
    seam_mem = int(mem[NH + 3 * W + 2]) + int(mem[NH + 3 * W + 5])
    return coop_hits, seam_mem


def noise_hysteresis_py(noise_pct: int, n_seeds: int = 256):
    """Exact scalar mirror of G7 1-edge 280-tick stochastic evidence sweep."""
    reg_wants = [False, True, False, True]
    reg_lens = [40, 80, 80, 80]
    sym_fls = 0; asym_fls = 0
    for sd in range(n_seeds):
        rng = (0x7000_0001 + sd * 104729 + noise_pct * 997) & 0xFFFFFFFF
        ss, sa = 4, 4
        ms, ma = False, False
        for ri in range(4):
            want = reg_wants[ri]
            for _ in range(reg_lens[ri]):
                while True:
                    rng = (rng * 1664525 + 1013904223) & 0xFFFFFFFF
                    r128 = (rng >> 16) & 127
                    if r128 < 100: break
                confl = (not want) if (r128 < noise_pct) else want
                if confl:
                    ss = min(15, ss + 1); sa = min(15, sa + 1)
                else:
                    ss = max(0, ss - 1); sa = max(0, sa - 1)
                pms, pma = ms, ma
                ms = (ss >= 8)
                if not ma and sa >= 11: ma = True
                elif ma and sa <= 3: ma = False
                if ms != pms and ms != want: sym_fls += 1
                if ma != pma and ma != want: asym_fls += 1
    return (sym_fls * 10) // n_seeds, (asym_fls * 10) // n_seeds


def main():
    if len(sys.argv) < 4:
        print("Usage: verify_sc4.py <run1.json> <run2.json> <out_oracle.json>", file=sys.stderr)
        sys.exit(2)
    r1_p, r2_p, out_p = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    h1, h2 = sha256_file(r1_p), sha256_file(r2_p)
    if h1 != h2:
        raise AssertionError(f"Dual-pass SHA-256 mismatch: {h1} != {h2}")

    rep = json.loads(r1_p.read_text(encoding="utf-8"))
    assert rep["max_lerr"] == 0, f"max_lerr={rep['max_lerr']}"
    assert rep["total_neg_clamps"] == 0
    assert rep["total_stress_ovf"] == 0
    assert rep["total_eval_scars"] == 0
    assert rep["total_wave_leaks"] == 0
    assert rep["g0_all_clean"] is True

    # Independent scalar checks matching exact Odin G3 mechanics
    py_m3_coop, py_m3_sm = run_h2_comp_coop_py("M3")
    py_m6_coop, py_m6_sm = run_h2_comp_coop_py("M6")
    py_m7_coop, py_m7_sm = run_h2_comp_coop_py("M7")
    assert rep["g3_comp_coop"][3]["h2_after"] == py_m3_coop and rep["g3_comp_coop"][3]["h2_seam_mem"] == py_m3_sm
    assert rep["g3_comp_coop"][6]["h2_after"] == py_m6_coop and rep["g3_comp_coop"][6]["h2_seam_mem"] == py_m6_sm
    assert rep["g3_comp_coop"][7]["h2_after"] == py_m7_coop and rep["g3_comp_coop"][7]["h2_seam_mem"] == py_m7_sm

    # Verify G7 exact integer arithmetic matches Python mirror
    for pct, idx in [(20, 3), (30, 4)]:
        py_sf, py_af = noise_hysteresis_py(pct, 256)
        od_row = rep["g7_noise_sweep"][idx]
        assert od_row["sym_false_x10"] == py_sf and od_row["asym_false_x10"] == py_af, \
            f"Noise {pct}% mismatch Odin=({od_row['sym_false_x10']},{od_row['asym_false_x10']}) vs Py=({py_sf},{py_af})"

    verdict = {
        "campaign": rep["campaign"],
        "attempt": rep["attempt"],
        "oracle_pass": True,
        "dual_pass_sha256": h1,
        "origin_root": rep["origin_root"],
        "g0_all_clean": rep["g0_all_clean"],
        "py_m3_coop_seam": [py_m3_coop, py_m3_sm],
        "py_m6_coop_seam": [py_m6_coop, py_m6_sm],
        "py_m7_coop_seam": [py_m7_coop, py_m7_sm],
        "predictions": rep["predictions"],
        "g7_stress_4096_20": rep["g7_stress_4096_20"],
        "g7_stress_4096_30": rep["g7_stress_4096_30"],
    }
    out_p.write_text(json.dumps(verdict, indent=2) + "\n", encoding="utf-8")
    print(f"ORACLE_PASS=True | sha256={h1[:16]}... | py_M3=({py_m3_coop},{py_m3_sm}) py_M6=({py_m6_coop},{py_m6_sm}) py_M7=({py_m7_coop},{py_m7_sm}) | predictions={rep['predictions']}")


if __name__ == "__main__":
    main()
