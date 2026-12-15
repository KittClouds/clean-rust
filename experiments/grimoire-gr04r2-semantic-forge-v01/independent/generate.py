#!/usr/bin/env python3
"""Workload generator for a program synthesis benchmark (see SPEC.md).

    python -I generate.py --seed <integer> --out <file.jsonl>

Standard library only. Output depends on the seed alone: every random draw comes
from random.Random seeded with strings derived from the seed, and no code path
iterates over a set (string hashing is randomised between processes).

Internal expression form:
    ("lit", negated, (pred, arg, ...))
    ("and", (child, ...))
    ("or",  (child, ...))
"""

import argparse
import itertools
import json
import random

PER_STRATUM = 32
RARE_PER_STRATUM = 4            # tasks using U or V: 4 of 32 (1 in 8)
ARITY = {"P": 1, "V": 1, "Q": 2, "R": 2, "U": 2}
PRED_ORDER = ["P", "Q", "R", "U", "V"]
STATUSES = "TFBN"
POOL = 384                      # candidate worlds sampled per attempt

NORMAL = (0.38, 0.34, 0.14, 0.14)
CONTRADICTORY = (0.17, 0.17, 0.57, 0.09)
INCOMPLETE = (0.17, 0.17, 0.06, 0.60)
NO_CLEAN = (0.0, 0.0, 0.5, 0.5)


# ------------------------------------------------------------------ expressions

def L(pred, *args):
    assert len(args) == ARITY[pred]
    return ("lit", False, (pred,) + tuple(args))


def NOT(x):
    assert x[0] == "lit"
    return ("lit", not x[1], x[2])


def AND(*xs):
    return ("and", tuple(xs))


def OR(*xs):
    return ("or", tuple(xs))


def cost(e):
    if e[0] == "lit":
        return 2 if e[1] else 1
    return 1 + sum(cost(c) for c in e[1])


def depth(e):
    if e[0] == "lit":
        return 1
    return 1 + max(depth(c) for c in e[1])


def canon(e):
    """Order-independent rendering, used to detect repeated operands."""
    if e[0] == "lit":
        return ("!" if e[1] else "") + " ".join(e[2])
    return e[0] + "(" + ",".join(sorted(canon(c) for c in e[1])) + ")"


def well_formed(e):
    if e[0] == "lit":
        return True
    kids = e[1]
    if not 2 <= len(kids) <= 4:
        return False
    if any(c[0] == e[0] for c in kids):
        return False
    if len(set(canon(c) for c in kids)) != len(kids):
        return False
    return all(well_formed(c) for c in kids)


def atoms_of(e, out=None):
    out = [] if out is None else out
    if e[0] == "lit":
        if e[2] not in out:
            out.append(e[2])
    else:
        for c in e[1]:
            atoms_of(c, out)
    return out


def rename(e, f):
    if e[0] == "lit":
        atom = e[2]
        return ("lit", e[1], (atom[0],) + tuple(f(a) for a in atom[1:]))
    return (e[0], tuple(rename(c, f) for c in e[1]))


def shuffled(e, rng):
    if e[0] == "lit":
        return e
    kids = [shuffled(c, rng) for c in e[1]]
    rng.shuffle(kids)
    return (e[0], tuple(kids))


def to_json(e):
    if e[0] == "lit":
        node = {"atom": list(e[2])}
        return {"not": node} if e[1] else node
    return {e[0]: [to_json(c) for c in e[1]]}


def evaluate(e, cols):
    """cols: atom -> (support mask, opposition mask), one bit per world."""
    if e[0] == "lit":
        s, o = cols[e[2]]
        return (o, s) if e[1] else (s, o)
    vals = [evaluate(c, cols) for c in e[1]]
    s, o = vals[0]
    for s2, o2 in vals[1:]:
        if e[0] == "and":
            s, o = s & s2, o | o2
        else:
            s, o = s | s2, o & o2
    return s, o


def equivalent(x, y):
    """Exact equivalence under the four-valued semantics (truth table)."""
    atoms = atoms_of(x)
    atoms_of(y, atoms)
    cols = {a: [0, 0] for a in atoms}
    for w, row in enumerate(itertools.product(((1, 0), (0, 1), (1, 1), (0, 0)),
                                              repeat=len(atoms))):
        for a, (s, o) in zip(atoms, row):
            cols[a][0] |= s << w
            cols[a][1] |= o << w
    return evaluate(x, cols) == evaluate(y, cols)


def rebuild(op, kids):
    """Join operands, flattening same-op children and dropping repeats."""
    flat, seen = [], []
    for k in kids:
        for c in (k[1] if k[0] == op else (k,)):
            key = canon(c)
            if key not in seen:
                seen.append(key)
                flat.append(c)
    return flat[0] if len(flat) == 1 else (op, tuple(flat))


