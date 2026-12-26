"""Breaks one line at a time and expects the unit tests or the Python replay to notice.

usage: planted_faults.py package workfolder out.json
"""
import json
import pathlib
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HEALER, PHYSICS, RULE, MACHINE, SHORTCUT, STUDY = "rules/healer.rule", "src/physics.odin", "src/rule.odin", "src/machine.odin", "src/shortcut.odin", "src/study.odin"
FAULTS = [
    (PHYSICS, "if used == m.hands do continue", "if used == 8 do continue", "a cell has as many hands as it likes"),
    (PHYSICS, "r[a] = m.cells[at][w] if at == i else heard(m, at, int(w), key)", "r[a] = m.cells[at][w]", "nothing heard is ever a lie"),
    (PHYSICS, "case 1: place = max(place - 1, 0)", "case 1: place = place - 1 if place > 0 else m.places - 1", "the first place is wired to the last"),
    (PHYSICS, "self := &m.cells[i]\n", "copy_of := m.cells[i]\n	self := &copy_of\n", "a cell forgets what it writes into itself"),
    (PHYSICS, "code := u16(self[pc / 4] >>", "code := u16((m.dna[pc / 4] if pc < 4 * CODE else 0) >>", "a cell always runs the right rule, broken or not (the cheat this package removes)"),
    (PHYSICS, "r[a] = 1 if r[b] < r[c] else 0", "r[a] = 1 if r[b] <= r[c] else 0", "less means less or equal"),
    (RULE, "whole := m * symbol + token - 1", "whole := m * symbol + token", "one too many is carried"),
    (RULE, "EXTRA :: [2]int{1, 2}", "EXTRA :: [2]int{-1, -1}", "one neighbour votes twice (a real mistake made here)"),
    (HEALER, "set t 17", "set t 16", "half is enough"),
    (HEALER, "        put x j sick\n", "        put x j zero\n", "nobody mends anybody"),
    (HEALER, "        jz sheet keep ", "        jz zero keep ", "a cell keeps what it once heard about others"),
    (HEALER, "        jz t mark ", "        jz t slow ", "nobody suspects a cell whose rule is good but whose values are wrong (a real mistake made here)"),
    (HEALER, "        inc n 2\n        shr t x 6", "        inc n 3\n        shr t x 6", "a cell does not wait rightly for the place after"),
    (MACHINE, "if rule != HEALER do m.slow = true", "if rule == \"\" do m.slow = true", "the shortcut stands in for any rule (a real mistake made here)"),
    (MACHINE, "FIRST := [4]int{START, 1, 6, 7}", "FIRST := [4]int{START, 5, 6, 7}", "cells can compute from before the start (a real mistake made here)"),
    (MACHINE, "if m.speed[to] == 0 do return", "", "the dead can be mended"),
    (MACHINE, "c[w] = lie(m, to, w, c[w], key ~ u64(to)) if wire_fails(m, to, key) else x", "c[w] = x", "what is handed over always arrives"),
    (MACHINE, "case .Cancer: if w < RING do return m.enemy_dna[w]", "case .Cancer: if w < RING do return m.dna[w]", "cancers carry the good rule"),
    (MACHINE, "if w < RING do return ~m.dna[w]", "if w < RING do return m.dna[w]", "liars keep a good rule"),
    (MACHINE, "if m.speed[i] == 0 || hit(&m.rng, s.spoiled) do strike", "if m.speed[i] == 0 do strike", "the start is perfect"),
    (MACHINE, "	if hit(&m.rng, m.p) do strike(m, i)\n}", "	if hit(&m.rng, m.p / 2) do strike(m, i)\n}", "wakings end in damage half as often"),
    (MACHINE, "for w in 0 ..< RING do diff |= c[w] ~ m.dna[w]", "for w in 0 ..< CODE do diff |= c[w] ~ m.dna[w]", "damaged tables go unnoticed"),
    (SHORTCUT, "if odds > 15 do return false", "if odds > 20 do return false", "the shortcut trusts a minority"),
    (SHORTCUT, "else if w < BEFORE && s >> 6 == best >> 6 do sick", "else if s >> 6 == best >> 6 do sick", "the shortcut mends cells of other places"),
    (STUDY, "if 2 * w >= m.area do most = false", "if 2 * w > 3 * m.area do most = false", "the judge always says right"),
    (STUDY, "votes[heard(m, x * m.area + below(&m.rng, m.area), RING, next(&m.rng)) & 63] += 1", "votes[true_value(m, x, max(int))] += 1", "the reader peeks at the truth"),
]
PKG, WORK, OUT = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])


def run(*args, limit=600):
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=limit)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 1, "TIMEOUT", "")


def plant(job):
    k, (file, old, new, what) = job
    d = WORK / f"m{k}"
    shutil.rmtree(d, ignore_errors=True)
    for part in ("src", "cli", "tests", "rules"):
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
    p = run(sys.executable, "-I", str(PKG / "oracles/check_theseus_a003.py"), str(d / "out"), "2")
    return what, "NOT FINISHED" if p.stdout == "TIMEOUT" else "Python replay" if "MISMATCHES=" in p.stdout and p.returncode != 0 else "MISSED"


with ThreadPoolExecutor(3) as pool:
    results = list(pool.map(plant, enumerate(FAULTS)))
caught = sum(by in ("unit tests", "own checks", "Python replay") for _, by in results)
for what, by in results:
    print(f"{by:14} {what}")
OUT.write_text(json.dumps({"planted": len(FAULTS), "caught": caught, "faults": [{"fault": w, "caught_by": b} for w, b in results]}, indent=1) + "\n", encoding="utf-8", newline="\n")
shutil.rmtree(WORK, ignore_errors=True)
print(f"PLANTED={len(FAULTS)} CAUGHT={caught}")
sys.exit(caught != len(FAULTS))
