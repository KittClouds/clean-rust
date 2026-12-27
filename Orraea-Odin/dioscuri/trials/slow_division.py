"""How far off is the first guess of ophidian-articulus-v-a002's exact_floor_div_u64? It then goes to the right answer one by one.
Usage: python -I -B slow_division.py HOUSE. Reads the table from the source, so it speaks of the function as it is."""
import re, sys
from pathlib import Path
M = (1 << 64) - 1
text = (Path(sys.argv[1]) / "ophidian-articulus-v-a002/src/op2_types.odin").read_text(encoding="utf-8")
LUT = [int(v) for v in re.findall(r"\d+", re.search(r"RCP_LUT_Q16 := \[16\]u64\{(.*?)\}", text, re.S)[1])]
assert len(LUT) == 16
def guess(an, d):
    e = d.bit_length() - 1
    u = d << 16 - e if e <= 16 else d >> e - 16
    y = LUT[u >> 12 & 15]
    for _ in range(2): y = (y * (131072 - (u * y >> 16)) & M) >> 16
    return (an * y & M) >> 16 + e if an < 1 << 45 else ((an >> 16) * y & M) >> e
for bits in (20, 30, 40, 50, 62):
    an = 1 << bits
    print(f"2^{bits} / 3: {abs(an // 3 - guess(an, 3)):,} steps one by one")
# The sizes it is really given: small_rem_u32 divides a random 32-bit number by a period or a count of ticks.
import random
dice = random.Random(1)
for d in (3, 50, 100, 530, 1000, 4000):
    steps = [abs(an // d - guess(an, d)) for an in (dice.getrandbits(32) for _ in range(20000))]
    print(f"a random 32-bit number / {d}: {sum(steps) / len(steps):,.1f} steps on average, at most {max(steps):,}")
# At the very top the check (q + 1) * d <= an runs over the edge of 64 bits, so the walk goes past the right answer.
def walk(an, d, most):
    q = guess(an, d)
    n = 0
    while q > 0 and (q * d & M) > an and n < most: q -= 1; n += 1
    while ((q + 1) * d & M) <= an and n < most: q += 1; n += 1
    return q, n
for an, d in ((M, 1 << 63), (M, (1 << 63) + 1), (M - 1, 1 << 62), ((1 << 63) - 1, 1 << 62)):
    q, n = walk(an, d, 100000)
    print(f"{an} / {d}: {'does not stop within 100,000 steps' if n == 100000 else q}, right is {an // d}")