def structural_mutants(e):
    """Delete an operand, toggle a negation, or swap a connective."""
    if e[0] == "lit":
        yield NOT(e)
        return
    op, kids = e[0], e[1]
    other = "or" if op == "and" else "and"
    yield rebuild(other, kids)
    for i, child in enumerate(kids):
        yield rebuild(op, kids[:i] + kids[i + 1:])
        for m in structural_mutants(child):
            yield rebuild(op, kids[:i] + (m,) + kids[i + 1:])


def atom_mutants(e, vocab, entities):
    """Replace one literal's atom by a neighbouring atom."""
    if e[0] == "lit":
        atom = e[2]
        pred, args = atom[0], atom[1:]
        near = []
        if len(args) == 2:
            near.append((pred, args[1], args[0]))
        near += [(p,) + args for p in vocab if ARITY[p] == len(args)]
        for i in range(len(args)):
            near += [(pred,) + args[:i] + (x,) + args[i + 1:] for x in entities]
        for n in near:
            if n != atom:
                yield ("lit", e[1], n)
        return
    op, kids = e[0], e[1]
    for i, child in enumerate(kids):
        for m in atom_mutants(child, vocab, entities):
            yield rebuild(op, kids[:i] + (m,) + kids[i + 1:])


def redundant(e):
    """True if some operand can be deleted anywhere without changing meaning."""
    if e[0] == "lit":
        return False
    op, kids = e[0], e[1]
    for i, child in enumerate(kids):
        if equivalent(e, rebuild(op, kids[:i] + kids[i + 1:])):
            return True
        if child[0] != "lit":
            for j in range(len(child[1])):
                smaller = rebuild(child[0], child[1][:j] + child[1][j + 1:])
                if equivalent(e, rebuild(op, kids[:i] + (smaller,) + kids[i + 1:])):
                    return True
    return False


# ------------------------------------------------------------------ name supply

class Retry(Exception):
    pass


def local_name_pool(rng):
    onsets = "b d f g h j k l m n p r s t v w z br dr kl pr st tr".split()
    vowels = "a e i o u".split()
    codas = "b g k l m n p r s t x z".split()
    names = [o + v + c for o in onsets for v in vowels for c in codas]
    names = [n for n in names if n not in ("hub", "not")]
    rng.shuffle(names)
    return names


def placeholders(k):
    return ["@%d" % i for i in range(k)]


class Ctx:
    """Predicate names and placeholder entities for one task attempt."""

    def __init__(self, rng, rare, n_local=None, min_local=2):
        self.rng = rng
        n = n_local if n_local else rng.randint(min_local, 5)
        self.locals = placeholders(max(n, min_local))
        self.entities = ["hub"] + self.locals
        self.unary = "P"
        self.bins = ["Q", "R"]
        rng.shuffle(self.bins)
        self.rare = None
        if rare:
            self.rare = rng.choice(["U", "V"])
            if self.rare == "V":
                self.unary = "V"
            else:
                self.bins[rng.randrange(2)] = "U"

    def pick(self, k, hub_p=0.3):
        """k distinct entities; hub takes one of the places with probability hub_p."""
        rng = self.rng
        with_hub = rng.random() < hub_p
        if k > len(self.locals) + 1:
            raise Retry("not enough entities")
        if k > len(self.locals):
            with_hub = True
        chosen = rng.sample(self.locals, k - 1 if with_hub else k)
        if with_hub:
            chosen.insert(rng.randrange(k), "hub")
        return chosen

    def pred(self, arity):
        return self.unary if arity == 1 else self.rng.choice(self.bins)

    def atom(self, near=()):
        """A random atom, preferring to share an entity with `near`."""
        rng = self.rng
        arity = 1 if rng.random() < 0.3 else 2
        pred = self.pred(arity)

        def ent():
            if near and rng.random() < 0.55:
                return rng.choice(near)
            if rng.random() < 0.2:
                return "hub"
            return rng.choice(self.entities)

        if arity == 1:
            return L(pred, ent())
        x = ent()
        if rng.random() < 0.15:
            return L(pred, x, x)
        y = ent()
        while y == x:
            y = rng.choice(self.entities)
        return L(pred, x, y)

    def atoms(self, k):
        """k random distinct atoms."""
        out, seen, near = [], [], []
        while len(out) < k:
            a = self.atom(near)
            if a[2] in seen:
                continue
            seen.append(a[2])
            near += list(a[2][1:])
            out.append(a)
        return out

    def vocab(self, *exprs):
        used = []
        for e in exprs:
            for a in atoms_of(e):
                if a[0] not in used:
                    used.append(a[0])
        if len(used) > 3:
            raise Retry("too many predicates")
        if self.rare and self.rare not in used:
            raise Retry("rare predicate not used")
        # sometimes add a predicate the target does not use
        spare = [p for p in [self.unary] + self.bins if p not in used]
        if spare and len(used) < 3 and (len(used) == 1 or self.rng.random() < 0.4):
            if self.rng.random() < 0.75:
                used.append(self.rng.choice(spare))
        return [p for p in PRED_ORDER if p in used]


