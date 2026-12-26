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
    ("src/grid.odin", "	return l ~ r ~ g\n", "	return l ~ r\n", "a row forgets its right neighbour"),
    ("src/grid.odin", "cell(&g, x, y + 1)}", "cell(&g, x, y - 1)}", "the stem points up"),
    ("src/grid.odin", "		for _ in 0 ..< h { r = step(r, w) }\n		img", "		for _ in 1 ..< h { r = step(r, w) }\n		img", "one row too few before closing"),
    ("src/measure.odin", "		out[count(&s, g.words)] += 1\n		i += 1\n		if i >= hi { break }", "		i += 1\n		if i >= hi { break }\n		out[count(&s, g.words)] += 1", "the first sheet of each part is not weighed"),
    ("src/measure.odin", "			p.unknown[j] -= 1\n", "", "a regrown cell does not tell its laws"),
    ("src/measure.odin", "		if v { put(s, miss) } else { take(s, miss) }\n", "		put(s, miss)\n", "every regrown cell is lit"),
    ("src/measure.odin", "	return rank == g.k\n}", "	return rank + 1 >= g.k\n}", "one bit short is called enough"),
    ("src/measure.odin", "([3]int{4, 3, 2})", "([3]int{4, 4, 4})", "only the most suspect cells may doubt"),
    ("src/measure.odin", "		if n < best { best, value, clear = n, gray, true } else if n == best { clear = false }", "		if n < best { best, value, clear = n, gray, true }", "a tie is called clear"),
    ("src/measure.odin", "	for need(d + 1, k) <= n { d += 1 }", "	for need(d, k) <= n { d += 1 }", "the bound is one too high"),
    ("src/measure.odin", "				s.twins += 1\n", "", "laws of two are not counted"),
    ("src/measure.odin", "			if count(&rest, g.words) > 0 { left = rest }", "			left = rest", "shrinking keeps an empty loss"),
    ("src/measure.odin", "	if st.alone == 0 {\n		clear(&st.found)", "	if st.alone <= 1 {\n		clear(&st.found)", "one lonely law is overlooked"),
    ("src/rows.odin", " && one &~ rs.first == 0 {", " {", "closing forgets the forced cells"),
    ("src/rows.odin", "	free := a & b | b & c | a & c", "	free := a & b & c", "two lost above forces nothing"),
    ("src/rows.odin", "	for j in max(0, rs.m - base) ..= min(nf, room - base) {", "	for j in max(0, rs.m - base + 1) ..= min(nf, room - base) {", "rows as light as the first are skipped"),
    ("cli/curves.odin", "				r := sc.recoverable(&g, &lost[k])", "				r := true", "every loss is called knowable"),
    ("cli/main.odin", "	c.smallest, c.smallest_decided, c.row_looked = min(size, c.d), decided, row_looked", "	c.smallest, c.smallest_decided, c.row_looked = c.d, decided, row_looked", "the smallest stuck loss is reported as the distance"),
]


def run(*c, limit=600):
    return subprocess.run(c, capture_output=True, text=True, timeout=limit)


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
        if run(str(d / f"m{k}.exe"), str(d / "out"), "quick", limit=300).returncode:  # a sound one takes about 25 seconds
            return what, "own checks"
    except subprocess.TimeoutExpired:
        return what, "own checks (no end)"
    if run("odin", "test", str(d / "tests"), "-define:ODIN_TEST_THREADS=2", f"-out:{d / f't{k}.exe'}").returncode:
        return what, "unit tests"
    if run(sys.executable, "-I", "-B", str(PKG / "oracles/check_scale.py"), str(d / "out"), "2").returncode:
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
