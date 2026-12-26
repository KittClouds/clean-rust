"""Breaks one line at a time and expects the program's own checks, the unit tests or the Python check to notice.

usage: planted_faults.py package workfolder out.json
"""
import json
import pathlib
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

SHEAF, HARM, SHADOW, ERODE, STUDY, CLI = "src/sheaf.odin", "src/harm.odin", "src/shadow.odin", "src/erode.odin", "src/study.odin", "cli/main.odin"
FAULTS = [
    (SHEAF, "start := 16 - uint((v.n + 1) / 2)", "start := 15 - uint((v.n + 1) / 2)", "one lit cell more is needed"),
    (SHEAF, "{h - down, h, down - h}", "{h - down, h, 0}", "the bottom rows do not wrap round"),
    (SHEAF, "				up := (r >> right | r << left) & mask\n", "				up := r >> right & mask\n", "the last rows do not wrap round at the right"),
    (SHEAF, "| intrinsics.simd_shl(r, (#simd[4]u64)(u64(left)))", "", "rows four at a time do not wrap round at the right"),
    (SHEAF, "v.ask[v.n] = {x - (side - 1) / 2, y - (side - 1) / 2}", "v.ask[v.n] = {x - (side - 1) / 2, x - (side - 1) / 2}", "the pattern is read askew"),
    (SHEAF, "				carry = at_least_five(s.voted[b],", "				carry = at_least_five(s.cells[b],", "the carry is not voted on"),
    (SHEAF, "return d3 | d2 & (d1 | d0) }", "return d3 | d2 & d1 }", "five counts as less than five"),
    (SHEAF, "(c | r) &~ (l & c & r)", "(c | r) &~ (l & c)", "rule 110 becomes another rule"),
    (SHEAF, "if 2 * n > s.w * s.h do v |=", "if 4 * n > s.w * s.h do v |=", "the reader needs only a quarter"),
    (HARM, "if out == 0 && p >> i & 1 == 0 do continue", "if p >> i & 1 == 0 do continue", "failures come too often"),
    (HARM, "		case .Liar: new = 0 if truth[x] >> uint(b) & 1 == 1 else ~u64(0)\n", "		case .Liar: new = ~u64(0) if truth[x] >> uint(b) & 1 == 1 else 0\n", "the liar tells the truth"),
    (HARM, "		case .Liar: new = 0 if truth[x] >> uint(b) & 1 == 1 else ~u64(0)\n", "		case .Liar: new = next(r)\n", "the liars do not agree"),
    (HARM, "		c^ = c^ &~ hit | new & hit\n", "		c^ = c^ | new & hit\n", "a failure can only light a cell"),
    (SHADOW, "		if s.uses > 1 do v |= s.voted[(x + n - 1) % n * s.h + y]\n", "", "the shadow forgets the place before"),
    (SHADOW, "for &c in s.wrong do c |= chance(r, p) & s.mask", "for &c in s.wrong do c |= chance(r, p / 2) & s.mask", "the shadow gets half the failures"),
    (ERODE, "max(left, right) + max(ahead, behind) >= need", "max(left, right) + max(ahead, behind) > need", "a majority must be one larger to miss a point"),
    (ERODE, "	for i in 0 ..< v.n do if in_every_hull", "	for i in 0 ..< 1 do if in_every_hull", "only the first cell asked is tried"),
    (ERODE, "			if g & 4 != 0 do x, y = y, x\n", "", "turned shapes count twice"),
    (STUDY, "2 * shadow_worst(&s) > side * side do return t", "4 * shadow_worst(&s) > 3 * side * side do return 0", "a dead sheaf is called alive"),
    (STUDY, "if seen[x] != truth[x] do o.right = false", "if seen[x] > truth[x] do o.right = false", "too small a digit passes"),
    (STUDY, "		truth, other = other, truth\n		harm(", "		harm(", "the truth stands still"),
    (STUDY, "for x in 0 ..< c.places do for y in 0 ..< c.hole {", "for x in 0 ..< 1 do for y in 0 ..< c.hole / 2 {", "only half a hole is struck"),
    (STUDY, "	return lo * 5 if lo >= 0 else -1\n", "	return hi * 5 + 100\n", "the healing limit is one percent too kind"),
    (STUDY, "		if same do return t\n", "		if same || t > 200 do return t\n", "after 200 ticks a hole counts as healed"),
    (CLI, "		th.shadow_vote(&d)\n		th.shadow_compute(&d)\n", "		th.shadow_vote(&d)\n", "the shadow does not compute"),
]
PKG, WORK, OUT = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])


def run(*args, limit=240):
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=limit)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 1, "TIMEOUT", "")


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
    try:
        # quickest first; one that notices is enough
        t = run("odin", "test", str(d / "tests"), "-o:speed", "-microarch:native", f"-out:{d / f't{k}.exe'}", "-define:ODIN_TEST_THREADS=2")
        if t.returncode:
            return what, "unit tests" if "Finished" in t.stdout + t.stderr or t.stdout == "TIMEOUT" else "DOES NOT BUILD"
        if run("odin", "build", str(d / "cli"), "-o:speed", "-microarch:native", f"-out:{d / f'm{k}.exe'}").returncode:
            return what, "DOES NOT BUILD"
        (d / "out").mkdir()
        if run(str(d / f"m{k}.exe"), str(d / "out"), "quick", "5").returncode:
            return what, "own checks"
        if run(sys.executable, "-I", str(PKG / "oracles/check_theseus.py"), str(d / "out"), "2").returncode:
            return what, "Python check"
        return what, "MISSED"
    finally:
        shutil.rmtree(d, ignore_errors=True)


if __name__ == "__main__":
    WORK.mkdir(parents=True, exist_ok=True)
    found = {}
    with ThreadPoolExecutor(4) as pool:
        for what, by in pool.map(plant, enumerate(FAULTS)):
            print(f"{by:28} {what}", flush=True)
            found[what] = by
    caught = sum(by not in ("MISSED", "NOT PLANTED", "DOES NOT BUILD") for by in found.values())
    OUT.write_text(json.dumps({"planted": len(FAULTS), "caught": caught, "by": found}, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"PLANTED {len(FAULTS)} CAUGHT {caught}")
    sys.exit(caught != len(FAULTS))