# ------------------------------------------------------------------ shapes

def enumerate_shapes(max_cost):
    """All expression shapes by cost, up to operand order."""
    by_cost = {c: [] for c in range(1, max_cost + 1)}
    by_cost[1].append(("lit", False))
    by_cost[2].append(("lit", True))
    for total in range(3, max_cost + 1):
        smaller = [(c, s) for c in range(1, total - 1) for s in by_cost[c]]
        for op in ("and", "or"):
            cands = [(c, s) for c, s in smaller if s[0] != op]
            for arity in (2, 3, 4):
                for combo in itertools.combinations_with_replacement(range(len(cands)), arity):
                    if 1 + sum(cands[i][0] for i in combo) == total:
                        by_cost[total].append((op, tuple(cands[i][1] for i in combo)))
    return by_cost


SHAPES = enumerate_shapes(7)


def leaves(shape):
    if shape[0] == "lit":
        return 1
    return sum(leaves(c) for c in shape[1])


def fill(shape, atoms):
    if shape[0] == "lit":
        a = atoms.pop(0)
        return NOT(a) if shape[1] else a
    return (shape[0], tuple(fill(c, atoms) for c in shape[1]))


def from_shape(ctx, shape):
    return fill(shape, ctx.atoms(leaves(shape)))


# ------------------------------------------------------------------ computations

def c_two_case_selection(c):
    x, y = c.pick(2, 0.2)
    r = c.pred(2)
    return OR(AND(L(c.unary, x), L(r, "hub", x)), AND(L(c.unary, y), L(r, "hub", y)))


def c_override(c):
    x, y = c.pick(2)
    q, r = c.bins
    return OR(L(q, x, y), AND(L(r, x, "hub" if x != "hub" else y), NOT(L(c.unary, x))))


def c_witness_with_veto(c):
    x, a, b = c.pick(3)
    q, r = c.bins
    return AND(OR(L(q, a, x), L(q, b, x)), NOT(L(r, x, x)))


def c_three_witness_veto(c):
    x, a, b, d = c.pick(4)
    r = c.pred(2)
    return AND(OR(L(r, a, x), L(r, b, x), L(r, d, x)), NOT(L(c.unary, x)))


def c_anchored_quorum(c):
    x, a, b, d = c.pick(4)
    r = c.pred(2)
    return AND(L(c.unary, x), OR(L(r, x, a), L(r, x, b), L(r, x, d)))


def c_escape_hatch(c):
    a, b, d = c.pick(3, 0.15)
    q, r = c.bins
    return OR(L(q, "hub", "hub"), AND(L(r, a, b), L(r, b, d), L(c.unary, d)))


def c_each_group(c):
    x, y = c.pick(2, 0.1)
    q, r = c.bins
    return AND(OR(L(q, x, "hub"), L(r, x, "hub")), OR(L(q, y, "hub"), L(r, y, "hub")))


def c_either_pair(c):
    x, y, z = c.pick(3)
    r = c.pred(2)
    return OR(AND(L(r, x, y), L(r, y, x)), AND(L(c.unary, z), L(r, z, z)))


def c_unanimity(c):
    a, b, d, e = c.pick(4, 0.0)
    r = c.pred(2)
    return AND(*[L(r, x, "hub") for x in (a, b, d, e)])


def c_unanimous_absence(c):
    a, b, d = c.pick(3, 0.1)
    r = c.pred(2)
    ys = [L(c.unary, a), L(c.unary, b), L(c.unary, d)]
    if c.rng.random() < 0.6:
        t = c.pick(1, 0.5)[0]
        ys = [L(r, t, a), L(r, t, b), L(r, t, d)]
    return AND(*[NOT(v) for v in ys])


def c_link_direct_or_relayed(c):
    x, m, z = c.pick(3, 0.45)
    r = c.pred(2)
    return OR(L(r, x, z), AND(L(r, x, m), L(r, m, z)))


def c_two_routes(c):
    x, m, n, z = c.pick(4, 0.5)
    r = c.pred(2)
    return OR(AND(L(r, x, m), L(r, m, z)), AND(L(r, x, n), L(r, n, z)))


