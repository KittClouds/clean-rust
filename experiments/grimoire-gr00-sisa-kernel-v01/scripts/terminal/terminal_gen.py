#!/usr/bin/env python3
"""GR-00 terminal population generator and expected-result oracle (standard library only).

Written from the specification packet and owner decisions B1 to B5, not from any evaluator.
The oracle predicts statuses, step counts, snapshots, FIND classes and error class/code. It does
not predict identity digests; those are compared between implementations.

Usage: python -I terminal_gen.py <seed> <out-dir>
"""
import hashlib
import json
import pathlib
import random
import sys

STRATA = [("atoms", 1500), ("logic", 1500), ("quant", 2000), ("context", 1500),
          ("find", 1500), ("identity", 1000), ("budget", 1000)]
INVALID_TOTAL = 2000
META_TOTAL = 2000
FORMAT_FILES = 60
RESERVED = ("event at during before after believes knows knows_answer reports possible necessary "
            "hypothesize add remove replace sequence let if request implies count causes permitted "
            "resolve property").split()

UNKNOWN, SUPPORTED, REFUTED, BOTH = (False, False), (True, False), (False, True), (True, True)
NAME = {UNKNOWN: "UNKNOWN", SUPPORTED: "SUPPORTED", REFUTED: "REFUTED", BOTH: "BOTH"}


# ---------------------------------------------------------------- terms and text
# term: ('var', name) | ('ref', entity) | ('val', kind, text)
# prop: ('true',) ('false',) ('rel', key, [(role, term)]) ('type', term, concept) ('equal', t, t)
#       ('not', p) ('and', [p]) ('or', [p]) ('exists'|'forall', var, domain, p)

def term_text(t):
    if t[0] == "var":
        return t[1]
    if t[0] == "ref":
        return f"(ref {t[1]})"
    return f"(value {t[1]} {t[2]})"


def text(p):
    k = p[0]
    if k in ("true", "false"):
        return k
    if k == "rel":
        return "(rel " + p[1] + "".join(f" ({r} {term_text(t)})" for r, t in p[2]) + ")"
    if k == "type":
        return f"(type {term_text(p[1])} {p[2]})"
    if k == "equal":
        return f"(equal {term_text(p[1])} {term_text(p[2])})"
    if k == "not":
        return f"(not {text(p[1])})"
    if k in ("and", "or"):
        return f"({k} " + " ".join(text(q) for q in p[1]) + ")"
    return f"({k} {p[1]} {p[2]} {text(p[3])})"


# ---------------------------------------------------------------- canonical form
def cterm(t, env):
    if t[0] == "var":
        return f"(var {env.index(t[1])})"
    return term_text(t)


def canon(p, env=()):
    """Return (encoding, canonical tree). env lists binder names, innermost first."""
    env = list(env)
    k = p[0]
    if k in ("true", "false"):
        return k, p
    if k == "rel":
        b = sorted(p[2], key=lambda x: x[0].encode())
        return "(rel " + p[1] + "".join(f" ({r} {cterm(t, env)})" for r, t in b) + ")", ("rel", p[1], b)
    if k == "type":
        return f"(type {cterm(p[1], env)} {p[2]})", p
    if k == "equal":
        return f"(equal {cterm(p[1], env)} {cterm(p[2], env)})", p
    if k == "not":
        e, q = canon(p[1], env)
        return f"(not {e})", ("not", q)
    if k in ("and", "or"):
        ops = {}
        stack = list(p[1])
        while stack:
            q = stack.pop(0)
            if q[0] == k:
                stack = list(q[1]) + stack
                continue
            e, c = canon(q, env)
            if c[0] == k:
                stack = list(c[1]) + stack
                continue
            ops[e] = c
        keys = sorted(ops, key=lambda s: s.encode())
        if len(keys) == 1:
            return keys[0], ops[keys[0]]
        return f"({k} " + " ".join(keys) + ")", (k, [ops[x] for x in keys])
    e, q = canon(p[3], [p[1]] + env)
    return f"({k} {p[2]} {e})", (k, p[1], p[2], q)


# ---------------------------------------------------------------- world and oracle
def member_key(kind, token):
    if kind == "entity":
        return token.encode()
    v = token.split(":", 1)[1]
    if kind == "bool":
        return v == "true"
    if kind in ("i64", "u64"):
        return int(v)
    return b"" if v == "empty" else bytes.fromhex(v)


def member_term(kind, token):
    return ("ref", token) if kind == "entity" else ("val", kind, token.split(":", 1)[1])


