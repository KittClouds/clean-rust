"""Strict observatory script for CAMP FANG-OMEGA a002 (G1A Curl + G2B Modern Opts).

Executes real float64 dynamics BEHIND THE GLASS:
  - G1A: 1,024 seeds x 3 curl games x 4 unlabeled optimizers = 12,288 traces (T=24, D=4)
  - G2B: 1,024 seeds x 4 archs      x 4 unlabeled modern opts = 16,384 traces (T=24, D=4)

Emits under C:/orraea-odin-target/camp-fang-a002/fixture/:
  - fg2_foreign_traces_q16.bin  (STRICTLY UNLABELED i32 Q16 trajectories, shuffled opt order)
  - fg2_foreign_traces_key.json (PYTHON-ONLY key for verify_fg2.py)
  - FG2-TRACES-MANIFEST.json    (SHA-256 custody lock)
"""
from __future__ import annotations

import hashlib
import json
import math
import pathlib
import random
import struct

OUT_DIR = pathlib.Path(r"C:\orraea-odin-target\camp-fang-a002\fixture")
N_SEEDS = 1024
STEPS = 24
DIM = 4
Q_SCALE = 65536.0
CLAMP_I32 = (1 << 30) - 1

G1A_GAMES = ["Bilinear_Minimax", "Coupled_Oscillator", "Skew_Saddle"]
G1A_OPTS = ["GDA", "ExtraGradient", "OptimisticAdam", "Symplectic"]
G2B_ARCHS = ["TP_Binding", "RGCN_4Rel", "QK_Attn", "HeavyTail_MLP"]
G2B_OPTS = ["AdamW", "Lion", "RMSProp", "Sophia_Clip"]


def q16(x: float) -> int:
    if not math.isfinite(x):
        return CLAMP_I32 if x > 0 else -CLAMP_I32
    v = int(round(x * Q_SCALE))
    if v > CLAMP_I32:
        return CLAMP_I32
    if v < -CLAMP_I32:
        return -CLAMP_I32
    return v


def curl_field(game: int, th: list[float]) -> tuple[float, list[float]]:
    x0, y0, x1, y1 = th
    r2 = 0.5 * (x0 * x0 + y0 * y0 + x1 * x1 + y1 * y1)
    if game == 0:
        # Pure Hamiltonian minimax: F = (y, -x)
        return r2, [y0, -x0, y1, -x1]
    if game == 1:
        # Coupled oscillator with mild convex damping
        g, w = 0.08, 1.0
        return r2, [g * x0 + w * y0, -w * x0 + g * y0, g * x1 + w * y1, -w * x1 + g * y1]
    # Skew_Saddle: strong rotational curl + drift
    g, w = 0.20, 1.5
    return r2, [g * x0 + w * y0, -w * x0 + g * y0, g * x1 + w * y1, -w * x1 + g * y1]


def run_g1a_trace(game: int, opt: int, th0: list[float]) -> bytes:
    th = list(th0)
    eta = (0.18, 0.22, 0.10, 0.20)[opt]
    m = [0.0] * DIM
    v = [0.0] * DIM
    prev_f = curl_field(game, th)[0]
    prev_g = curl_field(game, th)[1]
    buf = bytearray()
    for t in range(1, STEPS + 1):
        loss, g = curl_field(game, th)
        if opt == 0:  # GDA
            dth = [-eta * g[j] for j in range(DIM)]
        elif opt == 1:  # ExtraGradient
            mid = [th[j] - eta * g[j] for j in range(DIM)]
            _, gm = curl_field(game, mid)
            dth = [-eta * gm[j] for j in range(DIM)]
        elif opt == 2:  # OptimisticAdam
            og = [2.0 * g[j] - prev_g[j] for j in range(DIM)]
            b1, b2, eps = 0.85, 0.99, 1e-8
            c1, c2 = 1.0 - b1**t, 1.0 - b2**t
            dth = [0.0] * DIM
            for j in range(DIM):
                m[j] = b1 * m[j] + (1.0 - b1) * og[j]
                v[j] = b2 * v[j] + (1.0 - b2) * og[j] * og[j]
                dth[j] = -eta * (m[j] / c1) / (math.sqrt(v[j] / c2) + eps)
            prev_g = list(g)
        else:  # Symplectic leapfrog update (x updated before evaluating F_y!)
            x0_n = th[0] - eta * g[0]
            x1_n = th[2] - eta * g[2]
            _, g_mid = curl_field(game, [x0_n, th[1], x1_n, th[3]])
            y0_n = th[1] - eta * g_mid[1]
            y1_n = th[3] - eta * g_mid[3]
            dth = [x0_n - th[0], y0_n - th[1], x1_n - th[2], y1_n - th[3]]
        vals = [q16(x) for x in th] + [q16(x) for x in g] + [q16(x) for x in dth] + [q16(loss)]
        buf.extend(struct.pack("<13i", *vals))
        for j in range(DIM):
            th[j] += dth[j]
        prev_f = loss
    _ = prev_f
    return bytes(buf)


