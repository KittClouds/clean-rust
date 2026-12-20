#!/usr/bin/env python3
"""Deterministic development population for GR-00 SISA-K0 v02 (Python standard library only).

Generates typed programs over a fixed registry: admissions, assertions, nested quantifiers over
entity, u64 and bool domains, FIND, budgets, historical generations, and deliberately invalid
expressions. Each fixture also carries metamorphic pairs (ASK ids `mxa-*` / `mxb-*`) whose
statuses must agree. Randomness comes from an explicit 64-bit LCG, so the output is reproducible.

Usage: python -I gen_population_v02.py <out-file> <fixture-count> <seed>
This population is DEVELOPMENT evidence. It is not the terminal population, which stays sealed.
"""

import sys

MULT = 6364136223846793005
INC = 1442695040888963407
MASK = (1 << 64) - 1


class Lcg:
    def __init__(self, seed):
        self.state = seed & MASK

    def next(self):
        self.state = (self.state * MULT + INC) & MASK
        return self.state >> 33

    def below(self, n):
        return self.next() % n

    def pick(self, items):
        return items[self.below(len(items))]

    def chance(self, num, den):
        return self.below(den) < num


ENTITIES = ["e0", "e1", "e2", "e3", "e4", "e5"]
PEOPLE = ["e0", "e1", "e2", "e3"]
THINGS = ["e2", "e3", "e4", "e5"]
DOMAINS = {
    # name: (member type, complete, members)
    "people": ("entity", True, PEOPLE),
    "things": ("entity", False, THINGS),
    "nobody": ("entity", True, []),
    "unseen": ("entity", False, []),
    "vals": ("u64", True, ["1", "2", "3"]),
    "bools": ("bool", True, ["true", "false"]),
}
ENTITY_DOMAINS = ["people", "things", "nobody", "unseen"]
PREDICATES = {
    # key: list of (role, type)
    "P@1": [("a", "entity"), ("b", "entity")],
    "Q@1": [("who", "entity"), ("amount", "u64")],
    "R@1": [("x", "entity"), ("y", "entity"), ("flag", "bool")],
}


class Gen:
    def __init__(self, rng):
        self.rng = rng
        self.counter = 0

    def fresh(self, prefix):
        self.counter += 1
        return "%s%d" % (prefix, self.counter)

    def literal(self, ty):
        if ty == "entity":
            return "(ref %s)" % self.rng.pick(ENTITIES)
        if ty == "u64":
            return "(value u64 %d)" % self.rng.pick([1, 2, 3, 7])
        if ty == "bool":
            return "(value bool %s)" % self.rng.pick(["true", "false"])
        raise ValueError(ty)

    def term(self, ty, scope):
        choices = [v for (v, t) in scope if t == ty]
        if choices and self.rng.chance(2, 3):
            return "$" + self.rng.pick(choices)
        return self.literal(ty)

    def atom(self, scope):
        key = self.rng.pick(list(PREDICATES.keys()))
        roles = PREDICATES[key]
        pairs = " ".join("(%s %s)" % (r, self.term(t, scope)) for r, t in roles)
        return "(rel %s %s)" % (key, pairs)

    def prop(self, depth, scope):
        r = self.rng.below(100)
        if depth <= 0 or r < 30:
            if self.rng.chance(1, 12):
                return self.rng.pick(["true", "false"])
            if self.rng.chance(1, 8):
                return "(type %s Owner)" % self.term("entity", scope)
            if self.rng.chance(1, 6):
                ty = self.rng.pick(["entity", "u64"])
                return "(equal %s %s)" % (self.term(ty, scope), self.term(ty, scope))
            return self.atom(scope)
        if r < 45:
            return "(not %s)" % self.prop(depth - 1, scope)
        if r < 70:
            op = self.rng.pick(["and", "or"])
            n = 2 + self.rng.below(2)
            return "(%s %s)" % (op, " ".join(self.prop(depth - 1, scope) for _ in range(n)))
        var = self.fresh("v")
        if self.rng.chance(1, 6):
            dom = self.rng.pick(["vals", "bools"])
            ty = DOMAINS[dom][0]
        else:
            dom = self.rng.pick(ENTITY_DOMAINS)
            ty = "entity"
        op = self.rng.pick(["exists", "forall"])
        body = self.prop(depth - 1, scope + [(var, ty)])
        return "(%s $%s %s %s)" % (op, var, dom, body)

    def invalid(self):
        """Deliberately invalid expressions, each recording one outcome."""
        return self.rng.pick([
            "(rel P@1 (a (ref e0)))",
            "(rel P@1 (a (ref e0)) (b (value u64 1)))",
            "(rel P@1 (a (ref e0)) (b (ref e1)) (c (ref e1)))",
            "(rel P@1 (a (ref e0)) (a (ref e1)) (b (ref e1)))",
            "(rel NOPE@1 (a (ref e0)))",
            "(exists $x people (rel P@1 (a $y) (b (ref e0))))",
            "(exists $x nobody (equal $x (value u64 1)))",
            "(equal (ref e0) (value i64 0))",
            "(and true)",
            "(believes (ref e0) true)",
            "(exists $x ghost true)",
            "(type (value u64 1) Owner)",
            "(not (ref e0))",
            "(equal (value i64 -0) (value i64 0))",
            "(rel Q@1 (who (ref e0)) (amount (ref e1)))",
        ])


