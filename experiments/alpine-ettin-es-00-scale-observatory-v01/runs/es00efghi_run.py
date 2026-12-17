"""ES-00E (planning horizon), ES-00F (components), ES-00G (coupling), ES-00H (inventory), ES-00I (constructive) ladders."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402
from es00.ladder import run_ladder  # noqa: E402
from es00.ledger import journal  # noqa: E402


def save(name, obj):
    (paths.RAW / f"{name}.json").write_text(json.dumps(obj, default=str), encoding="utf-8")


def horizon():
    out = []
    for A in (4, 8, 16):
        hs = [h for h in (1, 2, 3, 4, 8, 16) if h <= A]
        for pl in ("P0", "P3", "P1", "P4", "P5", "P2"):
            out.append(run_ladder(f"E:A{A}:{pl}", hs, "es00.cells_plan", "plan",
                                  lambda h, pl=pl, A=A: dict(planner=pl, M=8, A=A, h=h, instances=5, block=630000),
                                  deadline_s=120.0))
    save("E_horizon", out)
    return out


def components():
    out = []
    ms = [2, 4, 8, 16, 32, 64]
    for meth in ("local_C0", "joint_C0"):
        out.append(run_ladder(f"F:C0:{meth}", ms, "es00.cells_comp", "comp",
                              lambda m, meth=meth: dict(method=meth, m=m, B=1, objective="add", block=640000), deadline_s=120.0))
    for obj in ("add", "mult"):
        for meth in ("frontier_shared", "factored_shared", "joint_shared", "lagrangian_shared"):
            if obj == "mult" and meth == "lagrangian_shared":
                continue  # the admitted Lagrangian relaxation is for the additive (C1) objective only
            for B in (2, 3):
                out.append(run_ladder(f"F:{'C1' if obj == 'add' else 'C1xC2'}:{meth}:B{B}", ms, "es00.cells_comp", "comp",
                                      lambda m, meth=meth, B=B, obj=obj: dict(method=meth, m=m, B=B, objective=obj, block=640000),
                                      deadline_s=120.0))
    save("F_components", out)
    return out


def coupling():
    out = []
    for kind in ("independent", "pairs", "chain", "star", "cycle", "dense"):
        out.append(run_ladder(f"G:{kind}", [2, 3, 4, 5, 6, 8], "es00.cells_coup", "coupling",
                              lambda m, kind=kind: dict(kind=kind, m=m, B=2), deadline_s=120.0))
    save("G_coupling", out)
    return out


def inventory():
    out = [run_ladder("H:inventory", [16, 64, 256, 1024, 4096, 16384], "es00.cells_inv", "inventory",
                      lambda R: dict(R=R, Q=2000, restore_sample=64, serialise=R <= 4096, block=660000), deadline_s=600.0)]
    save("H_inventory", out)
    return out


def constructive():
    out = []
    out.append(run_ladder("I:literal_W1_W2", [0], "reconcile_w1_w2_literal", "main_dict", lambda _: {}, deadline_s=60.0)) \
        if False else None
    for axis, pts, mk in (
            ("components", [1, 2, 3, 4, 5, 6, 8], lambda v: dict(m=v, d=2, k=2, B=4, enumerate_check=v <= 1)),  # attempt 3: m=2 enumeration timed out at 120 s in attempt 2 (recorded)
            ("depth", [1, 2, 4, 8, 16, 32], lambda v: dict(m=2, d=v, k=2, B=6, enumerate_check=False)),
            ("actions", [1, 2, 4, 8, 16], lambda v: dict(m=2, d=4, k=v, B=5, enumerate_check=False)),
            ("budget", [1, 2, 4, 8, 16, 32], lambda v: dict(m=3, d=3, k=2, B=v, enumerate_check=v <= 3))):
        out.append(run_ladder(f"I:{axis}", pts, "es00.cells_cons", "constructive", mk, deadline_s=120.0))
    out = [o for o in out if o]
    save("I_constructive", out)
    return out


def main():
    which = sys.argv[1:] or ["E", "F", "G", "H", "I"]
    fns = {"E": horizon, "F": components, "G": coupling, "H": inventory, "I": constructive}
    for w in which:
        journal(f"ES-00{w}", "started")
        res = fns[w]()
        stops = [(r["ladder"], r["first_stop"]["point"], r["first_stop"]["outcome"]) for r in res if r["first_stop"]]
        journal(f"ES-00{w}", "done", f"ladders {len(res)}; stops {stops}")


if __name__ == "__main__":
    main()
