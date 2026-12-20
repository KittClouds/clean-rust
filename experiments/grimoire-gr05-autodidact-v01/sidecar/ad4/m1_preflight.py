"""AD-DF-04 M1 preflight gates (brief section 6, M1), exposed generators only.

For every generated Tier-2 chasm target (Family U: T_univ; Family C: T_cond) the gates are evaluated on the canonical
form (canon4.to_canonical; the raw term is never rewritten):
  G1  essential_atoms <= ambient_names           (ambient = the 12-name pool)
  G2  census7_savings == 0                       (census7 = census bootstrap at depth 7, normalised execution)
  G3  Local8_savings == 0                        (LocalSupport.improve on the whole target)
  G4  post-P Local8_unlock > 0                   (P applied at the root, then LocalSupport.improve on the result)
Family D3 (the 3-atom guard core) is reported for information only: it is not a Tier-2 chasm target.
Every census7 answer is also checked by truth table on all worlds (a savings claim is only meaningful if sound).

    python -B sidecar/ad4/m1_preflight.py <out.json> [n_per_family=300]
"""
import itertools
import json
import pathlib
import random
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import chasm4 as C  # noqa: E402
import run3  # noqa: E402
from canon4 import atoms, to_canonical  # noqa: E402
from learner3 import M3  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from pattern import Cost, matches2  # noqa: E402
from terms import STATES, size, substitute, truth  # noqa: E402

POOL = 12
SEED_M1 = 30261  # AD-DF-04 exposed calibration block 30000-30999 (see seed ledger)


def census7(sup):
    return Answerer(Learner4(M3["census"], sup).library(), sup, name="census7")


def sound_on_all_worlds(t, a):
    names = sorted(atoms(t) | atoms(a))
    width = max(names) + 1
    for combo in itertools.product(STATES, repeat=len(names)):
        w = [STATES[0]] * width
        for n, s in zip(names, combo):
            w[n] = s
        if truth(t, w) != truth(a, w):
            return False
    return True


def local8_savings(sup, t):
    out = sup.improve(t, Cost())
    return 0 if out is None else size(t) - size(out)


def apply_P_at_root(t):
    L, R = C.P_pattern()
    for env in matches2(L, t, {}):
        return substitute(R, env)
    return None


def gates(sup, census, raw):
    t, _inv = to_canonical(raw)
    written, _tr, _sig, ess = sup.analyse(t)
    g1 = len(ess) <= len(written) <= POOL
    a = census.answer(t)
    c7 = size(t) - size(a)
    g2 = c7 == 0
    s8 = local8_savings(sup, t)
    g3 = s8 == 0
    p = apply_P_at_root(t)
    unlock = None if p is None else local8_savings(sup, p)
    g4 = bool(unlock)
    return {"size": size(t), "essential": len(ess), "G1": g1,
            "census7_savings": c7, "census7_sound_all_worlds": sound_on_all_worlds(t, a), "G2": g2,
            "Local8_savings": s8, "G3": g3,
            "P_applies_at_root": p is not None, "P_result_size": None if p is None else size(p),
            "post_P_Local8_unlock": unlock or 0, "G4": g4}


def main(out, n):
    t0 = time.perf_counter()
    run3.configure(4)
    sup = run3.get_support()
    cen = census7(sup)
    rng = random.Random(SEED_M1)
    rows = {"U": [], "C": [], "D3": []}
    for _ in range(n):
        t, names = C.gen_family_U(rng, POOL)
        rows["U"].append({"names": names, **gates(sup, cen, t)})
        t, names = C.gen_family_C(rng, POOL)
        rows["C"].append({"names": names, **gates(sup, cen, t)})
        t, names = C.gen_family_C_D3(rng, POOL)
        rows["D3"].append({"names": names, **gates(sup, cen, t)})
    summary = {}
    for fam, rs in rows.items():
        k = len(rs)
        summary[fam] = {
            "n": k,
            "G1_pass": sum(r["G1"] for r in rs), "G2_pass": sum(r["G2"] for r in rs),
            "G3_pass": sum(r["G3"] for r in rs), "G4_pass": sum(r["G4"] for r in rs),
            "census7_sound_all_worlds": sum(r["census7_sound_all_worlds"] for r in rs),
            "P_applies_at_root": sum(r["P_applies_at_root"] for r in rs),
            "size_mean": sum(r["size"] for r in rs) / k,
            "essential_mean": sum(r["essential"] for r in rs) / k,
            "census7_savings_mean": sum(r["census7_savings"] for r in rs) / k,
            "post_P_Local8_unlock_mean": sum(r["post_P_Local8_unlock"] for r in rs) / k,
        }
    tier2 = ("U", "C")
    m1_pass = all(summary[f][g] == summary[f]["n"] for f in tier2 for g in ("G1_pass", "G2_pass", "G3_pass", "G4_pass"))
    result = {"stage": "AD-DF-04 exposed M1 preflight (generators only, no fresh seeds)",
              "seed": SEED_M1, "n_per_family": n, "summary": summary, "M1_pass": m1_pass,
              "seconds": round(time.perf_counter() - t0, 2), "rows": rows}
    pathlib.Path(out).write_text(json.dumps(result, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"summary": summary, "M1_pass": m1_pass, "seconds": result["seconds"]}, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 300)
