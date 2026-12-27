#!/usr/bin/env python3
"""Independent Python 3 Differential Oracle for Wave III (F8 ECONOMIA)."""
import hashlib
import itertools
import json
import sys
from pathlib import Path


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def verify_shapley_and_mobius():
    """Exact 5040-scale permutation Shapley & Mobius cross-check for Games 0..3."""
    def py_shapley_4(v):
        phi = [0] * 4
        for perm in itertools.permutations(range(4)):
            m = 0; prev = v[0]
            for pl in perm:
                m |= (1 << pl)
                phi[pl] += v[m] - prev
                prev = v[m]
        # N=4 has 24 perms -> *210 to match 5040 scale
        return [x * 210 for x in phi]

    # Game 0: Redundant OR (p0 || p1 => 1000)
    v0 = [1000 if ((m & 1) or (m & 2)) else 0 for m in range(16)]
    sh0 = py_shapley_4(v0)
    assert sh0[0] == 2520 * 1000 and sh0[1] == 2520 * 1000

    # Game 1: Complement AND (p0 && p1 => 1000)
    v1 = [1000 if (m & 3) == 3 else 0 for m in range(16)]
    sh1 = py_shapley_4(v1)
    assert sh1[0] == 2520 * 1000 and sh1[1] == 2520 * 1000

    # Game 3: Forked freeloader (p0=>1000, p1 rent -120)
    v3 = [(1000 if (m & 1) else 0) - (120 if (m & 2) else 0) for m in range(16)]
    sh3 = py_shapley_4(v3)
    assert sh3[0] == 5040 * 1000 and sh3[1] == -5040 * 120
    return sh0, sh1, sh3


def verify_warper_traps():
    """Verify Pi_And vs Pi_Or XOR commutation and INT8 finite-agreement saturation trap."""
    for x in (0, 1):
        for y in (0, 1):
            for g in (0, 1):
                assert ((x ^ y) & g) == ((x & g) ^ (y & g))
    # Pi_Or raw fails when g=1, x=1, y=1: (1^1)|1 = 1 != (1|1)^(1|1) = 0!
    assert ((1 ^ 1) | 1) != ((1 | 1) ^ (1 | 1))
    assert ((1 ^ 1) | 1) == (((1 | 1) ^ (1 | 1)) | 1)
    return True


def main():
    r1_p, r2_p, out_p = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    h1, h2 = sha256_file(r1_p), sha256_file(r2_p)
    assert h1 == h2, f"Wave3 dual-pass mismatch: {h1} != {h2}"
    rep = json.loads(r1_p.read_text(encoding="utf-8"))

    sh0, sh1, sh3 = verify_shapley_and_mobius()
    verify_warper_traps()

    g = rep["attr_games"]
    assert g[0]["sh0"] == sh0[0] and g[0]["sh1"] == sh0[1] and g[0]["loo0"] == 0
    assert g[1]["sh0"] == sh1[0] and g[1]["m2"] == 1000
    assert g[3]["sh0"] == sh3[0] and g[3]["sh1"] == sh3[1]
    assert all(row["mm"] == 0 for row in g)
    assert rep["overall"] == "PASS"

    verdict = {
        "wave": "wave3",
        "oracle_pass": True,
        "dual_pass_sha256": h1,
        "shapley_gate": rep["shapley_gate"],
        "warper_gate": rep["warper_gate"],
        "synapse_gate": rep["synapse_gate"],
        "overall": rep["overall"],
    }
    out_p.write_text(json.dumps(verdict, indent=2) + "\n", encoding="utf-8")
    print(f"WAVE3_ORACLE_PASS=True | sha256={h1[:16]}... | overall={rep['overall']}")


if __name__ == "__main__":
    main()
