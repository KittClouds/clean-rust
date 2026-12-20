"""Local tests for sidecar/ad4/sweep4.py. Run: python -B sidecar/tests/ad4_sweep_tests.py"""
import pathlib
import random
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "ad4"))
import sweep4 as S  # noqa: E402
from gen import random_term  # noqa: E402
from pattern import variables  # noqa: E402
from terms import binop, neg, size, substitute  # noqa: E402

S.run3.configure(4)
SUP = S.run3.get_support()


def embed(rng, t):
    for _ in range(rng.randint(0, 3)):
        t = neg(t) if rng.random() < 0.3 else binop(rng.choice([2, 3]), t, random_term(rng, list(range(5)), rng.randint(1, 5)))
    return t


def test_gap_keys_necessary(n=3000):
    """Every planted match, at any depth and under any substitution, keeps the rule's keys (no false negatives)."""
    rng, nonempty = random.Random(30901), 0
    for _ in range(n):
        l = random_term(rng, [0, 1, 2, 3], rng.randint(5, 11))
        env = {v: random_term(rng, list(range(5)), rng.randint(1, 5)) for v in variables(l)}
        t = embed(rng, substitute(l, env))
        q = S.gap_keys(l)
        nonempty += bool(q)
        assert S.contains_match(l, t) and q <= S.gap_keys(t)
    assert nonempty > n // 4
    return nonempty


def test_fork_isolated():
    L = S.Fork(S.M3["exp"], SUP, seed=1)
    for t in S.background(30902, 20):
        L.step(t)
    before, gaps, pool = L.digest(), len(L.gaps), len(L.pool)
    F = S.fork(L)
    assert F.digest() == before
    p = S.acquire_parent(F, "learned", random.Random(1))
    assert p is not None
    F.step(S.k_t2(random.Random(2)))
    assert F.digest() != before and len(F.gaps) > gaps
    assert (L.digest(), len(L.gaps), len(L.pool)) == (before, gaps, pool)


def test_arm_b_blocks_only_gaps():
    L = S.Fork(S.M3["exp"], SUP, seed=1)
    p = S.acquire_parent(L, "learned", random.Random(1))
    L.block_in_gaps([(L.laws[p]["l"], L.laws[p]["r"])])
    t = S.k_t2(random.Random(2))
    assert L.step(t) is None and not S.descendants(L, p)
    assert size(S.Answerer(L.library(), SUP).answer(t)) < size(t)


for name, f in list(globals().items()):
    if name.startswith("test_"):
        print(name, "ok", f() or "")
