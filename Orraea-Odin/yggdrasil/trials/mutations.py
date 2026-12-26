#!/usr/bin/env python3
"""Breaks one thing at a time in a copy of the library. The unit tests or the gates must notice every time, and the
unchanged copy must pass.

usage: mutations.py WORKFOLDER"""
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PKG = Path(__file__).resolve().parents[1]
FLAGS = ["-vet-nil-deref", "-vet-uninitialized"]

# file, old text, new text
MUTATIONS = {
    "depth: width not applied": ("radicle", "return min(int(bits.count_trailing_zeros(a ~ b)), w)", "return int(bits.count_trailing_zeros(a ~ b))"),
    "ball join ignores where the prefixes part": ("radicle", "min(a.k, b.k, depth_bin(a.prefix, b.prefix, 64))", "min(a.k, b.k)"),
    "radix: digits need not fill the width": ("radicle", " || u64(w) & low_mask(log2_b) != 0", ""),
    "variable digits: boundary one bit late": ("radicle", "u64(1) << uint(br.width - 1)", "u64(1) << uint(br.width)"),
    "ball slice: upper end exclusive": ("seek", "return bisect_left(rev, first), bisect_right(rev, first | low_mask(w - kk))", "return bisect_left(rev, first), bisect_left(rev, first | low_mask(w - kk))"),
    "nearest: only the right neighbour": ("seek", "d > depth || at == len(rev)", "at == len(rev)"),
    "nearest: ties to the left missed": ("seek", "lo = from + bisect_left(rev[from:lo], first)", "lo = at"),
    "nearest: ties to the right missed": ("seek", "hi += bisect_right(rev[hi:min(hi + step - 1, len(rev))], last)", "_ = last"),
    "fast inverse: one squaring short": ("morph", "for i in uint(0)..<6 { x ~=", "for i in uint(0)..<5 { x ~="),
    "clock: | 5 becomes | 1": ("morph", "((x * x) | 5)", "((x * x) | 1)"),
    "square root: one step short": ("morph", "for _ in 0..<6 { y -=", "for _ in 0..<5 { y -="),
    "square root: top bit kept": ("morph", "return (a * y) & low_mask(63), true", "return a * y, true"),
    "reciprocal: even input accepted": ("morph", "	if m & 1 == 0 { return 0, false }\n	x = 1", "	x = 1"),
    "split: 64-bit arithmetic": ("genesis", "dot += i128(s.w[j]) * i128(x) }\n		right := scale * dot > limit", "dot += i128(s.w[j]) * i128(x) }\n		right := i64(scale * dot) > i64(limit)"),
    "split: ties go right": ("genesis", "right := scale * dot > limit", "right := scale * dot >= limit"),
    "split: only one round of 2-means": ("genesis", "for round in 0..<4 {", "for round in 0..<2 {"),
    "radius rounded down": ("genesis", "t.nodes[id].radius = isqrt_ceil(far)", "t.nodes[id].radius = isqrt_floor(far) - 1"),
    "ball bound: distance rounded up": ("genesis", "gap := max(isqrt_floor(dist_sq(q, centre)) - radius, 0)", "gap := max(isqrt_ceil(dist_sq(q, centre)) + 1 - radius, 0)"),
    "box bound: twice what it is": ("genesis", "	return max(box_bound(q, lo, hi),", "	return max(2 * box_bound(q, lo, hi),"),
    "search: stops on an equal bound": ("zoom", "if r.count == len(best) && top.bound > best[0].dist_sq {", "if r.count == len(best) && top.bound >= best[0].dist_sq {"),
    "search: shallow nodes first": ("zoom", "return a.depth > b.depth", "return a.depth < b.depth"),
    "search: ties by larger number": ("zoom", "a.dist_sq == b.dist_sq && a.id > b.id", "a.dist_sq == b.dist_sq && a.id < b.id"),
    "rent: never gives up": ("zoom", "f.queries >= RENT_WARMUP && f.balance < 0", "f.queries < 0"),
    "rent: old credit is kept": ("zoom", "min(f.balance + flat - cost, flat)", "f.balance + flat - cost"),
    "witness: closure passes as direct": ("grove", "	w = {.CLOSURE, int(worst)", "	w = {.DIRECT, int(worst)"),
    "witness: observed depth replaced by the closure": ("grove", "seen { w.rel, w.depth = .DIRECT, d }", "seen { w.rel, w.depth = .DIRECT, w.closure + 0 * d }"),
    "spanning tree: shallowest first": ("grove", "if a.depth != b.depth { return a.depth > b.depth }\n		if a.u", "if a.depth != b.depth { return a.depth < b.depth }\n		if a.u"),
    "code table: three root flips called unsafe": ("aegis", "(0x80 if rm_weight[s] > 3 else 0)", "(0x80 if rm_weight[s] > 2 else 0)"),
    "code table: any of the likely repairs": ("aegis", "if cost < best {", "if best == max(int) {"),
    "root code: one row wrong": ("aegis", "spread(m >> 3, 0xF0F0)", "spread(m >> 3, 0xF0F8)"),
    "middle code: one parity wrong": ("aegis", "spread(m >> 6, 0xE8)", "spread(m >> 6, 0xE9)"),
    "leaf copies: two of three not needed": ("aegis", "(a & b) | (b & c) | (a & c)", "(a & b) | c"),
    "haar: rounds the other way back": ("spectral", "s -= d >> 1", "s -= (d + 1) >> 1"),
    "haar depth: one off": ("spectral", "return bit_len(u64(i)) }", "return bit_len(u64(i)) - 1 }"),
    "chorus: kernel not differenced": ("spectral", "gain := kappa[k] - kappa[k - 1]", "gain := kappa[k]"),
    "summary: an ancestor is skipped": ("graft", "for d := k - 1; d >= 0; d -= 1 {", "for d := k - 1; d >= 1; d -= 1 {"),
    "graft: epoch stays": ("graft", "	t.epoch += 1\n", ""),
    "graft: only one side refreshed": ("graft", "	refresh_above(t, k, q)\n", ""),
    "stale handle accepted": ("graft", "if h.epoch != t.epoch {", "if h.epoch > t.epoch {"),
    "chain: work counters left out": ("types", "[7]int{0, 1, 2, 4, 5, 6, 7}", "[7]int{0, 1, 2, 4, 4, 6, 7}"),
    "no change (control)": None,
}


