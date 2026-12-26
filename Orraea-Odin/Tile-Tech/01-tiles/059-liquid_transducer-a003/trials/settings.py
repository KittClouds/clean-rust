#!/usr/bin/env python3
"""The comparison behind the settings: other evidence rules and limits, on development streams only.

usage: settings.py WORKFOLDER OUT.md"""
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


sys.path.insert(0, str(PKG / "oracles"))
from verify_lst import COLUMNS, SCENARIOS  # noqa: E402

FROM, COUNT = 10001, 200
DOWN = "max(v - 1, 0)"
VARIANTS = {
    "as built": [],
    "right label clears 2": [(DOWN, "max(v - 2, 0)")],
    "right label clears all (4 in a row)": [(DOWN, "0")],
    "3 in a row": [(DOWN, "0"), ("LST_SUSPECT  :: 4", "LST_SUSPECT  :: 3")],
    "suspect at 3": [("LST_SUSPECT  :: 4", "LST_SUSPECT  :: 3")],
    "suspect at 5": [("LST_SUSPECT  :: 4", "LST_SUSPECT  :: 5")],
    "refreeze at 2": [("LST_REFREEZE :: 4", "LST_REFREEZE :: 2")],
    "refreeze at 3": [("LST_REFREEZE :: 4", "LST_REFREEZE :: 3")],
    "whole melt from 3 addresses": [("LST_BROAD    :: 4", "LST_BROAD    :: 3")],
    "whole melt from 5 addresses": [("LST_BROAD    :: 4", "LST_BROAD    :: 5")],
    "whole melt from 6 addresses": [("LST_BROAD    :: 4", "LST_BROAD    :: 6")],
    "quarantine from 1": [("LST_DOUBT    :: 2", "LST_DOUBT    :: 1")],
    "quarantine from 3": [("LST_DOUBT    :: 2", "LST_DOUBT    :: 3")],
    "narrow alarm clears the sums": [("c.fast, c.slow = min(c.fast, LST_FAST_ALARM - 1), min(c.slow, LST_SLOW_ALARM - 1)", "c.fast, c.slow = 0, 0")],
    "suspects count as normal errors": [("if quiet && trusted {", "if quiet {")],
}


def go(job):
    i, (name, changes) = job
    root = Path(sys.argv[1]) / f"v{i}"
    tile = copy_with(root, changes)
    exe = root / "lst.exe"
    subprocess.run(["odin", "build", str(tile / "cli"), "-o:speed", "-microarch:native", *FLAGS, f"-out:{exe}"], check=True, cwd=root)
    rows = {}
    for noise in (5, 10):
        subprocess.run([str(exe), "--out-dir", str(root), "--experiment", str(noise), str(FROM), str(COUNT)], check=True, stdout=subprocess.DEVNULL)
        for line in (root / f"streams_{noise}.csv").read_text().splitlines():
            v = [int(x) for x in line.split(",")]
            if v[3] == 5:
                rows.setdefault(SCENARIOS[v[0]], []).append(dict(zip(COLUMNS, v[4:])))
    every = [r for s, part in rows.items() if s != "LIFECYCLE" for r in part]

    def add(part, column):
        return sum(r[column] for r in part)

    one, still = rows["CHANGE_1"], rows["STATIONARY"]
    return [name, add(one, "learned"), f"{100 * add(one, 'changed_hits') / add(one, 'changed_asked'):.1f}", add(rows["CHANGE_4"], "learned"), add(rows["RARE"], "learned"), add(rows["MASKED"], "learned"),
            f"{100 * add(every, 'kept_hits') / add(every, 'kept_asked'):.2f}", add(still, "local_melts_false"), add(still, "global_melts"), add(every, "wakes_wrong"),
            add(every, "local_freezes") - add(every, "local_freezes_right"), f"{100 * add(rows['ABA'], 'back_hits') / (128 * COUNT):.1f}"]


if __name__ == "__main__":
    with ThreadPoolExecutor(3) as pool:
        table = list(pool.map(go, enumerate(VARIANTS.items())))
    head = ["variant", "1 of 16: learned", "changed %", "4 of 16: learned", "rare: learned", "masked: learned", "unchanged %", "stationary: false local melts",
            "stationary: whole melts", "wrong wakes", "wrong local freezes", "ABA: first 64 ticks back %"]
    lines = ["# lst-a003 · settings compared on development streams", "",
             f"Written by `trials/settings.py`. Seeds {FROM} to {FROM + COUNT - 1} at 5% and 10% wrong labels, so {2 * COUNT} streams per scenario. "
             "The held-out results use other seeds. *Unchanged %*, wrong wakes and wrong local freezes cover all scenarios except LIFECYCLE.", "",
             "| " + " | ".join(head) + " |", "|" + "---|" * len(head)] + ["| " + " | ".join(map(str, r)) + " |" for r in table]
    Path(sys.argv[2]).write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print("\n".join(lines[4:]))
