"""Constant-free correction to the semantic expressibility theorem.

    python -I -B verify_constant_free.py [out.json]

A propositional program without TRUE or FALSE over a nonempty atom set is a monotone function f of its
literals with f(0) = 0 and f(1) = 1. So the required-positive inputs gain the all-one input and the
required-negative inputs gain the all-zero input before the monotonicity obstruction is tested.

The observation sets are the ones `verify_forge_math.py` drew: its source is loaded without running
its controls, and the random state is advanced exactly as it was there.
"""
import json
import pathlib
import sys

source = pathlib.Path(__file__).with_name("verify_forge_math.py").read_text(encoding="utf-8")
original = {"__name__": "original"}
exec(source.split("\nantichain_and_duality()\nexpressibility()", 1)[0], original)
original["antichain_and_duality"]()
rng, J = original["rng"], original["J"]

VARS, ATOMS = 4, 2
TOP = (1 << VARS) - 1
functions = list(original["monotone_tables"](VARS))
constants = {0, (1 << 16) - 1}
non_constant = [f for f in functions if f not in constants]
assert all(not f & 1 and f >> TOP & 1 for f in non_constant), "non-constant monotone means f(0)=0, f(1)=1"

counts = dict(samples=3000, feasible_with_constants=0, feasible_constant_free=0, constant_only=0)
fail = dict(criterion=0, constant_only_not_refused=0, extremal=0, support=0, identification=0)
support_checked = newly_identified = 0
for _ in range(counts["samples"]):
    obs = [(rng.randrange(16), rng.randrange(2), rng.randrange(2)) for _ in range(rng.randint(1, 5))]
    P, Z = [], []
    for x, p, n in obs:
        (P if p else Z).append(x)
        (Z if n else P).append(J(x, ATOMS))
    want = lambda f: all((f >> a) & 1 for a in P) and not any((f >> b) & 1 for b in Z)
    with_constants = [f for f in functions if want(f)]
    consistent = [f for f in with_constants if f not in constants]
    counts["feasible_with_constants"] += bool(with_constants)
    only = bool(with_constants) and not consistent
    counts["constant_only"] += only
    P1, Z0 = P + [TOP], Z + [0]
    criterion = not any(a & b == a for a in P1 for b in Z0)
    fail["criterion"] += criterion != bool(consistent)
    fail["constant_only_not_refused"] += only and criterion
    if not criterion:
        continue
    counts["feasible_constant_free"] += 1
    low = sum(1 << x for x in range(16) if any(a & x == a for a in P1))
    high = sum(1 << x for x in range(16) if not any(x & b == x for b in Z0))
    fail["extremal"] += not (
        want(low) and want(high) and low not in constants and high not in constants
        and all(low & ~f == 0 and f & ~high == 0 for f in consistent)
    )
    fail["identification"] += (low == high) != (len(consistent) == 1)
    old_low = sum(1 << x for x in range(16) if any(a & x == a for a in P))
    old_high = sum(1 << x for x in range(16) if not any(x & b == x for b in Z))
    newly_identified += low == high and old_low != old_high
    for S in range(16):
        within = any(all((f >> x) & 1 == (f >> (x & S)) & 1 for x in range(16)) for f in consistent)
        hits = all(a & ~b & S for a in P1 for b in Z0)
        support_checked += 1
        fail["support"] += within != hits

report = {
    **counts,
    "support_sets_checked": support_checked,
    "identified_only_under_correction": newly_identified,
    "failures": fail,
    "total_failures": sum(fail.values()),
}
text = json.dumps(report, indent=2)
print(text)
if len(sys.argv) > 1:
    pathlib.Path(sys.argv[1]).write_text(text + "\n", encoding="utf-8", newline="\n")
sys.exit(1 if report["total_failures"] else 0)