def g2b_loss_grad(arch: int, th: list[float], tgt: list[float], t: int, spike_sgn: float) -> tuple[float, list[float], list[float]]:
    if arch == 0:  # TP_Binding
        u0, v0, u1, v1 = th
        e0 = u0 * v0 - tgt[0]; e1 = u1 * v1 - tgt[1]
        loss = 0.5 * (e0 * e0 + e1 * e1)
        g = [e0 * v0, e0 * u0, e1 * v1, e1 * u1]
        h = [v0 * v0 + 0.1, u0 * u0 + 0.1, v1 * v1 + 0.1, u1 * u1 + 0.1]
        return loss, g, h
    if arch == 1:  # RGCN 40:12:4:1
        w = (40.0, 12.0, 4.0, 1.0)
        loss = sum(0.5 * w[j] * (th[j] - tgt[j]) ** 2 for j in range(DIM))
        g = [w[j] * (th[j] - tgt[j]) for j in range(DIM)]
        return loss, g, list(w)
    if arch == 2:  # QK_Attn softmax CE
        mx = max(th)
        ex = [math.exp(x - mx) for x in th]
        s = sum(ex)
        p = [e / s for e in ex]
        loss = -sum(tgt[j] * math.log(max(p[j], 1e-12)) for j in range(DIM))
        g = [p[j] - tgt[j] for j in range(DIM)]
        h = [max(p[j] * (1.0 - p[j]), 0.02) for j in range(DIM)]
        return loss, g, h
    # arch == 3: HeavyTail_MLP (50x wrong-sign spike on step t % 7 == 0!)
    loss = sum(0.5 * (th[j] - tgt[j]) ** 2 for j in range(DIM))
    g = [th[j] - tgt[j] for j in range(DIM)]
    if t % 7 == 0:
        g = [g[j] + spike_sgn * (20.0 if (j % 2 == 0) else -15.0) for j in range(DIM)]
    h = [1.0, 1.0, 1.0, 1.0]
    return loss, g, h


