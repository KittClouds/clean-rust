"""Strict observatory script for CAMP FANG-OMEGA a001 (Block F1).

Executes real float64 backpropagation BEHIND THE GLASS across:
  1,024 seeds x 4 architectures x 3 optimizers = 12,288 trajectories (T=24, D=4).

Outputs under C:/orraea-odin-target/camp-fang-a001/fixture/:
  - foreign_traces_q16.bin       (STRICTLY UNLABELED quantized i32 Q16 trajectories)
  - foreign_traces_key.json      (Python-only ground truth for verify_fg1.py)
  - FOREIGN-TRACES-MANIFEST.json (SHA-256 lock read pre/post)
"""
from __future__ import annotations

import hashlib
import json
import math
import pathlib
import random
import struct

OUT_DIR = pathlib.Path(r"C:\orraea-odin-target\camp-fang-a001\fixture")
N_SEEDS = 1024
N_ARCHS = 4
N_OPTS = 3
STEPS = 24
DIM = 4
Q_SCALE = 65536.0
CLAMP_I32 = (1 << 30) - 1

ARCH_NAMES = ["TP_Binding", "RGCN_4Rel", "QK_Attn", "Ravine_Diag"]
OPT_NAMES = ["SGD", "Momentum", "Adam"]


def q16(x: float) -> int:
    if not math.isfinite(x):
        return CLAMP_I32 if x > 0 else -CLAMP_I32
    v = int(round(x * Q_SCALE))
    if v > CLAMP_I32:
        return CLAMP_I32
    if v < -CLAMP_I32:
        return -CLAMP_I32
    return v


def arch_loss_grad(arch: int, theta: list[float], target: list[float]) -> tuple[float, list[float]]:
    if arch == 0:
        # TP_Binding bilinear: L = 0.5 * ((u0*v0 - t0)^2 + (u1*v1 - t1)^2)
        u0, v0, u1, v1 = theta
        e0 = u0 * v0 - target[0]
        e1 = u1 * v1 - target[1]
        loss = 0.5 * (e0 * e0 + e1 * e1)
        return loss, [e0 * v0, e0 * u0, e1 * v1, e1 * u1]
    if arch == 1:
        # R-GCN 40:12:4:1 imbalance
        w = (40.0, 12.0, 4.0, 1.0)
        loss = 0.0
        g = [0.0, 0.0, 0.0, 0.0]
        for j in range(DIM):
            e = theta[j] - target[j]
            loss += 0.5 * w[j] * e * e
            g[j] = w[j] * e
        return loss, g
    if arch == 2:
        # Q/K Softmax attention saturation (cross-entropy against sharp target probs)
        m = max(theta)
        exps = [math.exp(x - m) for x in theta]
        s = sum(exps)
        p = [e / s for e in exps]
        loss = -sum(target[j] * math.log(max(p[j], 1e-12)) for j in range(DIM))
        g = [p[j] - target[j] for j in range(DIM)]
        return loss, g
    # arch == 3: Diagonal Ravine 16x valley
    c = (16.0, 4.0, 1.0, 0.5)
    loss = 0.0
    g = [0.0, 0.0, 0.0, 0.0]
    for j in range(DIM):
        e = theta[j] - target[j]
        loss += 0.5 * c[j] * e * e
        g[j] = c[j] * e
    return loss, g


def init_problem(arch: int, rng: random.Random) -> tuple[list[float], list[float]]:
    if arch == 0:
        # Asymmetric bilinear scale to reveal gauge drift vs symmetry
        theta = [rng.uniform(1.6, 2.8), rng.uniform(0.15, 0.45), rng.uniform(-2.6, -1.5), rng.uniform(0.15, 0.45)]
        target = [rng.uniform(0.8, 1.6), rng.uniform(-1.5, -0.7), 0.0, 0.0]
        return theta, target
    if arch == 1:
        theta = [rng.uniform(-1.2, 1.2) for _ in range(DIM)]
        target = [rng.uniform(-0.8, 0.8) for _ in range(DIM)]
        return theta, target
    if arch == 2:
        # Sharp one-hot-ish target + saturated initial logits
        hot = rng.randrange(DIM)
        target = [0.02, 0.02, 0.02, 0.02]
        target[hot] = 0.94
        theta = [rng.uniform(-3.0, 3.0) for _ in range(DIM)]
        theta[hot] = rng.uniform(-3.5, -1.5)
        return theta, target
    theta = [rng.uniform(-1.5, 1.5) for _ in range(DIM)]
    target = [rng.uniform(-0.7, 0.7) for _ in range(DIM)]
    return theta, target


