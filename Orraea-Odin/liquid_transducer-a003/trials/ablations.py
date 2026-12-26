#!/usr/bin/env python3
"""Takes out one part of lst-a003 at a time and runs the tests. Every ablation must fail a test, and the control must pass.

usage: ablations.py WORKFOLDER"""
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PKG = Path(__file__).resolve().parents[1]
LAB = PKG.parent
FLAGS = [f"-collection:kitsune={LAB / 'kitsune-fst/src'}", f"-collection:lab={LAB}"]


def copy_with(root, changes):
    """A copy of this tile with some text replaced. It imports the other tiles from where they are."""
    shutil.rmtree(root, ignore_errors=True)
    for part in ("src", "controls", "experiment", "gates", "cold", "cli"):
        shutil.copytree(PKG / part, root / PKG.name / part)
    for file in (root / PKG.name).rglob("*.odin"):
        text = file.read_text(encoding="utf-8")
        file.write_text(re.sub(r'"(?:\.\./)+([\w-]+/src)"', lambda m: f'"lab:{m[1]}"', text), encoding="utf-8", newline="\n")
    path = root / PKG.name / "src/lst_viscosity.odin"
    text = path.read_text(encoding="utf-8")
    for old, new in changes:
        if text.count(old) != 1:
            sys.exit(f"found {text.count(old)} times: {old}")
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8", newline="\n")
    return root / PKG.name


ABLATIONS = {
    'ancestor not kept': [('kept = lst_keep_ancestor(c)', 'kept = true')],
    'every local change starts a new ancestor': [('if c.active_shelter != LST_NO_SLOT { return true }', '')],
    'no quarantine': [('\tc.quarantine = doubt\n', '')],
    'quarantine even when the whole rule is wrong': [('if chr.chr_pop64(doubt) >= LST_BROAD { doubt = 0 }', '')],
    'refreezes on one label': [('LST_REFREEZE :: 4', 'LST_REFREEZE :: 1')],
    'melts on one error': [('LST_SUSPECT  :: 4', 'LST_SUSPECT  :: 1')],
    'suspect feeds the normal rate': [('if quiet && trusted {', 'if quiet {')],
    'right labels do not clear suspicion': [('max(v - 1, 0)', 'v')],
    'never melts whole': [('LST_BROAD    :: 4', 'LST_BROAD    :: 65')],
    'any alarm melts whole': [('chr.chr_pop64(lst_in_doubt(c, 1)) < LST_BROAD', 'false')],
    'liquid address feeds the alarms': [('\tif c.known & bit == 0 { // a liquid', '\tif c.known & bit == 0 { lst_watch(c, wrong, true) // a liquid')],
    'restore forgets local changes': [('\t\t\tlut, known = r.active_lut64, r.crystal_known\n', '\t\t\t_ = r\n')],
    'no change (control)': [],
}


def go(job):
    i, (name, changes) = job
    root = Path(sys.argv[1]) / f"a{i}"
    tile = copy_with(root, changes)
    r = subprocess.run(["odin", "test", str(tile / "src"), *FLAGS, f"-out:{root / 't.exe'}"], capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=root)
    text = r.stdout + r.stderr
    if "Finished" not in text:
        sys.exit(f"{name}: did not build\n{text[:500]}")
    return name, len(set(re.findall(r"^ - \S+?\.(test_\w+)", text, re.M)))


with ThreadPoolExecutor(2) as pool:
    results = list(pool.map(go, enumerate(ABLATIONS.items())))
for name, failed in results:
    print(f"ABLATION {name}: {failed} tests fail")
bad = [name for name, failed in results if (failed == 0) != ("control" in name)]
print(f"ABLATIONS_CAUGHT={sum(f > 0 for _, f in results)} CONTROL_PASSES={'no change (control)' not in bad}")
sys.exit(1 if bad else 0)