def assert_block(gen, lines, ctx):
    p = gen.prop(3, [])
    lines.append("ASSERT %s %s" % (ctx, p))
    return p


def fixture(gen, idx):
    rng = gen.rng
    lines = ["FIXTURE dev-%03d" % idx]
    for e in ENTITIES:
        lines.append("ENTITY " + e)
    lines.append("CONCEPT Owner")
    lines.append("PREDICATE P 1 a:entity b:entity")
    lines.append("PREDICATE Q 1 who:entity amount:u64")
    lines.append("PREDICATE R 1 x:entity y:entity flag:bool")
    for name, (ty, complete, members) in DOMAINS.items():
        if ty == "entity":
            mem = " ".join(members)
        elif ty == "u64":
            mem = " ".join("u64:" + m for m in members)
        else:
            mem = " ".join("bool:" + m for m in members)
        lines.append("DOMAIN ctx %s %s %s %s" % (name, ty, "complete" if complete else "incomplete", mem))
    lines.append("PUBLISH")
    generation = 1
    assertions = []
    receipts = []
    for step in range(28):
        r = rng.below(100)
        if r < 12:
            p = gen.prop(3, [])
            lines.append("ASSERT ctx %s" % p)
            assertions.append(("A%d" % (len(assertions) + 1), p))
        elif r < 26:
            key = rng.pick(list(PREDICATES.keys()))
            atom = "(rel %s %s)" % (key, " ".join(
                "(%s %s)" % (role, gen.literal(ty)) for role, ty in PREDICATES[key]))
            rid = gen.fresh("r")
            pol = rng.pick(["positive", "negative"])
            if assertions and rng.chance(1, 3):
                aid, ap = rng.pick(assertions)
                src = "assertion:" + aid
                if rng.chance(1, 2):
                    atom = ap
            else:
                src = "owner:curator"
            if rng.chance(1, 10) and receipts:
                rid = rng.pick(receipts)
            receipts.append(rid)
            lines.append("ADMIT ctx %s %s %s %s" % (rid, pol, atom, src))
            if rng.chance(1, 4):
                # Deliberate contradiction: the same atom with the opposite polarity, owner-sourced.
                other = "negative" if pol == "positive" else "positive"
                crid = gen.fresh("c")
                receipts.append(crid)
                lines.append("ADMIT ctx %s %s %s owner:auditor" % (crid, other, atom))
        elif r < 60:
            qid = gen.fresh("q")
            budget = rng.pick(["", "", "", "budget=3", "budget=12", "budget=60", "budget=1000000"])
            p = gen.prop(4, [])
            pre = " ".join(t for t in ["ASK", qid, "ctx", "@%d" % generation, budget] if t)
            lines.append("%s %s" % (pre, p))
            if rng.chance(1, 3):
                # Metamorphic pair: swapping the operands of AND or OR must not change the status.
                a = gen.prop(2, [])
                b = gen.prop(2, [])
                op = rng.pick(["and", "or"])
                lines.append("ASK mxa-%s ctx @%d (%s %s %s)" % (qid, generation, op, a, b))
                lines.append("ASK mxb-%s ctx @%d (%s %s %s)" % (qid, generation, op, b, a))
        elif r < 72:
            dom = rng.pick(["people", "things", "nobody", "unseen", "vals"])
            ty = DOMAINS[dom][0]
            body = gen.prop(2, [("x", ty)])
            qid = gen.fresh("f")
            budget = rng.pick(["", "", "budget=4", "budget=20"])
            pre = " ".join(t for t in ["FIND", qid, "ctx", "@%d" % generation, budget] if t)
            lines.append("%s (find $x %s %s)" % (pre, dom, body))
        elif r < 80:
            lines.append("ASK bad-%s ctx @%d %s" % (gen.fresh("i"), generation, gen.invalid()))
        elif r < 85:
            lines.append("ASK past-%s ctx @%d %s" % (gen.fresh("g"), max(0, generation - 1), gen.prop(2, [])))
        elif r < 90 and generation < 3:
            lines.append("ENTITY e%d" % (6 + generation))
            lines.append("PUBLISH")
            generation += 1
        elif rng.chance(1, 5):
            lines.append("ASK fut-%s ctx @%d true" % (gen.fresh("u"), generation + 3))
        else:
            qid = gen.fresh("z")
            lines.append("ASK %s ctx @%d %s" % (qid, generation, gen.prop(3, [])))
    return lines


def main(argv):
    if len(argv) != 4:
        sys.stderr.write("usage: gen_population_v02.py <out-file> <fixture-count> <seed>\n")
        return 2
    out, count, seed = argv[1], int(argv[2]), int(argv[3])
    rng = Lcg(seed)
    gen = Gen(rng)
    blocks = []
    for i in range(count):
        blocks.append("\n".join(fixture(gen, i)))
    with open(out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("# GR-00 SISA-K0 v02 development population. Generated, do not edit.\n")
        fh.write("# seed=%d fixtures=%d\n" % (seed, count))
        fh.write("\n\n".join(blocks))
        fh.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