class World:
    """One fixture block: declarations, evidence and the ground truth the oracle needs."""

    def __init__(self, rng, fid):
        self.rng, self.fid = rng, fid
        self.lines = [f"FIXTURE {fid}"]
        self.entities = [f"e{fid}_{i}" for i in range(rng.randint(4, 6))]
        self.concepts = [f"C{fid}_{i}" for i in range(2)]
        self.preds = {}
        for name, roles in [("N", []), ("U", ["a:entity"]), ("R", ["x:entity", "y:entity"]),
                            ("T", ["x:entity", "n:u64", "flag:bool"]), ("S", ["s:str", "i:i64"]),
                            ("H", [f"r{i}:entity" for i in range(rng.randint(3, 5))]),
                            ("O", ["owner:entity", "property:entity"])]:
            self.preds[f"{name}{fid}@1"] = [tuple(r.split(":")) for r in roles]
        self.contexts = [f"c{i}" for i in range(3)]
        self.domains = {}  # (ctx, id) -> (kind, complete, ordered tokens)
        self.evidence = {c: {} for c in self.contexts}
        self.sequence = {c: 0 for c in self.contexts}
        self.generation = 0
        self.ops = 0
        self.literals = {"bool": ["true", "false"], "u64": ["0", "2", "9", "10", "18446744073709551615"],
                         "i64": ["-9223372036854775808", "-10", "-2", "0", "3"],
                         "str": ["empty", "00", "61", "6161", "c3a9"]}
        self.declare()
        self.admit_random()

    def declare(self):
        out = self.lines
        out += [f"ENTITY {e}" for e in self.entities]
        out += [f"CONCEPT {c}" for c in self.concepts]
        for key, roles in self.preds.items():
            name, ver = key.split("@")
            shuffled = roles[:]
            self.rng.shuffle(shuffled)
            out.append(f"PREDICATE {name} {ver}" + "".join(f" {r}:{t}" for r, t in shuffled))
        for ctx in self.contexts:
            self.domain(ctx, "all", "entity", True, self.entities)
            self.domain(ctx, "some", "entity", False, self.rng.sample(self.entities, 3))
            self.domain(ctx, "none", "entity", True, [])
            self.domain(ctx, "open", "entity", False, [])
            for kind in ("bool", "u64", "i64", "str"):
                vals = self.rng.sample(self.literals[kind], min(len(self.literals[kind]), self.rng.randint(2, 4)))
                self.domain(ctx, f"d{kind}", kind, self.rng.random() < 0.6, [f"{kind}:{v}" for v in vals])
        out.append("PUBLISH")
        self.generation = 1

    def domain(self, ctx, name, kind, complete, members):
        raw = list(members)
        self.rng.shuffle(raw)
        self.lines.append(f"DOMAIN {ctx} {name} {kind} {'complete' if complete else 'incomplete'}"
                          + "".join(" " + m for m in raw))
        self.domains[(ctx, name)] = (kind, complete, sorted(raw, key=lambda m: member_key(kind, m)))

    def next_op(self, prefix):
        self.ops += 1
        return f"{prefix}{self.ops}"

    # -- evidence
    def ground_atom(self):
        key = self.rng.choice(list(self.preds) + [None])
        if key is None:
            return ("type", ("ref", self.rng.choice(self.entities[:3])), self.rng.choice(self.concepts))
        binds = []
        for r, t in self.preds[key]:
            binds.append((r, ("ref", self.rng.choice(self.entities[:3])) if t == "entity"
                          else ("val", t, self.rng.choice(self.literals[t][:2]))))
        self.rng.shuffle(binds)
        return ("rel", key, binds)

    def admit(self, ctx, atom, positive, receipt=None, source="owner:gen"):
        rid = receipt or self.next_op("r")
        self.lines.append(f"ADMIT {ctx} {rid} {'positive' if positive else 'negative'} {text(atom)} {source}")
        self.sequence[ctx] += 1
        slot = self.evidence[ctx].setdefault(canon(atom)[0], [False, False])
        slot[0 if positive else 1] = True
        return rid

    def admit_random(self):
        for ctx in self.contexts:
            for _ in range(self.rng.randint(18, 30)):
                atom = self.ground_atom()
                mode = self.rng.random()
                self.admit(ctx, atom, mode < 0.55)
                if mode > 0.8:
                    self.admit(ctx, atom, True)

    # -- oracle
    def ground(self, atom, env):
        def g(t):
            return env[t[1]] if t[0] == "var" else t
        if atom[0] == "rel":
            return ("rel", atom[1], [(r, g(t)) for r, t in atom[2]])
        return ("type", g(atom[1]), atom[2])

    def evaluate(self, ctx, p, env, meter):
        """p is a canonical tree. meter is [steps, budget]; raises Exhausted."""
        def step(n=1):
            for _ in range(n):
                if meter[0] >= meter[1]:
                    raise Exhausted
                meter[0] += 1
        k = p[0]
        step()
        if k == "true":
            return SUPPORTED
        if k == "false":
            return REFUTED
        if k in ("rel", "type"):
            # terms are not charged (step-accounting decision, ambiguity item 67)
            slot = self.evidence[ctx].get(canon(self.ground(p, env))[0], [False, False])
            return (slot[0], slot[1])
        if k == "equal":
            a, b = (env[t[1]] if t[0] == "var" else t for t in (p[1], p[2]))
            return SUPPORTED if a == b else REFUTED
        if k == "not":
            v = self.evaluate(ctx, p[1], env, meter)
            return (v[1], v[0])
        if k in ("and", "or"):
            vs = [self.evaluate(ctx, q, env, meter) for q in p[1]]
            if k == "and":
                return (all(v[0] for v in vs), any(v[1] for v in vs))
            return (any(v[0] for v in vs), all(v[1] for v in vs))
        kind, complete, members = self.domains[(ctx, p[2])]
        vs = []
        for m in members:
            step()
            vs.append(self.evaluate(ctx, p[3], {**env, p[1]: member_term(kind, m)}, meter))
        if k == "exists":
            return (any(v[0] for v in vs), complete and all(v[1] for v in vs))
        return (complete and all(v[0] for v in vs), any(v[1] for v in vs))

    def snapshot(self, ctx, gen):
        return f"ctx:{ctx};registry:{gen};evidence:{self.sequence[ctx]};domain:{gen}"

    def ask(self, ctx, p, budget=None, prefix="q", surface=None):
        op = self.next_op(prefix)
        meter = [0, 1_000_000 if budget is None else budget]
        try:
            v = self.evaluate(ctx, canon(p)[1], {}, meter)
            exp = {"op": "ASK", "completion": "COMPLETE", "status": NAME[v], "steps": meter[0],
                   "snapshot": self.snapshot(ctx, self.generation)}
        except Exhausted:
            exp = {"op": "ASK", "completion": "INCOMPLETE", "steps": meter[0]}
        b = "" if budget is None else f" budget={budget}"
        self.lines.append(f"ASK {op} {ctx} @{self.generation}{b} {surface or text(p)}")
        return op, exp

    def find(self, ctx, var, dom, body, budget=None, prefix="f"):
        op = self.next_op(prefix)
        kind, complete, members = self.domains[(ctx, dom)]
        meter = [0, 1_000_000 if budget is None else budget]
        tree = canon(body, [var])[1]
        classes, nxt = [], None
        for m in members:
            try:
                if meter[0] >= meter[1]:
                    raise Exhausted
                meter[0] += 1
                v = self.evaluate(ctx, tree, {var: member_term(kind, m)}, meter)
                classes.append(f"{m}={NAME[v]}")
            except Exhausted:
                nxt = m
                break
        exp = {"op": "FIND", "completion": "COMPLETE" if nxt is None else "INCOMPLETE",
               "domain": "complete" if complete else "incomplete", "steps": meter[0],
               "classes": ",".join(classes), "next": nxt, "snapshot": self.snapshot(ctx, self.generation)}
        b = "" if budget is None else f" budget={budget}"
        self.lines.append(f"FIND {op} {ctx} @{self.generation}{b} (find {var} {dom} {text(body)})")
        return op, exp


