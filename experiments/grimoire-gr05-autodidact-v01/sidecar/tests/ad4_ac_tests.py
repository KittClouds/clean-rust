"""Local tests for ac4.py. Run: python -B sidecar/tests/ad4_ac_tests.py"""
import pathlib
import random
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "ad4"))
import ac4 as X  # noqa: E402
import sweep4 as S4  # noqa: E402
from gen import random_term  # noqa: E402
from pattern import variables  # noqa: E402
from support import evaluator_equivalent  # noqa: E402
from terms import ATOM, NOT, binop, size, substitute  # noqa: E402

S4.run3.configure(4)
SUP = S4.run3.get_support()
rng = random.Random(30904)


def shuffle(n, m):
    """Random binary bracketing and operand order of a flattened term, atoms renamed by m."""
    if n[0] == ATOM:
        return (ATOM, m[n[1]])
    if n[0] == NOT:
        return (NOT, shuffle(n[1], m))
    xs = [shuffle(a, m) for a in n[1]]
    while len(xs) > 1:
        i, j = rng.sample(range(len(xs)), 2)
        a, b = xs[i], xs[j]
        xs = [x for k, x in enumerate(xs) if k not in (i, j)] + [binop(n[0], a, b)]
    return xs[0]


def same_task(t):
    vs = variables(t)
    return shuffle(X.flat(t), dict(zip(vs, rng.sample(range(12), len(vs)))))


L = X.ACLearner(SUP, seed=1)
tasks = S4.background(30905, 40)
for t in tasks:
    L.step(t)
terms = [random_term(rng, list(range(5)), rng.randint(5, 17)) for _ in range(400)]
for t in terms:
    f = X.flat(t)
    assert X.nsize(f) == size(t) == size(X.tree(f)) and X.flat(X.tree(f)) == f
    u = same_task(t)
    assert X.canon(X.flat(u))[0] == X.canon(f)[0]
    a, b = X.answer(L.rules, t, X.Cost()), X.answer(L.rules, u, X.Cost())
    assert size(a) == size(b) <= size(t) and evaluator_equivalent(t, a, random.Random(0), samples=64)
    c = X.answer(L.rules, t, X.Cost(), SUP)
    assert size(c) <= size(a) and evaluator_equivalent(t, c, random.Random(0), samples=64)
print("sizes, canonical form, bracketing invariance, soundness ok", len(terms))

hit = 0
for _ in range(400):                       # planted instances are found under any bracketing, with extra operands
    p = random_term(rng, [0, 1, 2], rng.randint(3, 8))
    env = {v: random_term(rng, list(range(4)), rng.randint(1, 4)) for v in variables(p)}
    s = substitute(p, env)
    if p[0] not in (2, 3):
        continue
    t = same_task(binop(p[0], s, (ATOM, 5)))
    pf, tf = X.flat(p), X.flat(t)
    assert next(X._args(tf[0], pf[1], tf[1], {}, False), None) is not None
    hit += 1
print("planted matches found", hit)

M = X.ACLearner(SUP, seed=1)
for t in tasks:
    M.step(same_task(t))
key = lambda l: sorted(repr(X.canon(X.flat(x["l"]))[0]) for x in l.laws)  # noqa: E731
assert key(L) == key(M) and len(L.laws) == len(M.laws)
print("learner stream invariant under renaming and rebracketing", len(L.laws))