def run_g2b_trace(arch: int, opt: int, th0: list[float], tgt: list[float], spike_sgn: float) -> bytes:
    th = list(th0)
    m = [0.0] * DIM
    v = [0.0] * DIM
    lr = (0.09, 0.09, 0.09, 0.14)[opt]
    if arch == 1 and opt == 3:
        lr = 0.25
    buf = bytearray()
    for t in range(1, STEPS + 1):
        loss, g, h = g2b_loss_grad(arch, th, tgt, t, spike_sgn)
        dth = [0.0] * DIM
        if opt == 0:  # AdamW (decoupled weight decay wd=0.06)
            b1, b2, eps, wd = 0.9, 0.999, 1e-8, 0.06
            c1, c2 = 1.0 - b1**t, 1.0 - b2**t
            for j in range(DIM):
                m[j] = b1 * m[j] + (1.0 - b1) * g[j]
                v[j] = b2 * v[j] + (1.0 - b2) * g[j] * g[j]
                dth[j] = -lr * wd * th[j] - lr * (m[j] / c1) / (math.sqrt(v[j] / c2) + eps)
        elif opt == 1:  # Lion (strict constant |dtheta| == lr!)
            b1, b2 = 0.9, 0.99
            for j in range(DIM):
                c = b1 * m[j] + (1.0 - b1) * g[j]
                dth[j] = -lr * (1.0 if c > 0 else (-1.0 if c < 0 else 0.0))
                m[j] = b2 * m[j] + (1.0 - b2) * g[j]
        elif opt == 2:  # RMSProp (no first moment!)
            rho, eps = 0.9, 1e-8
            for j in range(DIM):
                v[j] = rho * v[j] + (1.0 - rho) * g[j] * g[j]
                dth[j] = -lr * g[j] / (math.sqrt(v[j]) + eps)
        else:  # Sophia-Clip (momentum divided by diagonal Hessian proxy, clipped [-1, 1])
            b1, b2, gam = 0.9, 0.95, 0.1
            for j in range(DIM):
                m[j] = b1 * m[j] + (1.0 - b1) * g[j]
                v[j] = b2 * v[j] + (1.0 - b2) * h[j]
                u = m[j] / max(v[j], gam)
                if u > 1.0:
                    u = 1.0
                elif u < -1.0:
                    u = -1.0
                dth[j] = -lr * u
        vals = [q16(x) for x in th] + [q16(x) for x in g] + [q16(x) for x in dth] + [q16(loss)]
        buf.extend(struct.pack("<13i", *vals))
        for j in range(DIM):
            th[j] += dth[j]
    return bytes(buf)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    n_g1a = N_SEEDS * len(G1A_GAMES) * len(G1A_OPTS)
    n_g2b = N_SEEDS * len(G2B_ARCHS) * len(G2B_OPTS)
    header = struct.pack("<8sIIIIII", b"FGTQ0002", 2, n_g1a, n_g2b, STEPS, DIM, 16)
    assert len(header) == 32
    chunks = [header]
    key_g1a = []
    key_g2b = []

    for sid in range(N_SEEDS):
        for gi in range(len(G1A_GAMES)):
            rng = random.Random(0x61A0_0000 ^ (sid * 1315423911) ^ (gi * 2654435761))
            th0 = [rng.uniform(-2.0, 2.0) for _ in range(DIM)]
            order = [0, 1, 2, 3]
            rng.shuffle(order)
            for opt in order:
                chunks.append(run_g1a_trace(gi, opt, th0))
                key_g1a.append({"idx": len(key_g1a), "seed_id": sid, "game_id": gi, "opt_id": opt})

    for sid in range(N_SEEDS):
        for ai in range(len(G2B_ARCHS)):
            rng = random.Random(0x62B0_0000 ^ (sid * 1315423911) ^ (ai * 2654435761))
            if ai == 0:
                th0 = [rng.uniform(1.6, 2.6), rng.uniform(0.2, 0.5), rng.uniform(-2.6, -1.6), rng.uniform(0.2, 0.5)]
                tgt = [rng.uniform(0.8, 1.5), rng.uniform(-1.5, -0.8), 0.0, 0.0]
            elif ai == 2:
                hot = rng.randrange(DIM)
                tgt = [0.02] * DIM; tgt[hot] = 0.94
                th0 = [rng.uniform(-2.5, 2.5) for _ in range(DIM)]; th0[hot] = rng.uniform(-3.0, -1.5)
            else:
                th0 = [rng.uniform(-1.5, 1.5) for _ in range(DIM)]
                tgt = [rng.uniform(-0.8, 0.8) for _ in range(DIM)]
            spike_sgn = 1.0 if rng.random() > 0.5 else -1.0
            order = [0, 1, 2, 3]
            rng.shuffle(order)
            for opt in order:
                chunks.append(run_g2b_trace(ai, opt, th0, tgt, spike_sgn))
                key_g2b.append({"idx": len(key_g2b), "seed_id": sid, "arch_id": ai, "opt_id": opt})

    blob = b"".join(chunks)
    bin_path = OUT_DIR / "fg2_foreign_traces_q16.bin"
    bin_path.write_bytes(blob)
    bin_sha = hashlib.sha256(blob).hexdigest()

    key_obj = {
        "schema": "fg2-foreign-traces-key-v1",
        "g1a_games": G1A_GAMES, "g1a_opts": G1A_OPTS,
        "g2b_archs": G2B_ARCHS, "g2b_opts": G2B_OPTS,
        "n_g1a": n_g1a, "n_g2b": n_g2b, "steps": STEPS, "dim": DIM, "q_shift": 16,
        "note": "PYTHON-ONLY oracle key; Odin camp_fang_a002.exe NEVER reads this file.",
        "g1a_rows": key_g1a,
        "g2b_rows": key_g2b,
    }
    key_bytes = (json.dumps(key_obj) + "\n").encode("utf-8")
    key_path = OUT_DIR / "fg2_foreign_traces_key.json"
    key_path.write_bytes(key_bytes)
    key_sha = hashlib.sha256(key_bytes).hexdigest()

    man = {
        "schema": "fg2-traces-manifest-v1",
        "n_g1a": n_g1a, "n_g2b": n_g2b, "steps": STEPS, "dim": DIM, "q_shift": 16,
        "files": [
            {"path": bin_path.as_posix(), "bytes": len(blob), "sha256": bin_sha},
            {"path": key_path.as_posix(), "bytes": len(key_bytes), "sha256": key_sha},
        ],
    }
    (OUT_DIR / "FG2-TRACES-MANIFEST.json").write_text(json.dumps(man, indent=2) + "\n", encoding="utf-8")
    print(f"FG2_FIXTURE_OK g1a={n_g1a} g2b={n_g2b} bin_bytes={len(blob)} bin_sha={bin_sha} key_sha={key_sha}")


if __name__ == "__main__":
    main()
