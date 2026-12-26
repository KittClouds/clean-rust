"""Breaks one line at a time and expects the program's own checks, the unit tests or the Python check to notice.

usage: planted_faults.py package workfolder out.json
"""
import json
import pathlib
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

FAULTS = [
    ("src/sheet.odin", "	return l ~ r ~ g\n", "	return l ~ r\n", "a row forgets its right neighbour"),
    ("src/sheet.odin", "		s_w, s_h = 2 * s_w % w, 2 * s_h % h", "		s_w, s_h = 3 * s_w % w, 3 * s_h % h", "the strides grow by three"),
    ("src/sheet.odin", "i32(x + w * ((y + sh.v) %% h))", "i32(x + w * ((y - sh.v) %% h))", "the stem points up"),
    ("src/sheet.odin", "if times % 2 == 1 && first", "if times >= 1 && first", "cells that meet twice are kept"),
    ("src/sheet.odin", "most = max(most, min(dx, w - dx), min(dy, h - dy))", "most = max(most, dx, min(dy, h - dy))", "the reach forgets the edge"),
    ("src/laws.odin", "			p.unknown[j] -= 1\n", "", "a regrown cell does not tell its laws"),
    ("src/laws.odin", "		if v { put(s, miss) } else { take(s, miss) }", "		put(s, miss)", "every regrown cell is lit"),
    ("src/laws.odin", "	return rank == g.k\n", "	return rank + 1 >= g.k\n", "one bit short is called enough"),
    ("src/laws.odin", "if n > 0 && n < out.lightest", "if n < out.lightest", "the empty sheet is the lightest"),
    ("src/laws.odin", "		if n == 1 { return false }", "		if n == 2 { return false }", "stuck means no law misses two"),
    ("src/laws.odin", " else if n == best { clear = false }", "", "a tie is called clear"),
    ("src/laws.odin", "	for need(d + 1, k) <= n { d += 1 }", "	for need(d, k) <= n { d += 1 }", "the bound is one too high"),
    ("src/rows.odin", "	one := (a ~ b ~ c) &~ (a & b & c)", "	one := a ~ b ~ c", "three lost above count as one"),
    ("src/rows.odin", "		if below_row &~ may != 0 || must &~ below_row != 0 { return false }", "		if must &~ below_row != 0 { return false }", "the bottom edge forgets what may not be lost"),
    ("src/rows.odin", "	for j in max(0, rs.m - base) ..= min(nf, room - base) {", "	for j in max(0, rs.m - base) + 1 ..= min(nf, room - base) {", "rows as light as the first are skipped"),
    ("src/flip.odin", "			hit := 2 * int(f.votes[c]) > deg if turned else f.votes[c] == most", "			hit := 2 * int(f.votes[c]) >= deg if turned else f.votes[c] == most", "half the laws are a majority"),
    ("src/flip.odin", "			hit := 2 * int(f.votes[c]) > deg if turned else f.votes[c] == most", "			hit := 2 * int(f.votes[c]) > deg if turned else false", "nobody turns without a majority"),
    ("src/flip.odin", "	cells[0] = 1\n", "	cells[0] = 1\n	cells[1] = 1\n", "two seeds"),
    ("src/spans.odin", "	g := (r >> n | r << (uint(w) - n)) & m", "	g := r & m", "the wide bar forgets its right end"),
    ("src/rows.odin", "		case: hi = mid // proves nothing; lo stays\n", "		case: lo = mid\n", "an undecided probe counts as none"),
]


def run(*args, limit=900):
    return subprocess.run(args, capture_output=True, text=True, timeout=limit)


def one(job):
    start = time.time()
    what, by = plant(job)
    print(f"{by:18} {time.time() - start:5.1f} s  {what}", flush=True)
    return what, by


def plant(job):
    k, (file, old, new, what) = job
    d = WORK / f"m{k}"
    shutil.rmtree(d, ignore_errors=True)
    for part in ("src", "cli", "tests"):
        shutil.copytree(PKG / part, d / part)
    f = d / file
    s = f.read_text(encoding="utf-8")
    if s.count(old) != 1:
        return what, "NOT PLANTED"
    f.write_text(s.replace(old, new), encoding="utf-8", newline="\n")
    b = run("odin", "build", str(d / "cli"), "-o:speed", "-microarch:native", f"-out:{d / f'm{k}.exe'}")
    if b.returncode:
        return what, "DOES NOT COMPILE"
    try:
        if run(str(d / f"m{k}.exe"), str(d / "out"), "quick", limit=300).returncode:  # a sound one takes about 30 seconds
            return what, "own checks"
    except subprocess.TimeoutExpired:
        return what, "own checks (no end)"
    try:
        if run("odin", "test", str(d / "tests"), "-define:ODIN_TEST_THREADS=2", f"-out:{d / f't{k}.exe'}", limit=300).returncode:
            return what, "unit tests"
    except subprocess.TimeoutExpired:
        return what, "unit tests (no end)"
    if run(sys.executable, "-I", "-B", str(PKG / "oracles/check_dyadic.py"), str(d / "out"), "2").returncode:
        return what, "Python check"
    return what, "MISSED"


if __name__ == "__main__":
    PKG, WORK = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    WORK.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(3) as pool:
        res = list(pool.map(one, enumerate(FAULTS)))
    shutil.rmtree(WORK, ignore_errors=True)
    caught = sum(by.startswith(("own checks", "unit tests", "Python check")) for _, by in res)
    json.dump({"planted": len(res), "caught": caught, "by": dict(res)}, open(sys.argv[3], "w", encoding="utf-8", newline="\n"), indent=1)
    print(f"PLANTED {len(res)} CAUGHT {caught}")
    sys.exit(0 if caught == len(res) else 1)