class Exhausted(Exception):
    pass


# ---------------------------------------------------------------- random expressions
class Maker:
    def __init__(self, rng, world):
        self.rng, self.w = rng, world

    def term(self, kind, scope):
        vars_ = [v for v, k in scope if k == kind]
        if vars_ and self.rng.random() < 0.7:
            return ("var", self.rng.choice(vars_))
        if kind == "entity":
            pool = self.w.entities[:3] if self.rng.random() < 0.8 else self.w.entities
            return ("ref", self.rng.choice(pool))
        pool = self.w.literals[kind]
        return ("val", kind, self.rng.choice(pool[:2] if self.rng.random() < 0.7 else pool))

    def atom(self, scope=()):
        r = self.rng.random()
        if r < 0.04:
            return (self.rng.choice(["true", "false"]),)
        if r < 0.18:
            kind = self.rng.choice(["entity", "entity", "bool", "u64", "i64", "str"])
            return ("equal", self.term(kind, scope), self.term(kind, scope))
        if r < 0.30:
            return ("type", self.term("entity", scope), self.rng.choice(self.w.concepts))
        key = self.rng.choice(list(self.w.preds))
        binds = [(role, self.term(t, scope)) for role, t in self.w.preds[key]]
        self.rng.shuffle(binds)
        return ("rel", key, binds)

    def boolean(self, depth, scope=()):
        if depth <= 0:
            return self.atom(scope)
        r = self.rng.random()
        if r < 0.2:
            return self.atom(scope)
        if r < 0.4:
            return ("not", self.boolean(depth - 1, scope))
        return (self.rng.choice(["and", "or"]),
                [self.boolean(depth - 1, scope) for _ in range(self.rng.randint(2, 3))])

    def quantified(self, depth, scope=()):
        ctx_domains = ["all", "some", "none", "open", "dbool", "du64", "di64", "dstr"]
        dom = self.rng.choice(ctx_domains[:2] * 3 + ctx_domains)
        kind = self.w.domains[("c0", dom)][0]
        var = self.rng.choice(["$x", "$y", "$z", "$w"])
        inner = [(v, k) for v, k in scope if v != var] + [(var, kind)]
        if depth > 1 and self.rng.random() < 0.55:
            body = self.quantified(depth - 1, inner)
            if self.rng.random() < 0.5:
                body = ("and", [body, self.boolean(1, inner)])
        else:
            body = self.boolean(2, inner)
        return (self.rng.choice(["exists", "forall"]), var, dom, body)