def step_lr(arch: int, opt: int) -> float:
    if arch == 1:
        return (0.032, 0.022, 0.09)[opt]
    if arch == 2:
        return (0.45, 0.28, 0.16)[opt]
    if arch == 3:
        return (0.075, 0.05, 0.10)[opt]
    return (0.08, 0.05, 0.08)[opt]


def run_trace(arch: int, opt: int, theta0: list[float], target: list[float]) -> bytes:
    theta = list(theta0)
    m = [0.0] * DIM
    v = [0.0] * DIM
    lr = step_lr(arch, opt)
    buf = bytearray()
    for t in range(1, STEPS + 1):
        loss, g = arch_loss_grad(arch, theta, target)
        if opt == 0:
            dtheta = [-lr * g[j] for j in range(DIM)]
        elif opt == 1:
            for j in range(DIM):
                m[j] = 0.85 * m[j] + g[j]
            dtheta = [-lr * m[j] for j in range(DIM)]
        else:
            b1, b2, eps = 0.9, 0.999, 1e-8
            c1 = 1.0 - b1**t
            c2 = 1.0 - b2**t
            dtheta = [0.0] * DIM
            for j in range(DIM):
                m[j] = b1 * m[j] + (1.0 - b1) * g[j]
                v[j] = b2 * v[j] + (1.0 - b2) * g[j] * g[j]
                mh = m[j] / c1
                vh = v[j] / c2
                dtheta[j] = -lr * mh / (math.sqrt(vh) + eps)
        # Emit (theta_q[4], g_q[4], dtheta_q[4], loss_q[1]) = 13 x i32 = 52 B
        vals = [q16(x) for x in theta] + [q16(x) for x in g] + [q16(x) for x in dtheta] + [q16(loss)]
        buf.extend(struct.pack("<13i", *vals))
        for j in range(DIM):
            theta[j] += dtheta[j]
    return bytes(buf)


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    n_traces = N_SEEDS * N_ARCHS * N_OPTS
    header = struct.pack("<8sIIIIII", b"FGTQ0001", 1, n_traces, STEPS, DIM, 16, 0)
    assert len(header) == 32

    chunks = [header]
    key_rows = []
    # Deterministic trace ordering: seed_id -> arch -> opt (unlabeled inside .bin!)
    # Shuffle opt order deterministically per (seed, arch) so position never leaks optimizer identity!
    for sid in range(N_SEEDS):
        for arch in range(N_ARCHS):
            rng_p = random.Random(0xF10B_0000 ^ (sid * 1315423911) ^ (arch * 2654435761))
            theta0, target = init_problem(arch, rng_p)
            opt_order = [0, 1, 2]
            rng_p.shuffle(opt_order)
            for opt in opt_order:
                chunks.append(run_trace(arch, opt, theta0, target))
                key_rows.append({"trace_idx": len(key_rows), "seed_id": sid, "arch_id": arch, "opt_id": opt})

    blob = b"".join(chunks)
    bin_path = OUT_DIR / "foreign_traces_q16.bin"
    bin_path.write_bytes(blob)
    bin_sha = sha256_bytes(blob)

    key_obj = {
        "schema": "fg1-foreign-traces-key-v1",
        "arch_names": ARCH_NAMES,
        "opt_names": OPT_NAMES,
        "n_traces": n_traces,
        "steps": STEPS,
        "dim": DIM,
        "q_shift": 16,
        "note": "PYTHON-ONLY oracle key; Odin camp_fang_a001.exe NEVER reads this file.",
        "rows": key_rows,
    }
    key_bytes = (json.dumps(key_obj) + "\n").encode("utf-8")
    key_path = OUT_DIR / "foreign_traces_key.json"
    key_path.write_bytes(key_bytes)
    key_sha = sha256_bytes(key_bytes)

    man = {
        "schema": "fg1-foreign-traces-manifest-v1",
        "n_traces": n_traces,
        "steps": STEPS,
        "dim": DIM,
        "q_shift": 16,
        "files": [
            {"path": bin_path.as_posix(), "bytes": len(blob), "sha256": bin_sha},
            {"path": key_path.as_posix(), "bytes": len(key_bytes), "sha256": key_sha},
        ],
    }
    man_path = OUT_DIR / "FOREIGN-TRACES-MANIFEST.json"
    man_path.write_text(json.dumps(man, indent=2) + "\n", encoding="utf-8")
    print(f"FIXTURE_OK traces={n_traces} bin_bytes={len(blob)} bin_sha={bin_sha} key_sha={key_sha}")


if __name__ == "__main__":
    main()