def c_guarded_long_chain(c):
    x, y, z, w = c.pick(4, 0.5)
    q, r = c.bins
    return AND(L(q, x, y), L(r, y, z), L(q, z, w), NOT(L(c.unary, c.rng.choice([y, z]))))


def c_undirected_walk(c):
    x, y, z = c.pick(3, 0.4)
    r = c.pred(2)
    return AND(OR(L(r, x, y), L(r, y, x)), OR(L(r, y, z), L(r, z, y)))


def c_conflict_detector(c):
    a, b = c.atoms(2)
    return AND(a, NOT(a), b)


COMPUTATIONS = [
    ("two-case-selection", c_two_case_selection, 2),
    ("override-or-unblocked-default", c_override, 2),
    ("witness-with-veto", c_witness_with_veto, 3),
    ("three-witness-veto", c_three_witness_veto, 4),
    ("anchored-one-of-three", c_anchored_quorum, 4),
    ("escape-hatch-or-all-of-chain", c_escape_hatch, 3),
    ("one-from-each-group", c_each_group, 2),
    ("either-pair-agrees", c_either_pair, 3),
    ("unanimity-of-four", c_unanimity, 4),
    ("unanimous-absence", c_unanimous_absence, 3),
    ("direct-or-relayed-link", c_link_direct_or_relayed, 3),
    ("two-alternative-routes", c_two_routes, 4),
    ("guarded-three-step-chain", c_guarded_long_chain, 4),
    ("undirected-two-step-walk", c_undirected_walk, 3),
    ("conflict-detector", c_conflict_detector, 2),
]


# ------------------------------------------------------------------ recurring families

def f_hub_relay(c):
    x, y = c.pick(2, 0.0)
    q, r = c.bins
    return OR(L(q, x, y), AND(L(r, x, "hub"), L(r, "hub", y)))


def f_two_witness_veto(c):
    x, a, b = c.pick(3, 0.15)
    r = c.pred(2)
    return AND(OR(L(r, x, a), L(r, x, b)), NOT(L(c.unary, x)))


def f_mutual_but_irreflexive(c):
    x, y = c.pick(2, 0.35)
    r = c.pred(2)
    return AND(L(r, x, y), L(r, y, x), NOT(L(r, x, x)))


def f_default_unless_marked(c):
    x = c.pick(1, 0.0)[0]
    q, r = c.bins
    return OR(AND(L(c.unary, x), NOT(L(q, x, x))), L(r, x, "hub"))


def f_anchored_either_relation(c):
    x, y = c.pick(2)
    q, r = c.bins
    return AND(L(c.unary, x), OR(L(q, x, y), L(r, x, y)))


def f_crossed_groups(c):
    x, y = c.pick(2, 0.2)
    q, r = c.bins
    return AND(OR(L(c.unary, x), L(q, x, y)), OR(L(c.unary, y), L(r, y, x)))


def f_contested_or_backed(c):
    x, y = c.pick(2)
    q, r = c.bins
    v = L(q, x, y)
    return OR(AND(v, NOT(v)), L(r, y, "hub" if y != "hub" else x))


def f_blocked_two_hop(c):
    x, m, y = c.pick(3, 0.3)
    q, r = c.bins
    return AND(L(q, x, m), L(r, m, y), NOT(L(q, x, y)))


FAMILIES = [
    ("direct-or-via-hub", f_hub_relay, 2),
    ("two-witness-veto", f_two_witness_veto, 3),
    ("mutual-not-self", f_mutual_but_irreflexive, 2),
    ("default-unless-marked", f_default_unless_marked, 2),
    ("anchor-and-either-relation", f_anchored_either_relation, 2),
    ("crossed-groups", f_crossed_groups, 2),
    ("contested-or-backed", f_contested_or_backed, 2),
    ("blocked-two-hop", f_blocked_two_hop, 3),
]


# ------------------------------------------------------------------ look-alike pairs
# Each returns (X, Y). One task has target X with decoy Y, its twin the reverse.

def o_regroup(c):
    a, b, d = c.atoms(3)
    return OR(AND(a, b), d), AND(a, OR(b, d))


def o_argument_order(c):
    x, y, z = c.pick(3)
    q, r = c.bins
    return AND(L(q, x, y), L(r, y, z)), AND(L(q, y, x), L(r, y, z))


def o_diagonal(c):
    x, y = c.pick(2)
    q, r = c.bins
    return (OR(AND(L(q, x, y), L(c.unary, x)), L(r, y, y)),
            OR(AND(L(q, x, x), L(c.unary, x)), L(r, y, y)))


def o_chain_middle(c):
    x, m, y = c.pick(3, 0.0)
    r = c.pred(2)
    return AND(L(r, x, "hub"), L(r, "hub", y)), AND(L(r, x, m), L(r, m, y))


