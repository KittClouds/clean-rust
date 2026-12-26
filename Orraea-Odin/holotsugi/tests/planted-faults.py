"""Breaks one line at a time and expects the gates, the unit tests or the Python check to notice.

usage: planted-faults.py package workfolder out.json
"""
import json
import pathlib
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

FAULTS = [
    ("sheet", "bits.rotate_left8(row, 1) ~ ", "", "a row forgets its left neighbour"),
    ("sheet", "^ left(w)".replace("^", "~"), "", "a T without its left cell"),
    ("sheet", "rotate_left64(w, -8)", "rotate_left64(w, -16)", "the stem is too long"),
    ("sheet", "| w << 7 & 0x8080_8080_8080_8080", "", "the right edge is not joined"),
    ("sheet", "return s ~ sow(record)", "return s | sow(record)", "records cover instead of adding"),
    ("sheet", "broken(s) == 0\n", "true\n", "read never notices damage"),
    ("mend", "&~ (a & b | c & d | (a ~ b) & (c ~ d))", "", "Ts with three lost cells are believed"),
    ("mend", "| above(t)", "| below(t)", "a cell asks the wrong T"),
    ("mend", "u64(s) &~ u64(lost), u64(lost)", "u64(s), u64(lost)", "lost cells keep their rubbish"),
    ("mend", "gone &~= of_my_ts(knows)", "gone &~= knows", "only the middle counts as found"),
    ("mend", "beats += 1", "beats += 2", "beats counted twice"),
    ("mend", "ab & cd | ab & (c ~ d) | cd & (a ~ b)", "ab & cd | ab & (c ~ d)", "three broken Ts missed half the time"),
    ("mend", "Cells(ab | cd | odd)", "Cells(ab | cd)", "two broken Ts missed at times"),
    ("mend", "gone == 0 && broken(w) == 0 { return w, true }", "gone == 0 { return w, true }", "an unsound sheet is called mended"),
    ("mend", "return s, false\n", "return s, true\n", "failure is called success"),
    ("mend", "&~ u64(lost)))", "))", "lost cells are counted as wrong"),
    ("mend", "else if n == wrong { clear = false }", "", "a tie is called clear"),
    ("mend", "for v in 0..<256", "for v in 0..<255", "one byte is never recognised"),
    ("eight", "clear &= ok", "clear = ok", "only the last of eight sheets counts"),
    ("eight", "regrow(s, lost)", "regrow(s, lost & 0xFFFF_FFFF)", "half of the lost cells not looked at"),
]


def run(*c, limit=60):
    return subprocess.run(c, capture_output=True, text=True, timeout=limit)


def one(job):
    start = time.time()
    what, by = plant(job)
    print(f"{by:16} {time.time() - start:5.1f} s  {what}", flush=True)
    return what, by


def plant(job):
    k, (file, old, new, what) = job
    d = WORK / f"m{k}"
    shutil.rmtree(d, ignore_errors=True)
    for part in ("src", "cli", "tests"):
        shutil.copytree(PKG / part, d / part)
    f = d / "src" / f"{file}.odin"
    s = f.read_text(encoding="utf-8")
    if s.count(old) != 1:
        return what, "NOT PLANTED"
    f.write_text(s.replace(old, new), encoding="utf-8", newline="\n")
    b = run("odin", "build", str(d / "cli"), "-o:speed", "-microarch:native", f"-out:{d / f'm{k}.exe'}")
    if b.returncode:
        return what, "DOES NOT COMPILE"
    try:
        if run(str(d / f"m{k}.exe"), str(d), limit=8).returncode:  # a sound one takes about a second
            return what, "gates"
    except subprocess.TimeoutExpired:
        return what, "gates (no end)"
    if run("odin", "test", str(d / "tests"), f"-out:{d / f't{k}.exe'}").returncode:
        return what, "unit tests"
    if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_holotsugi.py"), str(d / "run.json"), str(d / "o.json")).returncode:
        return what, "Python check"
    return what, "MISSED"


PKG, WORK = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
WORK.mkdir(parents=True, exist_ok=True)
with ThreadPoolExecutor(2) as pool:
    res = list(pool.map(one, enumerate(FAULTS)))
shutil.rmtree(WORK, ignore_errors=True)
caught = sum(by in ("gates", "gates (no end)", "unit tests", "Python check") for _, by in res)
json.dump({"planted": len(res), "caught": caught, "by": dict(res)}, open(sys.argv[3], "w", encoding="utf-8", newline="\n"), indent=1)
print("PLANTED", len(res), "CAUGHT", caught)
sys.exit(caught != len(res))
