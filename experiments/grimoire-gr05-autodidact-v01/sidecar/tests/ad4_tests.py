"""AD-DF-04 local tests (exposed data and generated probes only; no fresh seeds).

    python -B sidecar/tests/ad4_tests.py

1. canon_term is invariant under every atom renaming of a probe term, and back() restores an equivalent term.
2. canonical labels are exactly 0..k-1, and canon_rule is invariant under renaming of a rule's variables.
3. Answerer answers renamed tasks with the renamed answer of the original (same size, equivalent term).
4. Learner4 on a stream and on its renamed copy has identical canonical law sets and identical per-task sizes.
5. trace4.normalize_logged returns exactly pattern.normalize2's output.
"""
import pathlib
import random
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

from canon4 import atoms, back, canon_rule, canon_term, is_normal_shape, to_canonical  # noqa: E402
from gen import random_term  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from learner3 import M3  # noqa: E402
from pattern import Cost, normalize2, rebuild  # noqa: E402
from run3 import configure, get_support  # noqa: E402
from terms import STATES, size, truth  # noqa: E402
from trace4 import normalize_logged  # noqa: E402


def equivalent(a, b, atom_names, rng, samples=200):
    for _ in range(samples):
        w = [STATES[0]] * (max(atom_names) + 1)
        for x in atom_names:
            w[x] = STATES[rng.randrange(4)]
        if truth(a, w) != truth(b, w):
            return False
    return True


def test_canonical_invariance(rng):
    checked = 0
    for _ in range(400):
        t = random_term(rng, [0, 1, 2, 3, 4, 5], rng.randint(3, 12))
        names = sorted(atoms(t))
        newnames = rng.sample(range(12), len(names))
        t2 = rebuild(t, dict(zip(names, newnames)))
        assert canon_term(t)[0] == canon_term(t2)[0], (t, t2)
        ct, inv = to_canonical(t)
        assert is_normal_shape(ct)
        assert equivalent(back(ct, inv), t, sorted(atoms(t)), rng)
        checked += 1
    return checked


def test_rule_invariance(rng):
    from pattern import variables
    checked = 0
    for _ in range(300):
        L = random_term(rng, list(range(7)), rng.randint(3, 9))
        R = random_term(rng, sorted(atoms(L)), rng.randint(1, max(1, size(L) - 2)))
        vs = sorted(set(variables(L)) | set(variables(R)))
        newv = rng.sample(range(50, 90), len(vs))
        L2, R2 = rebuild(L, dict(zip(vs, newv))), rebuild(R, dict(zip(vs, newv)))
        assert canon_rule(L, R)[0] == canon_rule(L2, R2)[0]
        checked += 1
    return checked


def test_answerer_renaming(rng, sup):
    base = Learner4(M3["census"], sup)
    arm = Answerer(base.library(), sup)
    checked = 0
    for _ in range(200):
        t = random_term(rng, [0, 1, 2, 3], rng.randint(4, 12))
        names = sorted(atoms(t))
        newnames = rng.sample(range(12), len(names))
        mp = dict(zip(names, newnames))
        a = arm.answer(t)
        a2 = arm.answer(rebuild(t, mp))
        assert size(a) == size(a2)
        assert equivalent(a2, rebuild(t, mp), sorted(mp.values()), rng)
        checked += 1
    return checked


def test_learner_stream_invariance(rng, sup, n=60):
    hist = [random_term(rng, [0, 1, 2, 3], rng.randint(6, 10)) for _ in range(n)]
    names = rng.sample(range(12), 4)
    mp = {i: names[i] for i in range(4)}
    hist_r = [rebuild(t, mp) for t in hist]
    E, R = Learner4(M3["exp"], sup, seed=7), Learner4(M3["exp"], sup, seed=7)
    for t, tr in zip(hist, hist_r):
        E.step(t)
        R.step(tr)
    from learner4 import Answerer as A
    ea, ra = A(E.library(), sup), A(R.library(), sup)
    tests = [random_term(rng, [0, 1, 2, 3], rng.randint(8, 12)) for _ in range(60)]
    for t in tests:
        assert size(ea.answer(t)) == size(ra.answer(rebuild(t, mp)))
    assert sorted(repr(canon_rule(x["l"], x["r"])[0]) for x in E.laws) == sorted(repr(canon_rule(x["l"], x["r"])[0]) for x in R.laws)
    return len(tests)


def test_trace_matches_normalize2(rng, sup):
    base = Learner4(M3["exp"], sup, seed=3)
    for t in [random_term(rng, [0, 1, 2, 3], rng.randint(4, 12)) for _ in range(80)]:
        base.step(t)
    lib = base.library()
    checked = 0
    for _ in range(200):
        t = random_term(rng, [0, 1, 2, 3], rng.randint(4, 12))
        log = []
        a = normalize_logged(t, lib.idx, Cost(), log)
        b = normalize2(t, lib.idx, Cost())
        assert a == b
        assert all(rec["size_after"] < rec["size_before"] for rec in log)  # adopted laws are shrinking
        checked += 1
    return checked


def main():
    rng = random.Random(20261216)
    configure(4)
    sup = get_support()
    results = {
        "canonical_invariance": test_canonical_invariance(rng),
        "rule_invariance": test_rule_invariance(rng),
        "answerer_renaming": test_answerer_renaming(rng, sup),
        "learner_stream_invariance_tasks": test_learner_stream_invariance(rng, sup),
        "trace_equals_normalize2": test_trace_matches_normalize2(rng, sup),
    }
    print("AD-DF-04 local tests passed:", results)


if __name__ == "__main__":
    main()
