"""Breaks one line at a time and expects the unit tests or the Python replay to notice.

usage: planted_faults.py package workfolder out.json
"""
import json
import pathlib
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

CELL, MACHINE, STUDY = "src/cell.odin", "src/machine.odin", "src/study.odin"
FAULTS = [
    (CELL, "start := 16 - uint(n / 2 + 1)", "start := 15 - uint(n / 2 + 1)", "program votes need one more"),
    (CELL, "~(128 * ONES + p.known - 2 * c)", "~(127 * ONES + p.known - 2 * c)", "a tie counts as yes (a real mistake made here)"),
    (CELL, "held, known := held, held >> 6 & ONES", "held, known := held, u64(ONES)", "what is not known counts as known"),
    (CELL, "	held |= (127 * ONES + p.known) >> 1 & (KNOWN * ONES)\n", "	held |= KNOWN * ONES\n", "a cell claims to know what nobody told it"),
    (CELL, "short := u64(128 - need) * ONES", "short := u64(129 - need) * ONES", "one vote too few is enough"),
    (CELL, "(value & 15 | (before >> 4 & 3) << 4)", "(value & 15 | (value >> 4 & 3) << 4)", "the token comes from the cell itself"),
    (CELL, "whole := m * symbol + token - 1", "whole := m * symbol + token", "one too many is carried"),
    (CELL, "now[max(x - 1, 0)]", "now[x - 1 if x > 0 else len(now) - 1]", "the line is closed to a ring"),
    (MACHINE, "last := max(place - 1, 0)", "last := place - 1 if place > 0 else m.places - 1", "the first place is wired to the last"),
    (MACHINE, "tally_add(&programs, load_cell(a))", "tally_add(&programs, load_cell(&m.cells[place * m.area + cell]))", "programs do not heal"),
    (MACHINE, "note(&after, i, ask(m, next_place, j, &told))", "note(&after, i, ask(m, place, j, &told))", "nobody waits for the place after"),
    (MACHINE, "if d >= -FAR do ahead = min(ahead, d)", "ahead = min(ahead, d)", "cells wait for the hopelessly late (a real mistake made here)"),
    (MACHINE, "if in_window > best do best, at = in_window, k", "if int(a.count[k]) > best do best, at = int(a.count[k]), k", "the loudest single step wins (a real mistake made here)"),
    (MACHINE, "		if mine & theirs & KNOWN == 0 do return // nobody can tell: it changes nothing rather than guess\n", "", "a cell guesses when nobody knows (a real mistake made here)"),
    (MACHINE, "back := intrinsics.count_trailing_zeros(solid) / 8", "back := u64(0)", "the few who know the newest step decide it (a real mistake made here)"),
    (MACHINE, "need := n / 2 + 1", "need := n / 2", "half is enough"),
    (MACHINE, "	if !bad do return c\n", "	if true do return c\n", "wires never lie"),
    (MACHINE, "if m.speed[i] == 0 do continue", "if m.speed[i] == 0 do m.speed[i] = 32", "the dead come back"),
    (MACHINE, "if m.speed[i] == 0 || hit(&m.rng, s.spoiled) do c", "if m.speed[i] == 0 do c", "the start is perfect"),
    (MACHINE, "for t, j in m.program do c.program[j] = ~t", "for t, j in m.program do c.program[j] = t", "liars keep a good program"),
    (MACHINE, "m.cells[i] = lie(m, x, m.cells[i].step)", "if x % 2 == 0 do m.cells[i] = lie(m, x, m.cells[i].step)", "a meteor hits every other sheet"),
    (MACHINE, "if hit(&m.rng, m.p) {\n		out = lie", "if hit(&m.rng, m.p / 2) {\n		out = lie", "updates fail half as often"),
    (MACHINE, "if u8(c.held) != KNOWN | true_value", "if u8(c.held) > KNOWN | true_value", "too small a value passes"),
    (STUDY, "if 2 * w >= m.area do most = false", "if 2 * w > 3 * m.area do most = false", "the judge always says right"),
    (STUDY, "poll_add(&p, ask(m, x, below(&m.rng, m.area), &told).held, 0)", "poll_add(&p, u64(KNOWN | true_value(m, x, len(m.history) - 1)), 0)", "the reader peeks at the truth"),
]
PKG, WORK, OUT = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])


def run(*args, limit=150):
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
    b = run("odin", "build", str(d / "cli"), "-o:speed", "-microarch:native", f"-out:{d / 'cli.exe'}")
    if b.returncode != 0:
        return what, "DID NOT COMPILE " + b.stderr[-300:]
    t = run("odin", "test", str(d / "tests"), "-o:speed", "-microarch:native", f"-out:{d / 'tests.exe'}", "-define:ODIN_TEST_THREADS=2", "-define:ODIN_TEST_FANCY=false")
    if t.returncode != 0:
        text = t.stdout + t.stderr
        return what, "unit tests" if "failed" in text or text == "TIMEOUT" else "DID NOT COMPILE " + text[-300:]
    (d / "out").mkdir()
    if run(str(d / "cli.exe"), str(d / "out"), "replay", "2").returncode != 0:
        return what, "own checks"
    p = run(sys.executable, "-I", str(PKG / "oracles/check_theseus_a002.py"), str(d / "out"), "2")
    return what, "Python replay" if "MISMATCHES=" in p.stdout and p.returncode != 0 else "MISSED"


with ThreadPoolExecutor(3) as pool:
    results = list(pool.map(plant, enumerate(FAULTS)))
caught = sum(by in ("unit tests", "own checks", "Python replay") for _, by in results)
for what, by in results:
    print(f"{by:14} {what}")
OUT.write_text(json.dumps({"planted": len(FAULTS), "caught": caught, "faults": [{"fault": w, "caught_by": b} for w, b in results]}, indent=1) + "\n", encoding="utf-8", newline="\n")
shutil.rmtree(WORK, ignore_errors=True)
print(f"PLANTED={len(FAULTS)} CAUGHT={caught}")
sys.exit(caught != len(FAULTS))
