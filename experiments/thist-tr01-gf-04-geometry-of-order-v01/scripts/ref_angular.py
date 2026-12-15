"""Independent 90-digit angular reference for the cone predicate (no rational scores, no Rust code).

Poincare disk as complex numbers: translate the apex x to 0 with z -> (z - x)/(1 - conj(x) z); the outward
direction at x is then arg(x). y is in the cone iff the angle to it is at most psi = asin(2K / sinh h_x).
usage: python -I -B ref_angular.py <cone-points.jsonl> <out.json>
"""
import json
import sys

import mpmath as mp

mp.mp.dps = 90


def verdict(x, y, k):
    zx, zy = mp.mpc(mp.mpf(x[0]), mp.mpf(x[1])), mp.mpc(mp.mpf(y[0]), mp.mpf(y[1]))
    two_k = 2 * mp.mpf(k[0]) / mp.mpf(k[1])
    hx, hy = 2 * mp.atanh(abs(zx)), 2 * mp.atanh(abs(zy))
    if mp.sinh(hx) < two_k:
        return "inapplicable"
    if mp.sinh(hy) < two_k:
        return "inapplicable"
    if zx == zy:
        return "inapplicable"
    w = (zy - zx) / (1 - mp.conj(zx) * zy)
    xi = abs(mp.arg(w / zx))
    return "inside" if xi <= mp.asin(two_k / mp.sinh(hx)) else "outside"


def main(src, dst):
    total = disagree = accepted = 0
    examples = []
    for line in open(src, encoding="utf-8"):
        r = json.loads(line)
        # json floats are the exact doubles the Rust observer used; mpf(float) keeps them exactly.
        ref = verdict(r["x"], r["y"], r["k"])
        rust = r["exact"].split(":")[0]
        rust = "inside" if rust == "boundary" else rust
        total += 1
        accepted += ref == "inside"
        if ref != rust:
            disagree += 1
            if len(examples) < 5:
                examples.append({**r, "reference": ref})
    out = {"precision_digits": mp.mp.dps, "compared": total, "accepted_by_reference": accepted,
           "disagreements_with_exact_rational": disagree, "examples": examples}
    json.dump(out, open(dst, "w", encoding="utf-8"), indent=1)
    print(json.dumps(out)[:600])


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
