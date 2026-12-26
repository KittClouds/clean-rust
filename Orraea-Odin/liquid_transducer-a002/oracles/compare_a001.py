#!/usr/bin/env python3
"""lst-a001 and lst-a002 on the same streams, using each package's own oracle model of its cell.

usage: compare_a001.py [path of the lst-a001 oracle]
"""
import importlib.util
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
OLD = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parents[1] / "liquid_transducer/oracles/verify_lst.py"


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


new, old = load("a002", HERE / "verify_lst.py"), load("a001", OLD)


class OldCell(old.Cell):
    def tick(self, addr, want):
        self.ruled = self.rule[addr]
        return super().tick(addr, want)


MAKE = {"lst-a001": OldCell, "lst-a002": new.Cell}


def job(a):
    kind, name, seed = a
    if kind == "change":
        return new.change(seed, MAKE[name])
    return new.lifecycle(seed, noise=kind, make=MAKE[name])


if __name__ == "__main__":
    kinds = {5: range(2001, 2201), 10: range(2001, 2201), "change": range(3001, 3201)}
    jobs = [(k, n, s) for k in kinds for n in MAKE for s in kinds[k]]
    with ProcessPoolExecutor(8) as pool:
        got = dict(zip(jobs, pool.map(job, jobs, chunksize=20)))
    for k in kinds:
        for n in MAKE:
            r = [got[k, n, s] for s in kinds[k]]
            if k == "change":
                print(n, "one answer changed:", dict(zip(("learned", "asked", "right"), map(sum, zip(*r)))))
            else:
                keys = ("hits", "a_wakes", "glitch_melts", "mid_ramp_locks", "d_false_wakes", "false_melts", "crystals", "crystals_wrong", "return_hits")
                print(n, f"{k}% noise: all conditions", sum(map(new.conditions, r)), "A woke in", sum(s["a_wakes"] > 0 for s in r), {q: sum(s[q] for s in r) for q in keys})
