"""AD-DF-04 chasm families (from brief grimoire-ad-df-04-chasm-anamnesis-design-20261216, sections 2.1-2.3).

Term shapes are built from named atoms; generators draw distinct ambient names (a random injection into a pool) so the
same family appears under many renamings. All constructions are checked by truth table in preflight (m1_preflight.py).

  P       : NOT(U OR V) OR NOT(U OR W)  ->  NOT(U OR (V AND W))           (size 9 -> 6, identity on B4)
  U-family: T_univ = NOT(X OR V) OR NOT(X OR W), X = d&(e&g), V = a&(b|c), W = b&(a|c)   (size 25)
            D_univ: (A & (B | C)) & (B & (A | C)) -> A & B                  (identity, size 11 -> 3)
  C-family: T_cond = NOT(X OR V) OR NOT(X OR W), X = d&e, V = a, W = h & !(a&(b&c))      (size 20)
            D_3   : A & !(A & (B & C)) -> A & !(B & C)                      (guarded, 56/64 valid)
            D_cond: a 4-atom guarded form, 240/256 valid                    (guarded)
  T_test  : D_univ instantiated with E1 = p&(q&u) [5], E2 = r&s [3], E3 = t [1]  (size 23 -> 9)
"""
import pathlib
import random
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

from terms import AND, OR, atom, binop, neg  # noqa: E402

P_VARS = (20, 21, 22)  # pattern variables of P, clear of ambient names


def A(i):
    return atom(i)


def AND_(x, y):
    return binop(AND, x, y)


def OR_(x, y):
    return binop(OR, x, y)


def P_lhs(U, V, W):
    return OR_(neg(OR_(U, V)), neg(OR_(U, W)))


def P_rhs(U, V, W):
    return neg(OR_(U, AND_(V, W)))


def P_pattern():
    U, V, W = (A(i) for i in P_VARS)
    return P_lhs(U, V, W), P_rhs(U, V, W)


def T_univ(a, b, c, d, e, g):
    X = AND_(d, AND_(e, g))
    V = AND_(a, OR_(b, c))
    W = AND_(b, OR_(a, c))
    return OR_(neg(OR_(X, V)), neg(OR_(X, W)))


def D_univ_pair():
    a, b, c = A(0), A(1), A(2)
    return AND_(AND_(a, OR_(b, c)), AND_(b, OR_(a, c))), AND_(a, b)


def T_cond(a, b, c, d, e, h):
    X = AND_(d, e)
    V = a
    W = AND_(h, neg(AND_(a, AND_(b, c))))
    return OR_(neg(OR_(X, V)), neg(OR_(X, W)))


def D3_pair():
    a, b, c = A(0), A(1), A(2)
    return AND_(a, neg(AND_(a, AND_(b, c)))), AND_(a, neg(AND_(b, c)))


def Dcond_pair():
    a, b, c, h = A(0), A(1), A(2), A(3)
    return (AND_(a, AND_(h, neg(AND_(a, AND_(b, c))))), AND_(a, AND_(h, neg(AND_(b, c)))))


def T_test(p, q, u, r, s, t):
    """Tier-3 held-out: D_univ instantiated with E1 = p&(q&u), E2 = r&s, E3 = t (E1 in the A slot, E2 and E3 in B, C)."""
    E1 = AND_(p, AND_(q, u))
    E2 = AND_(r, s)
    E3 = t
    L = AND_(AND_(E1, OR_(E2, E3)), AND_(E2, OR_(E1, E3)))
    return L


def renamed_pool(rng, k, pool=12):
    """k distinct ambient names drawn from a pool (a random injection), as a list in draw order."""
    return rng.sample(range(pool), k)


def gen_family_U(rng, pool=12):
    n = renamed_pool(rng, 6, pool)
    return T_univ(*(A(i) for i in n)), n


def gen_family_C(rng, pool=12):
    n = renamed_pool(rng, 6, pool)
    return T_cond(*(A(i) for i in n)), n


def gen_family_C_D3(rng, pool=12):
    n = renamed_pool(rng, 3, pool)
    return AND_(A(n[0]), neg(AND_(A(n[0]), AND_(A(n[1]), A(n[2]))))), n


# ---------------------------------------------------------------------------------------------------------------------
# AD-DF-04 amendment (owner GO, 2026-12-16 review): census7-irreducible parent P_9 and the amended Family U target.
#   P_9: (U & V) & ((U | W) & X) -> U & (V & X)            [size 9 -> 5; sound identity on B4, 256/256 worlds]
#   T_univ' = P_9 LHS with U = d&(e&g) [5], V = a&(b|c) [5], X = b&(a|c) [5], W = h [1]
#           stated in the GO as size 23; the formula as written has size 25 (flagged in the return note).
#   T_test  = P_9 LHS with U = E1 = p&(q&u), V = E2|E3, W = E3 = t, X = E2 = r&s  (size 23 -> 9 by D_univ).
# Family C stays out of the unconditional M1 gate (owner review item 2).
# ---------------------------------------------------------------------------------------------------------------------
P9_VARS = (20, 21, 22, 23)  # pattern variables U, V, W, X (clear of ambient names)


def P9_lhs(U, V, W, X):
    return AND_(AND_(U, V), AND_(OR_(U, W), X))


def P9_rhs(U, V, X):
    return AND_(U, AND_(V, X))


def P9_pattern():
    U, V, W, X = (A(i) for i in P9_VARS)
    return P9_lhs(U, V, W, X), P9_rhs(U, V, X)


def D_univ_pattern():
    a, b, c = A(20), A(21), A(22)
    return AND_(AND_(a, OR_(b, c)), AND_(b, OR_(a, c))), AND_(a, b)


def T_univ_amended(a, b, c, d, e, g, h):
    """Arguments are terms (atoms or subterms). U = d&(e&g), V = a&(b|c), X = b&(a|c), W = h."""
    U = AND_(d, AND_(e, g))
    V = AND_(a, OR_(b, c))
    X = AND_(b, OR_(a, c))
    return P9_lhs(U, V, h, X)


def T_test_amended(p, q, u, r, s, t):
    E1 = AND_(p, AND_(q, u))
    E2 = AND_(r, s)
    E3 = t
    return P9_lhs(E1, OR_(E2, E3), E3, E2)


def gen_family_U_amended(rng, pool=12):
    """Amended Family U: 7 distinct names for (a, b, c, d, e, g, h); returns the term and the names in that order."""
    n = rng.sample(range(pool), 7)
    a, b, c, d, e, g, h = n
    return T_univ_amended(A(a), A(b), A(c), A(d), A(e), A(g), A(h)), n


def gen_T_test(rng, pool=12):
    n = rng.sample(range(pool), 6)
    p, q, u, r, s, t = n
    return T_test_amended(A(p), A(q), A(u), A(r), A(s), A(t)), n


def gen_P9_tier1(rng, pool=12):
    """Tier-1 instance: the P_9 LHS on four distinct atoms (U, V, W, X)."""
    n = rng.sample(range(pool), 4)
    U, V, W, X = (A(i) for i in n)
    return P9_lhs(U, V, W, X), n