def o_negation_place(c):
    a, b, d = c.atoms(3)
    return AND(a, NOT(b), d), AND(NOT(a), b, d)


def o_predicate_swap(c):
    x, y, z = c.pick(3)
    q, r = c.bins
    return (OR(AND(L(q, x, y), L(r, y, z)), L(c.unary, x)),
            OR(AND(L(r, x, y), L(q, y, z)), L(c.unary, x)))


def o_extra_conjunct(c):
    a, b, d = c.atoms(3)
    return AND(a, b, d), AND(a, b)


def o_extra_disjunct(c):
    a, b, d = c.atoms(3)
    return OR(a, b, d), OR(a, b)


def o_pairing_cnf(c):
    a, b, d, e = c.atoms(4)
    return AND(OR(a, b), OR(d, e)), AND(OR(a, d), OR(b, e))


def o_pairing_dnf(c):
    a, b, d, e = c.atoms(4)
    return OR(AND(a, b), AND(d, e)), OR(AND(a, d), AND(b, e))


def o_veto_scope(c):
    a, b, v = c.atoms(3)
    return AND(OR(a, b), NOT(v)), OR(a, AND(b, NOT(v)))


def o_connective(c):
    a, b, d = c.atoms(3)
    return AND(a, NOT(b), d), OR(a, NOT(b), d)


def o_veto_subject(c):
    x, y = c.pick(2)
    q, r = c.bins
    base = (L(q, x, y), L(r, y, "hub" if y != "hub" else x))
    return (AND(base[0], base[1], NOT(L(c.unary, x))),
            AND(base[0], base[1], NOT(L(c.unary, y))))


def o_dnf_versus_cnf(c):
    a, b, d, e = c.atoms(4)
    return OR(AND(a, b), AND(d, e)), AND(OR(a, b), OR(d, e))


def o_reverse_versus_self(c):
    x, y = c.pick(2)
    r = c.pred(2)
    return AND(L(r, x, y), NOT(L(r, y, x))), AND(L(r, x, y), NOT(L(r, x, x)))


def o_routes_versus_mix(c):
    x, m, n, y = c.pick(4, 0.4)
    q, r = c.bins
    a, b = L(q, x, m), L(r, m, y)
    d, e = L(q, x, n), L(r, n, y)
    return OR(AND(a, b), AND(d, e)), AND(OR(a, d), OR(b, e))


LOOKALIKES = [
    ("regrouped-connectives", o_regroup, 2),
    ("argument-order", o_argument_order, 3),
    ("repeated-versus-distinct-argument", o_diagonal, 2),
    ("chain-through-hub-versus-local", o_chain_middle, 3),
    ("negation-placement", o_negation_place, 2),
    ("predicate-swap", o_predicate_swap, 3),
    ("extra-conjunct", o_extra_conjunct, 2),
    ("extra-disjunct", o_extra_disjunct, 2),
    ("crossed-pairing-of-alternatives", o_pairing_cnf, 2),
    ("crossed-pairing-of-conjunctions", o_pairing_dnf, 2),
    ("veto-scope", o_veto_scope, 2),
    ("conjunction-versus-disjunction", o_connective, 2),
    ("veto-subject", o_veto_subject, 2),
    ("either-pair-versus-each-group", o_dnf_versus_cnf, 2),
    ("reverse-versus-self-veto", o_reverse_versus_self, 2),
    ("routes-versus-mixed-hops", o_routes_versus_mix, 4),
]


# ------------------------------------------------------------------ evidence

def universe(vocab, entities):
    out = []
    for p in vocab:
        for args in itertools.product(entities, repeat=ARITY[p]):
            out.append((p,) + args)
    return out


def set_bits(mask):
    out, i = [], 0
    while mask:
        if mask & 1:
            out.append(i)
        mask >>= 1
        i += 1
    return out


