"""Wren's bench · repair R2: replace the seeded random lens family with an exact cover.

Claim under test (Blade 2): "offline C(H,width) enumeration is the problem".
Measurement: how expensive is the exact cover, really, at the horizons the
creature actually uses -- and what does it guarantee that a seeded family cannot?
"""
import json
import os
import time
from itertools import combinations

HERE = os.path.dirname(os.path.abspath(__file__))


def exact_cover(H, w=6):
    """Greedy cover of every 3-subset of ages 1..H by w-subsets. Bitmask, exact."""
    t0 = time.process_time()
    triples = list(combinations(range(1, H + 1), 3))
    tidx = {t: i for i, t in enumerate(triples)}
    n_tri = len(triples)
    lenses = list(combinations(range(1, H + 1), w))
    # mask per lens over triples
    masks = []
    for s in lenses:
        m = 0
        for t in combinations(s, 3):
            m |= 1 << tidx[t]
        masks.append((m, s))
    full = (1 << n_tri) - 1
    covered = 0
    chosen = []
    while covered != full:
        best_m, best_s, best_gain = 0, None, 0
        for m, s in masks:
            gain = bin(m & ~covered).count("1")
            if gain > best_gain:
                best_m, best_s, best_gain = m, s, gain
        if best_gain == 0:
            break
        covered |= best_m
        chosen.append(best_s)
    cpu = time.process_time() - t0
    return dict(H=H, width=w,
                candidate_lenses=len(lenses),
                triples=n_tri,
                cover_lenses=len(chosen),
                fully_covered=(covered == full),
                cover=[list(s) for s in chosen],
                cpu_seconds=round(cpu, 3),
                contains_2_3_15=any({2, 3, 15} <= set(s) for s in chosen))


def main():
    out = [exact_cover(H) for H in (8, 12, 16)]
    print(json.dumps([{k: v for k, v in r.items() if k != "cover"} for r in out], indent=2))
    for r in out:
        print(f"H={r['H']:3d} w={r['width']} candidates={r['candidate_lenses']:6d} "
              f"triples={r['triples']:6d} cover={r['cover_lenses']:3d} "
              f"complete={r['fully_covered']} has(2,3,15)={r['contains_2_3_15']} "
              f"cpu={r['cpu_seconds']}s")
    print("\nH=16 cover, the shells a doubling barrel would use:")
    for s in out[-1]["cover"]:
        print("   ", s)
    with open(os.path.join(HERE, "wren_repair_lens_results.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)


if __name__ == "__main__":
    main()
