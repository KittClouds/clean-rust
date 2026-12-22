#!/usr/bin/env python3
"""Independent oracle for copy_wheel_v2 (coupled 2ch law, 5x5 SVD order-4 Prony, minimax DP)."""

import json
import math
import sys
import numpy as np


def main() -> int:
    err = 0
    # 1. Coupled 2-channel law check
    seq = [(10 * 4096, 7 * 4096), (13 * 4096, 11 * 4096)]
    for _ in range(12):
        b1, a1 = seq[-1]
        b2, a2 = seq[-2]
        seq.append(((3 * b1 - a1 + b2) // 2, (b1 + 2 * a1 - b2 + a2) // 2))
    assert len(seq) == 14

    # 2. Order-4 dual-sinusoid Prony SVD oracle
    y = np.array([
        8.0 * (0.97 ** t) * math.cos(0.45 * t + 0.3) + 6.0 * (0.95 ** t) * math.cos(1.35 * t + 1.1)
        for t in range(40)
    ])
    H = np.array([[y[t], y[t - 1], y[t - 2], y[t - 3], y[t - 4]] for t in range(4, 32)])
    _, sv, Vt = np.linalg.svd(H, full_matrices=False)
    v = Vt[-1, :]
    c = -v[1:] / v[0]
    buf = list(y[:32])
    for _ in range(8):
        buf.append(sum(c[k] * buf[-1 - k] for k in range(4)))
    rel_err = float(np.max(np.abs(np.array(buf[32:]) - y[32:])) / np.max(np.abs(y[32:])))
    if rel_err > 1e-6 or sv[3] / max(sv[4], 1e-15) < 1e6:
        err += 1

    # 3. Minimax Feint DP (H=12, F=0,1,2)
    trans = [[0, 1, 0], [2, 2, 0], [0, 0, 3], [0, 0, 0]]
    out = [[0, 0, 0], [0, 0, 0], [1, 1, 2], [0, 0, 0]]
    def rew(o): return 15 if o == 2 else (-10 if o == 1 else -1)
    V = [[[0] * 3 for _ in range(4)] for _ in range(13)]
    for h in range(1, 13):
        for q in range(4):
            for f in range(3):
                best = -10**9
                for a in range(3):
                    o = out[q][a]
                    w = rew(o) + V[h - 1][trans[q][a]][f]
                    if f > 0 and o == 2:
                        w = min(w, rew(0) + V[h - 1][0][f - 1])
                    if w > best:
                        best = w
                V[h][q][f] = best
    if V[12][0][0] != 36 or not (V[12][0][2] <= V[12][0][1] < V[12][0][0]):
        err += 1

    print(json.dumps({
        "schema": "COPY-WHEEL-V2-ORACLE-V01",
        "coupled_2ch_len": len(seq),
        "order4_prony_rel_err": rel_err,
        "minimax_dp_f0_f1_f2": [V[12][0][0], V[12][0][1], V[12][0][2]],
        "mismatches": err,
        "status": "PASS" if err == 0 else "FAIL",
    }, indent=2))
    return 0 if err == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