def make_evidence(rng, target, vocab, entities, n, profile=NORMAL, balance=True,
                  decoy=None, alias=None, require_cover=True, grow=True):
    """Choose n worlds from a random pool.

    First, worlds that separate the target from its neighbouring expressions are
    selected (with a decoy: at most a few worlds where decoy and target differ).
    The remaining places are filled at random, optionally balancing the target's
    status. `alias` = (copy, source) makes two atom columns identical.
    """
    atoms = universe(vocab, entities)
    raw = {a: rng.choices(STATUSES, weights=profile, k=POOL) for a in atoms}
    if alias:
        raw[alias[0]] = raw[alias[1]]
    cols = {}
    for a in atoms:
        s = o = 0
        for w, v in enumerate(raw[a]):
            if v in "TB":
                s |= 1 << w
            if v in "FB":
                o |= 1 << w
        cols[a] = (s, o)
    ts, to = evaluate(target, cols)

    def differs(e):
        s, o = evaluate(e, cols)
        return (s ^ ts) | (o ^ to)

    chosen = []
    taken = 0                      # bit mask of chosen worlds

    def take(w):
        nonlocal taken
        chosen.append(w)
        taken |= 1 << w

    decoy_diff, decoy_limit, decoy_used = 0, 0, 0
    if decoy is not None:
        decoy_diff = differs(decoy)
        where = set_bits(decoy_diff)
        if not where or POOL - len(where) < n:
            raise Retry("decoy not usable")
        decoy_limit = max(1, round(0.2 * n))
        for w in rng.sample(where, min(len(where), rng.randint(1, max(1, round(0.12 * n))))):
            take(w)
            decoy_used += 1

    mutants = list(structural_mutants(target))
    mutants += list(atom_mutants(target, vocab, entities))
    rng.shuffle(mutants)
    masks = [differs(m) for m in mutants]
    uncovered = 0
    for mask in masks:
        if not mask or mask & taken:
            continue               # equivalent / aliased, or already separated
        allowed = mask
        if decoy is not None and decoy_used >= decoy_limit:
            allowed &= ~decoy_diff
        cands = set_bits(allowed)
        if not cands or len(chosen) >= n:
            if len(chosen) >= n and grow and n < 48:
                n += 1
                if not cands:
                    uncovered += 1
                    continue
            else:
                uncovered += 1
                continue
        if decoy is not None:
            agreeing = [w for w in cands if not decoy_diff >> w & 1]
            cands = agreeing or cands
        w = rng.choice(cands)
        if decoy_diff >> w & 1:
            decoy_used += 1
        take(w)
    if require_cover and uncovered:
        raise Retry("neighbours not separated")

    buckets = {k: [] for k in STATUSES}
    free = [w for w in range(POOL) if not taken >> w & 1 and not decoy_diff >> w & 1]
    rng.shuffle(free)
    for w in free:
        s, o = ts >> w & 1, to >> w & 1
        buckets["TFBN"[{(1, 0): 0, (0, 1): 1, (1, 1): 2, (0, 0): 3}[(s, o)]]].append(w)
    while len(chosen) < n:
        if balance:
            live = [k for k in STATUSES if buckets[k]]
            if not live:
                raise Retry("pool exhausted")
            weights = [{"T": 0.4, "F": 0.3, "B": 0.15, "N": 0.15}[k] for k in live]
            take(buckets[rng.choices(live, weights=weights)[0]].pop())
        else:
            if not free:
                raise Retry("pool exhausted")
            w = free.pop()
            if not taken >> w & 1:
                take(w)
    rng.shuffle(chosen)

    # the target's status must vary in both bits
    for mask in (ts, to):
        vals = [mask >> w & 1 for w in chosen]
        if len(set(vals)) < 2:
            raise Retry("constant target")
    evidence = {a: "".join(raw[a][w] for w in chosen) for a in atoms}
    return n, evidence


# ------------------------------------------------------------------ tasks

def acceptable(target, limit=7):
    if not well_formed(target) or cost(target) > limit:
        raise Retry("ill formed or too large")
    if redundant(target):
        raise Retry("redundant operand")


def choose_max_size(rng, target):
    return rng.choice([m for m in (5, 6, 7) if m >= cost(target)])


def plan_shallow(rng):
    lit, neg = ("lit", False), ("lit", True)
    plan = []
    for label, shape, count in [
            ("single-atom", lit, 3),
            ("negated-atom", neg, 3),
            ("and-pair", ("and", (lit, lit)), 4),
            ("and-pair-one-negated", ("and", (lit, neg)), 4),
            ("or-pair", ("or", (lit, lit)), 4),
            ("or-pair-one-negated", ("or", (lit, neg)), 4),
            ("and-triple", ("and", (lit, lit, lit)), 5),
            ("or-triple", ("or", (lit, lit, lit)), 5)]:
        plan += [(label, lambda c, s=shape: from_shape(c, s), 2)] * count
    rng.shuffle(plan)
    return plan