def program_for(stratum, mk, w, rng, ctx):
    """Return (kind, args) for one candidate program of a stratum."""
    if stratum == "atoms":
        a = mk.atom()
        return ("ask", a if rng.random() < 0.7 else ("not", a), None)
    if stratum == "logic":
        return ("ask", mk.boolean(3), None)
    if stratum == "quant":
        return ("ask", mk.quantified(3), None)
    if stratum == "context":
        return ("ask", mk.boolean(2) if rng.random() < 0.6 else mk.quantified(2), None)
    if stratum == "identity":
        base = mk.boolean(2) if rng.random() < 0.5 else mk.quantified(2)
        other = mk.boolean(2)
        return ("ask", (rng.choice(["and", "or"]), [base, other, base]), None)
    if stratum == "find":
        dom = rng.choice(["all", "all", "some", "none", "open", "dbool", "du64", "di64", "dstr"])
        kind = w.domains[(ctx, dom)][0]
        scope = [("$f", kind)]
        body = mk.boolean(2, scope) if rng.random() < 0.7 else mk.quantified(2, scope)
        return ("find", ("$f", dom, body), None)
    if rng.random() < 0.4:
        dom = rng.choice(["all", "du64", "dstr", "some"])
        body = mk.boolean(2, [("$f", w.domains[(ctx, dom)][0])])
        return ("find", ("$f", dom, body), rng.randint(0, 30))
    return ("ask", mk.quantified(3), rng.randint(0, 60))


