"""Writes the random inputs of the inherited Pass II script, in the order the script draws them, as one signed byte each:
A1 (128 x 128), x1 (128), the 4 x 4 blocks of the 8 x 8 king's-graph operator (block u: itself, then its neighbours by
row and column), x3 (256), sixteen 128-long items. Usage: python -I -B make_pass2_fixture.py OUT"""
import random, struct, sys

rng = random.Random(20261223)
out = [rng.randint(-8, 8) for _ in range(128 * 128)]
out += [rng.choice((-4, -2, 2, 4)) for _ in range(128)]
for u in range(64):
    r, c = divmod(u, 8)
    near = [1 for dr in (-1, 0, 1) for dc in (-1, 0, 1) if (dr or dc) and 0 <= r + dr < 8 and 0 <= c + dc < 8]
    out += [rng.randint(-6, 6) for _ in range(16 * (1 + len(near)))]
out += [rng.randint(-5, 5) for _ in range(256)]
out += [rng.choice((-1, 1)) for _ in range(16 * 128)]
open(sys.argv[1], "wb").write(struct.pack(f"{len(out)}b", *out))