def plan_deep(rng):
    plan = []
    for total in (6, 7):
        nested = [s for s in SHAPES[total] if shape_depth(s) >= 3]
        flat = [s for s in SHAPES[total] if shape_depth(s) < 3]
        rng.shuffle(nested)
        rng.shuffle(flat)
        merged = []
        for pair in itertools.zip_longest(nested, flat):
            merged += [s for s in pair if s is not None]
        for i in range(PER_STRATUM // 2):
            shape = merged[i % len(merged)]
            label = "cost%d-depth%d" % (total, shape_depth(shape))
            plan.append((label, lambda c, s=shape: from_shape(c, s), 2))
    rng.shuffle(plan)
    return plan


def shape_depth(s):
    return 1 if s[0] == "lit" else 1 + max(shape_depth(c) for c in s[1])


def cycle(table, count):
    return [table[i % len(table)] for i in range(count)]


def finish(rng, ctx, stratum, family, target, vocab, max_size, n, evidence):
    return {"stratum": stratum, "family": family, "target": target, "vocab": vocab,
            "locals": ctx.locals, "max_size": max_size, "n": n, "evidence": evidence}


def attempt_loop(seed, tag, build):
    for attempt in range(600):
        rng = random.Random("%s|%s|%d" % (seed, tag, attempt))
        try:
            return build(rng)
        except Retry:
            continue
    raise RuntimeError("could not build task " + tag)


def standard_task(seed, stratum, index, label, maker, min_local, rare):
    def build(rng):
        ctx = Ctx(rng, rare, min_local=min_local)
        target = maker(ctx)
        acceptable(target)
        vocab = ctx.vocab(target)
        n, ev = make_evidence(rng, target, vocab, ctx.entities, rng.randint(16, 48))
        family = label
        return finish(rng, ctx, stratum, family, target, vocab,
                      choose_max_size(rng, target), n, ev)
    return attempt_loop(seed, "%s|%d" % (stratum, index), build)


def overlap_pair(seed, pair_index, maker, min_local, rare):
    """One structure shared by both twins: entities, predicates, X, Y, vocabulary."""
    def build(rng):
        ctx = Ctx(rng, rare, min_local=min_local)
        pair = maker(ctx)
        acceptable(pair[0])
        acceptable(pair[1])
        if equivalent(*pair):
            raise Retry("sides equivalent")
        return ctx, pair, ctx.vocab(*pair)
    return attempt_loop(seed, "pair|%d" % pair_index, build)


def overlap_task(seed, index, label, structure, side):
    ctx, pair, vocab = structure
    target, decoy = pair[side], pair[1 - side]

    def build(rng):
        larger = target if cost(target) > cost(decoy) else decoy
        max_size = choose_max_size(rng, larger)
        n, ev = make_evidence(rng, target, vocab, ctx.entities, rng.randint(20, 48),
                              decoy=decoy, require_cover=False)
        task = finish(rng, ctx, "overlap", "lookalike:" + label, target, vocab, max_size, n, ev)
        task["decoy"] = decoy
        return task
    return attempt_loop(seed, "overlap|%d" % index, build)


def evidence_target(ctx):
    rng = ctx.rng
    total = rng.choice([3, 4, 4, 5, 5, 6, 6, 7])
    shapes = [s for s in SHAPES[total] if s[0] != "lit"]
    return from_shape(ctx, rng.choice(shapes))


def positive_siblings(e):
    """Pairs of un-negated atoms that are operands of one node."""
    if e[0] == "lit":
        return []
    lits = [c[2] for c in e[1] if c[0] == "lit" and not c[1]]
    out = list(itertools.combinations(lits, 2))
    for c in e[1]:
        out += positive_siblings(c)
    return out


def evidence_task(seed, index, condition, rare):
    def build(rng):
        ctx = Ctx(rng, rare, min_local=2)
        target = evidence_target(ctx)
        acceptable(target)
        vocab = ctx.vocab(target)
        extra = {}
        alias = None
        profile, balance, cover, grow = NORMAL, True, True, True
        n = rng.randint(16, 48)
        if condition == "heavily-contradictory":
            profile, balance, cover, grow = CONTRADICTORY, False, False, False
        elif condition == "heavily-incomplete":
            profile, balance, cover, grow = INCOMPLETE, False, False, False
        elif condition == "only-contradictory-or-absent":
            profile, balance, cover, grow = NO_CLEAN, False, False, False
        elif condition == "few-worlds":
            n, cover, grow = rng.randint(8, 10), False, False
        elif condition == "aliased-outside-atom":
            # an atom outside the target is observationally equal to one inside
            inside = atoms_of(target)
            source = rng.choice(inside)
            twins = [a for a in universe(vocab, ctx.entities)
                     if a not in inside and len(a) == len(source)
                     and any(x == y for x, y in zip(a[1:], source[1:]))]
            if not twins:
                raise Retry("no twin atom")
            copy = rng.choice(twins)
            alias = (copy, source)
            extra["alias"] = alias
        elif condition == "aliased-operands":
            # two sibling operands are equal, so dropping one changes nothing
            pairs = positive_siblings(target)
            if not pairs:
                raise Retry("no sibling atoms")
            a, b = rng.choice(pairs)
            alias = (b, a)
            extra["alias"] = alias
        n, ev = make_evidence(rng, target, vocab, ctx.entities, n, profile=profile,
                              balance=balance, alias=alias, require_cover=cover, grow=grow)
        task = finish(rng, ctx, "evidence", condition, target, vocab,
                      choose_max_size(rng, target), n, ev)
        task.update(extra)
        return task
    return attempt_loop(seed, "evidence|%d" % index, build)


def rare_slots(seed, stratum, eligible):
    rng = random.Random("%s|rare|%s" % (seed, stratum))
    return rng.sample(eligible, RARE_PER_STRATUM)


def build_tasks(seed):
    """Return the task list; entities are still placeholders."""
    tasks = []

    for stratum, plan in [
            ("shallow", plan_shallow(random.Random("%s|plan|shallow" % seed))),
            ("deep", plan_deep(random.Random("%s|plan|deep" % seed))),
            ("computation", cycle(COMPUTATIONS, PER_STRATUM)),
            ("families", cycle(FAMILIES, PER_STRATUM))]:
        # for fixed templates, only those able to host U or V are eligible
        if stratum in ("shallow", "deep"):
            rare = rare_slots(seed, stratum, list(range(PER_STRATUM)))
        else:
            rare = rare_slots(seed, stratum, hosting_slots(seed, plan))
        for i, (label, maker, min_local) in enumerate(plan):
            tasks.append(standard_task(seed, stratum, i, label, maker, min_local, i in rare))

    # 16 twin pairs; two of them use U or V, giving the 4 rare tasks
    rare_pairs = random.Random("%s|rare|overlap" % seed).sample(
        range(len(LOOKALIKES)), RARE_PER_STRATUM // 2)
    for p, (label, maker, min_local) in enumerate(LOOKALIKES):
        structure = overlap_pair(seed, p, maker, min_local, p in rare_pairs)
        for side in (0, 1):
            tasks.append(overlap_task(seed, 2 * p + side, label, structure, side))

    conditions = (["heavily-contradictory"] * 6 + ["heavily-incomplete"] * 6 +
                  ["few-worlds"] * 6 + ["aliased-outside-atom"] * 6 +
                  ["aliased-operands"] * 4 + ["only-contradictory-or-absent"] * 4)
    rare = rare_slots(seed, "evidence", list(range(PER_STRATUM)))
    for i, condition in enumerate(conditions):
        tasks.append(evidence_task(seed, i, condition, i in rare))
    return tasks


def hosting_slots(seed, plan):
    """Plan positions whose template can contain U or V."""
    out = []
    for i, (label, maker, min_local) in enumerate(plan):
        for trial in range(40):
            rng = random.Random("%s|host|%s|%d" % (seed, label, trial))
            ctx = Ctx(rng, True, min_local=min_local)
            try:
                ctx.vocab(maker(ctx))
            except Retry:
                continue
            out.append(i)
            break
    return out


def generate(seed):
    """Return (lines, meta). Lines are the JSON objects of the output file."""
    tasks = build_tasks(seed)
    pool = local_name_pool(random.Random("%s|names" % seed))
    lines, meta, counts = [], [], {}
    for t in tasks:
        stratum = t["stratum"]
        number = counts.get(stratum, 0)
        counts[stratum] = number + 1
        table = {"hub": "hub"}
        for ph in t["locals"]:
            table[ph] = pool.pop()
        entities = ["hub"] + [table[p] for p in t["locals"]]

        def key(atom):
            return " ".join((atom[0],) + tuple(table[a] for a in atom[1:]))

        rng = random.Random("%s|order|%s|%d" % (seed, stratum, number))
        target = shuffled(rename(t["target"], table.__getitem__), rng)
        evidence = {key(a): v for a, v in t["evidence"].items()}
        task_id = "%s-%02d" % (stratum, number)
        lines.append({
            "id": task_id,
            "stratum": stratum,
            "family": t["family"],
            "predicates": t["vocab"],
            "entities": entities,
            "max_size": t["max_size"],
            "target": to_json(target),
            "worlds": t["n"],
            "evidence": evidence,
        })
        info = {"id": task_id}
        if "decoy" in t:
            info["decoy"] = to_json(rename(t["decoy"], table.__getitem__))
        if "alias" in t:
            info["alias"] = [key(t["alias"][0]), key(t["alias"][1])]
        meta.append(info)
    return lines, meta


def render(lines):
    return "".join(json.dumps(x, separators=(",", ":")) + "\n" for x in lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    lines, _ = generate(args.seed)
    with open(args.out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(render(lines))
    print("wrote %d tasks to %s" % (len(lines), args.out))


if __name__ == "__main__":
    main()