def run(*args, cwd):
    return subprocess.run([str(a) for a in args], capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=cwd)


def go(job):
    i, (name, change) = job
    root = Path(sys.argv[1]) / f"m{i}"
    shutil.rmtree(root, ignore_errors=True)
    for part in ("src", "gates"):
        shutil.copytree(PKG / part, root / part)
    if change:
        path = root / "src" / f"{change[0]}.odin"
        text = path.read_text(encoding="utf-8")
        if text.count(change[1]) != 1:
            sys.exit(f"{name}: text found {text.count(change[1])} times")
        path.write_text(text.replace(change[1], change[2]), encoding="utf-8", newline="\n")
    caught = []
    for part in ("gates", "src"):  # the gates catch most, so the unit tests are only needed for the rest
        r = run("odin", "test", root / part, "-o:minimal", *FLAGS, f"-out:{root / part}.exe", cwd=root)
        text = r.stdout + r.stderr
        if "Finished" not in text and "Starting test runner" not in text:
            sys.exit(f"{name}: did not build\n{text[:800]}")
        if r.returncode != 0:
            caught.append(part)
            break
    shutil.rmtree(root, ignore_errors=True)
    return name, caught


if __name__ == "__main__":
    with ThreadPoolExecutor(3) as pool:  # a compiler needs about 1 GB
        results = list(pool.map(go, enumerate(MUTATIONS.items())))
    survived = [n for n, c in results if not c and MUTATIONS[n]]
    control = next(c for n, c in results if not MUTATIONS[n])
    for name, caught in results:
        print(f"{'caught by ' + caught[0] if caught else 'NOT CAUGHT' if MUTATIONS[name] else 'passes':16} {name}")
    print(f"YGGDRASIL_MUTATIONS tried={len(results) - 1} caught={len(results) - 1 - len(survived)} control_passes={not control}")
    sys.exit(1 if survived or control else 0)
