"""Independent high-precision truth for the precision atlas (mpmath; no Rust code).

usage: python -I -B r01_precision_reference.py <pairs.jsonl> <out.json>
Each pair carries its two edge paths from the lowest common ancestor; the edge isometry is
re-implemented here: boost by tau along e1, then the Householder reflection taking e1 to dir.
"""
import json
import math
import sys

from mpmath import mp, mpf, sqrt, cosh, sinh, acosh

REPS = ["local_f64", "local_f32", "global_poincare_f64", "global_poincare_f32", "global_lorentz_f64", "global_lorentz_f32"]


def compose(path):
    dim = len(path[0][0]) if path else 0
    v = [mpf(1)] + [mpf(0)] * dim
    for direction, tau in path:
        d = [mpf(x) for x in direction]
        n = sqrt(sum(x * x for x in d))  # directions are stored in f64; renormalise exactly
        d = [x / n for x in d]
        ch, sh = cosh(mpf(tau)), sinh(mpf(tau))
        v[0], v[1] = ch * v[0] + sh * v[1], sh * v[0] + ch * v[1]
        w = [(1 - d[0]) if i == 0 else -d[i] for i in range(dim)]
        ww = sum(x * x for x in w)
        if ww > mpf("1e-30"):
            k = 2 * sum(a * b for a, b in zip(w, v[1:])) / ww
            for i in range(dim):
                v[i + 1] -= k * w[i]
    return v


def truth(u, v):
    length = sum(t for _, t in u) + sum(t for _, t in v)
    mp.dps = int(length * 0.9) + 50  # cancellation at the LCA frame costs about exp(length) digits
    x, y = compose(u), compose(v)
    if not x[1:]:
        x = [mpf(1)] + [mpf(0)] * (len(y) - 1)
    if not y[1:]:
        y = [mpf(1)] + [mpf(0)] * (len(x) - 1)
    inner = x[0] * y[0] - sum(a * b for a, b in zip(x[1:], y[1:]))
    return float(acosh(max(inner, mpf(1))))


def main():
    out = []
    for line in open(sys.argv[1], encoding="utf-8"):
        cfg = json.loads(line)
        rows = [(truth(p["u"], p["v"]), p) for p in cfg["pairs"]]
        rec = {k: cfg[k] for k in ("depth", "dim", "tau", "nodes", "local_ns_per_pair", "global_ns_per_pair")}
        rec["pairs"] = len(rows)
        rec["max_root_radius"] = max(p["max_root_radius"] for _, p in rows)
        rec["representations"] = {}
        for name in REPS:
            errs, rel, nonfinite = [], [], 0
            for t, p in rows:
                g = p[name]
                if g is None:
                    nonfinite += 1
                    continue
                errs.append(abs(g - t))
                rel.append(abs(g - t) / max(t, 1e-300))
            inversions = comparable = 0
            for i in range(len(rows)):
                for j in range(i + 1, len(rows)):
                    a, b = rows[i][0] - rows[j][0], None
                    gi, gj = rows[i][1][name], rows[j][1][name]
                    if abs(a) < 1e-6 or gi is None or gj is None:
                        continue
                    comparable += 1
                    inversions += (gi - gj) * a < 0 or gi == gj
            rec["representations"][name] = {
                "nonfinite": nonfinite,
                "max_abs_error": max(errs) if errs else None,
                "max_rel_error": max(rel) if rel else None,
                "median_abs_error": sorted(errs)[len(errs) // 2] if errs else None,
                "rank_inversion_rate": inversions / comparable if comparable else None,
            }
        out.append(rec)
        print(cfg["depth"], cfg["dim"], cfg["tau"], " ".join(
            f"{n}={rec['representations'][n]['max_abs_error']}" if rec["representations"][n]["max_abs_error"] is None
            else f"{rec['representations'][n]['max_abs_error']:.1e}/{rec['representations'][n]['nonfinite']}" for n in REPS), flush=True)
    json.dump(out, open(sys.argv[2], "w", encoding="utf-8"), indent=1)


if __name__ == "__main__":
    main()