def make_valid(rng):
    seen, files, expects, counts = set(), [], {}, {s: 0 for s, _ in STRATA}
    block = 0
    remaining = dict(STRATA)
    while any(remaining.values()):
        block += 1
        w = World(rng, f"v{block}")
        mk = Maker(rng, w)
        for stratum, total in STRATA:
            quota = min(remaining[stratum], max(1, total // 220))
            tries = 0
            while quota and tries < 400:
                tries += 1
                ctx = rng.choice(w.contexts)
                kind, arg, budget = program_for(stratum, mk, w, rng, ctx)
                key = canon(arg)[0] if kind == "ask" else f"(find {arg[1]} {canon(arg[2], [arg[0]])[0]})"
                if key in seen:
                    continue
                seen.add(key)
                op, exp = (w.ask(ctx, arg, budget) if kind == "ask" else w.find(ctx, *arg, budget=budget))
                expects[f"{w.fid}\t{op}"] = exp
                counts[stratum] += 1
                quota -= 1
                remaining[stratum] -= 1
                if stratum == "context":
                    for other in w.contexts:  # same program in the other contexts: extra, not counted
                        if other != ctx:
                            op2, exp2 = w.ask(other, arg, prefix="x")
                            expects[f"{w.fid}\t{op2}"] = exp2
        if block % 3 == 0:  # new generation, historical generation stays queryable
            w.lines.append(f"ENTITY late{w.fid}")
            w.lines.append("PUBLISH")
            w.generation = 2
            old = w.generation
            for g in (1, 2):
                w.generation = g
                op, exp = w.ask("c0", mk.boolean(2), prefix="g")
                expects[f"{w.fid}\t{op}"] = exp
            w.generation = old
        files.append("\n".join(w.lines))
    return "\n".join(files) + "\n", expects, counts


# ---------------------------------------------------------------- invalid programs
def faulty(rng, w, mk, kind):
    """Return (expression text, class, code) with exactly one fault."""
    e = w.entities[0]
    pr = [k for k in w.preds if k.startswith("R")][0]
    good = f"(x (ref {e})) (y (ref {e}))"
    table = {
        "unknown_entity": (f"(equal (ref nobody{w.ops}) (ref {e}))", "InvalidExpression", "UNKNOWN_ENTITY"),
        "unknown_concept": (f"(type (ref {e}) Nc{w.ops})", "InvalidExpression", "UNKNOWN_CONCEPT"),
        "unknown_predicate": (f"(rel {pr.split('@')[0]}@{7 + w.ops} {good})", "InvalidExpression", "UNKNOWN_PREDICATE"),
        "unknown_domain": (f"(exists $q nodom{w.ops} true)", "InvalidExpression", "UNKNOWN_DOMAIN"),
        "unbound": (f"(equal $free{w.ops} (ref {e}))", "ScopeViolation", "UNBOUND_VARIABLE"),
        "role_type": (f"(rel {pr} (x (value u64 {w.ops})) (y (ref {e})))", "TypeMismatch", "ROLE_TYPE"),
        "equal_types": (f"(equal (ref {e}) (value u64 {w.ops}))", "TypeMismatch", "EQUAL_TYPES"),
        "term_as_prop": (f"(not (value u64 {w.ops}))", "TypeMismatch", "TYPE_TERM"),
        "duplicate_role": (f"(rel {pr} {good} (x (ref {e})))", "InvalidExpression", "DUPLICATE_ROLE"),
        "undeclared_role": (f"(rel {pr} {good} (z{w.ops} (ref {e})))", "InvalidExpression", "UNDECLARED_ROLE"),
        "missing_role": (f"(rel {pr} (x (ref {rng.choice(w.entities)})))", "InvalidExpression", "MISSING_ROLE"),
        "arity": (f"({rng.choice(['and', 'or'])} {text(mk.atom())})", "InvalidExpression", "ARITY"),
        "unknown_head": (f"(zzz{w.ops} true)", "InvalidExpression", "SYNTAX"),
        "bare_reserved": (f"(not {rng.choice(RESERVED)})", "InvalidExpression", "SYNTAX"),
        "bad_identifier": (f"(equal (ref b!{w.ops}) (ref {e}))", "InvalidExpression", "BAD_IDENTIFIER"),
        "bad_literal": (f"(equal (value u64 0{w.ops}) (value u64 1))", "InvalidExpression", "BAD_LITERAL"),
        "bad_utf8": (f"(equal (value str ff{w.ops % 90 + 10}) (value str 61))", "InvalidExpression", "BAD_UTF8"),
        "long_literal": (f"(equal (value str {'61' * (257 + w.ops % 40)}) (value str 61))", "ResourceLimit", "LITERAL"),
        "long_identifier": (f"(equal (ref {'a' * (65 + w.ops % 40)}) (ref {e}))", "ResourceLimit", "IDENTIFIER"),
    }
    if kind == "reserved_head":
        head = rng.choice(RESERVED)
        return f"({head} (ref {e}))", "UnsupportedInstruction", head
    return table[kind]


FAULTS = ["unknown_entity", "unknown_concept", "unknown_predicate", "unknown_domain", "unbound", "role_type",
          "equal_types", "term_as_prop", "duplicate_role", "undeclared_role", "missing_role", "arity",
          "unknown_head", "bare_reserved", "bad_identifier", "bad_literal", "bad_utf8", "long_literal",
          "long_identifier", "reserved_head"]


def wrap(rng, mk, inner):
    """Embed a faulty expression in valid context so position varies."""
    r = rng.random()
    if r < 0.3:
        return inner
    if r < 0.5:
        return f"(not {inner})"
    if r < 0.8:
        return f"({rng.choice(['and', 'or'])} {text(mk.atom())} {inner})"
    return f"(exists $k {rng.choice(['all', 'none'])} (or {inner} {text(mk.atom())}))"


def make_invalid(rng):
    files, expects, seen, counts = [], {}, set(), {}
    total, block = 0, 0

    def add(w, op, cls, code, kind):
        nonlocal total
        expects[f"{w.fid}\t{op}"] = {"op": "OP_ERROR", "class": cls, "code": code}
        counts[kind] = counts.get(kind, 0) + 1
        total += 1

    # Declaration-level faults: one per block, because a rejected batch stays pending.
    # Each entry: body, class, code, reporting statement (owner decisions V05-1 to V05-3).
    def declaration(kind, i):
        p, a = f"P{i}", f"a{i}"
        return [
            (f"ENTITY {a}\nPREDICATE {p} 1 r:entity\nPUBLISH\nPREDICATE {p} 1 r:u64\nPUBLISH", "RegistryRejected", "CONFLICTING_DEFINITION", "PUBLISH"),
            (f"PREDICATE {p} 1 r:entity r:u64\nPUBLISH", "RegistryRejected", "DUPLICATE_ROLE", "PUBLISH"),
            (f"ENTITY {a}\nDOMAIN c D entity complete {a} {a}\nPUBLISH", "RegistryRejected", "DUPLICATE_MEMBER", "PUBLISH"),
            (f"DOMAIN c D{i} u64 complete i64:{i}\nPUBLISH", "RegistryRejected", "MEMBER_TYPE", "PUBLISH"),
            (f"DOMAIN c D entity complete ghost{i}\nPUBLISH", "RegistryRejected", "UNKNOWN_ENTITY", "PUBLISH"),
            (f"DOMAIN c D{i} u64 complete u64:0{i}\nPUBLISH", "InvalidExpression", "BAD_LITERAL", "PUBLISH"),
            (f"PREDICATE {p} 1" + "".join(f" r{j}:entity" for j in range(33)) + "\nPUBLISH", "ResourceLimit", "ARITY", "PREDICATE"),
            (f"ENTITY b!{i}\nPUBLISH", "InvalidExpression", "BAD_IDENTIFIER", "ENTITY"),
            (f"CONCEPT b!{i}\nPUBLISH", "InvalidExpression", "BAD_IDENTIFIER", "CONCEPT"),
            (f"PREDICATE {p} 0{i} r:entity\nPUBLISH", "InvalidExpression", "BAD_IDENTIFIER", "PREDICATE"),
            (f"PREDICATE {p} 1 b!{i}:entity\nPUBLISH", "InvalidExpression", "BAD_IDENTIFIER", "PREDICATE"),
            (f"DOMAIN c d!{i} entity complete\nPUBLISH", "InvalidExpression", "BAD_IDENTIFIER", "DOMAIN"),
        ][kind]

    for i in range(1, 181):
        body, cls, code, at = declaration(i % 12, i)
        fid = f"d{i}"
        files.append(f"FIXTURE {fid}\n" + body)
        expects[f"{fid}\t*"] = {"op": "OP_ERROR", "class": cls, "code": code, "at": at}
        counts["declaration"] = counts.get("declaration", 0) + 1
        total += 1

    while total < INVALID_TOTAL:
        block += 1
        w = World(rng, f"i{block}")
        mk = Maker(rng, w)
        for kind in FAULTS:
            for _ in range(2):
                if total >= INVALID_TOTAL - 40:
                    break
                w.ops += 1
                inner, cls, code = faulty(rng, w, mk, kind)
                expr = wrap(rng, mk, inner)
                if expr in seen:
                    continue
                seen.add(expr)
                op = w.next_op("n")
                w.lines.append(f"ASK {op} c0 @1 {expr}")
                add(w, op, cls, code, kind)
        # statement-level faults
        if total < INVALID_TOTAL:
            pr = [k for k in w.preds if k.startswith("R")][0]
            e = w.entities
            atom = f"(rel {pr} (x (ref {e[3]})) (y (ref {e[3]})))"
            other = f"(rel {pr} (x (ref {e[3]})) (y (ref {e[0]})))"
            w.lines.append(f"ADMIT c0 fixed{block} positive {atom} owner:gen")
            w.lines.append(f"ASSERT c0 {atom}")
            statements = [
                ("n", f"ADMIT c0 {{op}} positive (not {atom}) owner:gen", "AdmissionRejected", "NOT_GROUND_ATOMIC"),
                ("n", f"ADMIT c0 {{op}} positive {atom} nobody", "AdmissionRejected", "BAD_SOURCE"),
                ("n", f"ADMIT c0 {{op}} positive {other} assertion:A1", "AdmissionRejected", "SOURCE_MISMATCH"),
                (None, f"ADMIT c0 fixed{block} negative {atom} owner:gen", "AdmissionRejected", "RECEIPT_CONFLICT"),
                ("b!", f"ADMIT c0 {{op}} positive {atom} owner:gen", "AdmissionRejected", "BAD_RECEIPT"),
                ("n", f"ASK {{op}} c0 @{9 + block} true", "GenerationMismatch", ""),
                ("n", f"ASK {{op}} c0 @1 budget={1_000_001 + block} true", "ResourceLimit", "STEPS"),
                ("q!", f"ASK {{op}} c0 @1 (equal (ref {e[0]}) (ref {e[0]}))", "InvalidExpression", "BAD_IDENTIFIER"),
                ("n", "ASK {op} c0 @1 " + "(not " * (129 + block % 20) + atom + ")" * (129 + block % 20), "ResourceLimit", "DEPTH"),
                ("n", "ASK {op} c0 @1 " + "".join(f"(exists $b{i} all " for i in range(33)) + atom + ")" * 33, "ResourceLimit", "BINDER_DEPTH"),
                ("n", "ASK {op} c0 @1 (and " + atom + " true" * (4096 + block % 20) + ")", "ResourceLimit", "NODES"),
                ("n", "ASK {op} c0 @1 " + atom + " true", "InvalidExpression", "SYNTAX"),
                ("n", f"ASK {{op}} c0 @1 (and true (equal (ref {e[0]}) (ref {e[0]}))", "InvalidExpression", "SYNTAX"),
            ]
            for prefix, template, cls, code in statements:
                if total >= INVALID_TOTAL:
                    break
                op = f"fixed{block}" if prefix is None else w.next_op(prefix)
                w.lines.append(template.format(op=op))
                if prefix is None:
                    expects[f"{w.fid}\t{op}\tERR"] = {"op": "OP_ERROR", "class": cls, "code": code}
                    counts["statement"] = counts.get("statement", 0) + 1
                    total += 1
                else:
                    add(w, op, cls, code, "statement")
        files.append("\n".join(w.lines))

    formats = ["PRED x 1", "PREDICATE P 1 r:Event", "PREDICATE P x r:entity", "DOMAIN c D Time complete",
               "DOMAIN c D entity partial", "ASK q c 1 true", "ASK q c @x true", "ASK q c @1", "FIND q c @1",
               "STATE", "PUBLISH now", "ADMIT c r maybe true owner:a", "event x", "ENTITY", "CONCEPT", "PREDICATE P 1 :entity"]
    bad = {}
    for i in range(FORMAT_FILES):
        line = formats[i % len(formats)]
        lead = f"FIXTURE ok{i}\nASK q c @0 true\nFIXTURE bad{i}\nENTITY x{i}\n"
        if i % 16 == 11:
            body = f"FIXTURE bad!{i}\nPUBLISH\n"
        elif i % 15 == 14:
            body = f"ENTITY early{i}\nFIXTURE f{i}\n"
        elif i % 15 == 13:
            body = f"FIXTURE same{i}\nPUBLISH\nFIXTURE same{i}\n"
        else:
            body = lead + line + "\n"
        bad[f"format-{i:02d}.gr00"] = body
    counts["format_files"] = len(bad)
    # Declared uniqueness: no two counted invalid programs have the same text.
    programs = []
    for chunk in files:
        lines = chunk.split("\n")
        fid = lines[0].split()[1]
        if fid.startswith("d"):
            programs.append("\n".join(lines[1:]))
            continue
        for line in lines[1:]:
            parts = line.split(" ", 2)
            if parts[0] == "ASK" and f"{fid}\t{parts[1]}" in expects:
                programs.append(parts[2])
            elif parts[0] == "ADMIT":
                bits = line.split(" ", 3)
                if f"{fid}\t{bits[2]}" in expects or f"{fid}\t{bits[2]}\tERR" in expects and " negative " in line:
                    programs.append(line)
    assert len(programs) == total == len(set(programs)), (len(programs), total, len(set(programs)))
    return "\n".join(files) + "\n", expects, counts, bad, total


# ---------------------------------------------------------------- metamorphic pairs
RELATIONS = ["commute", "associate", "duplicate", "alpha", "roles", "whitespace", "double_negation",
             "de_morgan", "quantifier_dual", "find_alpha"]


def rename(p, a, b):
    k = p[0]
    sub = lambda t: ("var", b) if t == ("var", a) else t
    if k == "rel":
        return ("rel", p[1], [(r, sub(t)) for r, t in p[2]])
    if k == "type":
        return ("type", sub(p[1]), p[2])
    if k == "equal":
        return ("equal", sub(p[1]), sub(p[2]))
    if k == "not":
        return ("not", rename(p[1], a, b))
    if k in ("and", "or"):
        return (k, [rename(q, a, b) for q in p[1]])
    if k in ("exists", "forall"):
        return p if p[1] == a else (k, p[1], p[2], rename(p[3], a, b))
    return p


def make_meta(rng):
    files, expects, pairs, counts, seen = [], {}, [], {r: 0 for r in RELATIONS}, set()
    per = META_TOTAL // len(RELATIONS)
    block = 0
    while sum(counts.values()) < META_TOTAL:
        block += 1
        w = World(rng, f"m{block}")
        mk = Maker(rng, w)
        for rel in RELATIONS:
            for _ in range(5):
                if counts[rel] >= per:
                    break
                ctx = rng.choice(w.contexts)
                p, q, r = mk.boolean(2), mk.boolean(2), mk.boolean(2)
                op = rng.choice(["and", "or"])
                same, surface, left = "exact", None, None
                if rel == "commute":
                    left, right = (op, [p, q]), (op, [q, p])
                elif rel == "associate":
                    left, right = (op, [(op, [p, q]), r]), (op, [p, (op, [q, r])])
                elif rel == "duplicate":
                    left, right = (op, [p, q]), (op, [p, q, p])
                elif rel == "alpha":
                    left = mk.quantified(1)
                    right = (left[0], "$renamed", left[2], rename(left[3], left[1], "$renamed"))
                elif rel == "roles":
                    left = mk.atom()
                    while left[0] != "rel" or len(left[2]) < 2:
                        left = mk.atom()
                    right = ("rel", left[1], list(reversed(left[2])))
                elif rel == "whitespace":
                    left = right = p
                    surface = text(p).replace(" ", "  ", 1)
                    if surface == text(p):
                        continue
                    same = "whitespace"
                elif rel == "double_negation":
                    left, right, same = p, ("not", ("not", p)), "status"
                elif rel == "de_morgan":
                    dual = "or" if op == "and" else "and"
                    left, right, same = ("not", (op, [p, q])), (dual, [("not", p), ("not", q)]), "status"
                elif rel == "quantifier_dual":
                    inner = mk.quantified(1)
                    kind = inner[0]
                    left = ("not", inner)
                    right = ("forall" if kind == "exists" else "exists", inner[1], inner[2], ("not", inner[3]))
                    same = "status"
                else:
                    body = mk.boolean(2, [("$f", "entity")])
                    key = f"{rel}|{ctx}|{w.fid}|{canon(body, ['$f'])[0]}"
                    if key in seen:
                        continue
                    seen.add(key)
                    a, ea = w.find(ctx, "$f", "all", body)
                    b, eb = w.find(ctx, "$g", "all", rename(body, "$f", "$g"))
                    left = None
                if left is not None:
                    key = f"{rel}|{ctx}|{w.fid}|{text(left)}|{text(right)}"
                    if key in seen or (rel not in ("whitespace",) and text(left) == text(right)):
                        continue
                    seen.add(key)
                    a, ea = w.ask(ctx, left)
                    b, eb = w.ask(ctx, right, surface=surface)
                    same = same
                expects[f"{w.fid}\t{a}"], expects[f"{w.fid}\t{b}"] = ea, eb
                pairs.append({"relation": rel, "fixture": w.fid, "a": a, "b": b,
                              "same": "exact" if rel == "find_alpha" else same})
                counts[rel] += 1
        files.append("\n".join(w.lines))
    return "\n".join(files) + "\n", expects, pairs, counts


# ---------------------------------------------------------------- directed cases
DIRECTED = """FIXTURE noinference
ENTITY a
ENTITY b
ENTITY c
PREDICATE R 1 x:entity y:entity
PUBLISH
ADMIT ctx r1 positive (rel R@1 (x (ref a)) (y (ref b))) owner:t
ADMIT ctx r2 positive (rel R@1 (x (ref b)) (y (ref c))) owner:t
ASK sym ctx @1 (rel R@1 (x (ref b)) (y (ref a)))
ASK trans ctx @1 (rel R@1 (x (ref a)) (y (ref c)))
FIXTURE composite
ENTITY a
PREDICATE U 1 x:entity
PREDICATE V 1 x:entity
PUBLISH
ASSERT ctx (and (rel U@1 (x (ref a))) (rel V@1 (x (ref a))))
ASK left ctx @1 (rel U@1 (x (ref a)))
ASK right ctx @1 (rel V@1 (x (ref a)))
FIXTURE bothmember
ENTITY a
ENTITY b
PREDICATE U 1 x:entity
DOMAIN ctx d entity complete a b
PUBLISH
ADMIT ctx r1 positive (rel U@1 (x (ref a))) owner:t
ADMIT ctx r2 negative (rel U@1 (x (ref a))) owner:t
ADMIT ctx r3 positive (rel U@1 (x (ref b))) owner:t
ASK all ctx @1 (forall $x d (rel U@1 (x $x)))
ASK any ctx @1 (exists $x d (rel U@1 (x $x)))
FIND who ctx @1 (find $x d (rel U@1 (x $x)))
FIXTURE atomicity
ENTITY a
PREDICATE U 1 x:entity
PUBLISH
ADMIT ctx r1 positive (rel U@1 (x (ref a))) owner:t
ASSERT ctx (rel U@1 (x (ref a)))
STATE ctx
ADMIT ctx r1 negative (rel U@1 (x (ref a))) owner:t
ADMIT ctx r2 positive (rel U@1 (x (ref ghost))) owner:t
ASSERT ctx (rel U@1 (x (ref ghost)))
ASK bad ctx @1 (rel U@1 (x (ref ghost)))
STATE ctx
"""
DIRECTED_EXPECT = {"noinference\tsym": "UNKNOWN", "noinference\ttrans": "UNKNOWN", "composite\tleft": "UNKNOWN",
                   "composite\tright": "UNKNOWN", "bothmember\tall": "BOTH", "bothmember\tany": "SUPPORTED",
                   "bothmember\twho": "a=BOTH,b=SUPPORTED"}


def main():
    seed, out = sys.argv[1], pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    rng = lambda tag: random.Random(hashlib.sha256(f"{seed}/{tag}".encode()).digest())
    valid, ev, cv = make_valid(rng("valid"))
    invalid, ei, ci, bad, total_invalid = make_invalid(rng("invalid"))
    meta, em, pairs, cm = make_meta(rng("meta"))
    outputs = {"valid.gr00": valid, "invalid.gr00": invalid, "meta.gr00": meta, "directed.gr00": DIRECTED, **bad}
    for name, body in outputs.items():
        (out / name).write_bytes(body.encode("ascii"))
    (out / "expect.json").write_bytes(json.dumps(
        {"valid": ev, "invalid": ei, "meta": em, "pairs": pairs, "directed": DIRECTED_EXPECT},
        sort_keys=True).encode())
    manifest = {"schema": "grimoire.gr00.terminal-population.v1", "seed": seed,
                "counts": {"valid_programs": sum(cv.values()), "valid_by_stratum": cv,
                           "invalid_programs": total_invalid, "invalid_by_kind": ci,
                           "metamorphic_pairs": len(pairs), "pairs_by_relation": cm},
                "files": {n: hashlib.sha256((out / n).read_bytes()).hexdigest()
                          for n in sorted(outputs) + ["expect.json"]}}
    (out / "manifest.json").write_bytes((json.dumps(manifest, indent=1, sort_keys=True) + "\n").encode())
    print(json.dumps(manifest["counts"]))


if __name__ == "__main__":
    main()
