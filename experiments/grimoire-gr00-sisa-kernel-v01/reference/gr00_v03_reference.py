#!/usr/bin/env python3
"""Independent GR-00 SISA-K0 v03 reference evaluator (Python 3 standard library only).

Hardening revision written from GR00-K0-CONTRACT-V02.md, GR00-K0-CONTRACT-V02-ADDENDUM-01.md and
GR00-PRETERMINAL-HARDENING-CONTRACT.md (amendment 02). It does not read or mirror the Rust kernel.
Changes from the v02 reference, each from the amendment: `(value str empty)` literals and BAD_UTF8;
ASK and FIND evaluate the normalized form (canonical execution); closed FIND query identities with
the grimoire.query.*.v3 tags and FIND output that reports semantic and instance identities; the
harness STATE inspection statement. Its output must match the Rust fixture runner byte for byte on
every population fixture. Agreement is necessary, not sufficient: the Rust contract and hardening
tests carry the hand-derived expectations.

Usage: python -I gr00_v03_reference.py <fixture-file>
Exit status 2 on a format error (no stdout), 0 otherwise. Output is LF-terminated.
"""

import hashlib
import re
import sys

MAX_IDENT = 64
MAX_LIT = 256
MAX_ARITY = 32
MAX_NODES = 4096
MAX_DEPTH = 128
MAX_BINDER = 32
MAX_DOMAIN = 4096
MAX_RESULTS = 4096
MAX_CANON = 65536
DEFAULT_BUDGET = 1000000
RESERVED = {
    "event", "at", "during", "before", "after", "believes", "knows", "knows_answer",
    "reports", "possible", "necessary", "hypothesize", "add", "remove", "replace",
    "sequence", "let", "if", "request", "implies", "count", "causes", "permitted",
    "resolve", "property",
}
TYPE_NAMES = ("entity", "bool", "i64", "u64", "str")


class Err(Exception):
    """A recorded outcome: class name and code (code may be empty)."""

    def __init__(self, cls, code=""):
        super().__init__(cls, code)
        self.cls = cls
        self.code = code


class FormatErr(Exception):
    pass


class Exhausted(Exception):
    pass


# ---------- identifiers, literals, types ----------

def ident_problem(s):
    b = s.encode("utf-8")
    if len(b) == 0:
        return "malformed"
    first = chr(b[0])
    if not (first.isascii() and (first.isalnum() or first == "_")):
        return "malformed"
    for c in b[1:]:
        ch = chr(c)
        if not (ch.isascii() and (ch.isalnum() or ch in "_.:-")):
            return "malformed"
    if len(b) > MAX_IDENT:
        return "too_long"
    return None


def check_ident_expr(s):
    p = ident_problem(s)
    if p == "malformed":
        raise Err("InvalidExpression", "BAD_IDENTIFIER")
    if p == "too_long":
        raise Err("ResourceLimit", "IDENTIFIER")


def registry_ident(s):
    p = ident_problem(s)
    if p == "malformed":
        return Err("InvalidExpression", "BAD_IDENTIFIER")
    if p == "too_long":
        return Err("ResourceLimit", "IDENTIFIER")
    return None


def plain_digits(text):
    return bool(text) and all("0" <= c <= "9" for c in text)


def canon_unsigned(text):
    return bool(text) and all("0" <= c <= "9" for c in text) and (text == "0" or not text.startswith("0"))


def hex_decode(text):
    if not text or len(text) % 2 != 0:
        return None
    if not all(c in "0123456789abcdef" for c in text):
        return None
    return bytes.fromhex(text)


def lit_parse(kind, text):
    bad = Err("InvalidExpression", "BAD_LITERAL")
    if kind == "bool":
        if text == "true":
            return ("bool", True)
        if text == "false":
            return ("bool", False)
        raise bad
    if kind == "i64":
        if text == "0":
            n = 0
        else:
            mag = text[1:] if text.startswith("-") else text
            if not canon_unsigned(mag) or mag == "0":
                raise bad
            n = int(text)
        if not (-(2**63) <= n <= 2**63 - 1):
            raise bad
        return ("i64", n)
    if kind == "u64":
        if not canon_unsigned(text):
            raise bad
        n = int(text)
        if n > 2**64 - 1:
            raise bad
        return ("u64", n)
    if kind == "str":
        if text == "empty":
            return ("str", "")
        raw = hex_decode(text)
        if raw is None:
            raise bad
        if len(raw) > MAX_LIT:
            raise Err("ResourceLimit", "LITERAL")
        try:
            return ("str", raw.decode("utf-8"))
        except UnicodeDecodeError:
            raise Err("InvalidExpression", "BAD_UTF8")
    raise bad


def lit_ty(lit):
    return {"bool": "bool", "i64": "i64", "u64": "u64", "str": "str"}[lit[0]]


def lit_canon(lit):
    k, v = lit
    if k == "bool":
        return "(value bool %s)" % ("true" if v else "false")
    if k == "i64":
        return "(value i64 %d)" % v
    if k == "u64":
        return "(value u64 %d)" % v
    return "(value str %s)" % ("empty" if v == "" else v.encode("utf-8").hex())


def lit_token(lit):
    k, v = lit
    if k == "bool":
        return "bool:" + ("true" if v else "false")
    if k == "i64":
        return "i64:%d" % v
    if k == "u64":
        return "u64:%d" % v
    return "str:" + ("empty" if v == "" else v.encode("utf-8").hex())


def lit_sort_key(lit):
    order = {"bool": 0, "i64": 1, "u64": 2, "str": 3}
    k, v = lit
    if k == "str":
        return (order[k], v.encode("utf-8"))
    return (order[k], v)


# ---------- S-expression reader with depth and node limits ----------

def tokenize(src):
    toks = []
    cur = []
    for ch in src:
        if ch in "()" or ch.isspace():
            if cur:
                toks.append(("atom", "".join(cur)))
                cur = []
            if ch == "(":
                toks.append(("open", None))
            elif ch == ")":
                toks.append(("close", None))
        else:
            cur.append(ch)
    if cur:
        toks.append(("atom", "".join(cur)))
    return toks


class Reader:
    def __init__(self, toks):
        self.toks = toks
        self.pos = 0
        self.nodes = 0

    def count(self):
        self.nodes += 1
        if self.nodes > MAX_NODES:
            raise Err("ResourceLimit", "NODES")

    def read(self, depth):
        if self.pos >= len(self.toks):
            raise Err("InvalidExpression", "SYNTAX")
        kind, val = self.toks[self.pos]
        if kind == "atom":
            self.pos += 1
            self.count()
            return ("atom", val)
        if kind == "open":
            if depth + 1 > MAX_DEPTH:
                raise Err("ResourceLimit", "DEPTH")
            self.pos += 1
            self.count()
            items = []
            while True:
                if self.pos >= len(self.toks):
                    raise Err("InvalidExpression", "SYNTAX")
                if self.toks[self.pos][0] == "close":
                    self.pos += 1
                    return ("list", items)
                items.append(self.read(depth + 1))
        raise Err("InvalidExpression", "SYNTAX")


def read_all(src):
    r = Reader(tokenize(src))
    s = r.read(0)
    if r.pos != len(r.toks):
        raise Err("InvalidExpression", "SYNTAX")
    return s


# ---------- translation to raw propositions ----------

def syntax():
    return Err("InvalidExpression", "SYNTAX")


def t_ident(node):
    if node[0] != "atom":
        raise syntax()
    check_ident_expr(node[1])
    return node[1]


def t_var(node):
    if node[0] != "atom" or not node[1].startswith("$"):
        raise syntax()
    check_ident_expr(node[1][1:])
    return node[1][1:]


def t_pred(node):
    if node[0] != "atom" or "@" not in node[1]:
        raise syntax()
    name, ver = node[1].rsplit("@", 1)
    check_ident_expr(name)
    if not canon_unsigned(ver):
        raise syntax()
    v = int(ver)
    return name, v


def t_term(node):
    if node[0] == "atom" and node[1].startswith("$"):
        return ("var", t_var(node))
    if node[0] == "list":
        items = node[1]
        # A04-C1: a parenthesized form in term position is an instruction head candidate.
        if items and items[0][0] == "atom" and items[0][1] in RESERVED:
            raise Err("UnsupportedInstruction", items[0][1])
        if len(items) == 2 and items[0] == ("atom", "ref") and items[1][0] == "atom":
            return ("ref", t_ident(items[1]))
        if (
            len(items) == 3
            and items[0] == ("atom", "value")
            and items[1][0] == "atom"
            and items[2][0] == "atom"
        ):
            return ("lit", lit_parse(items[1][1], items[2][1]))
        # A proposition form where a term belongs.
        if items and items[0][0] == "atom" and items[0][1] in (
            "true", "false", "rel", "type", "equal", "not", "and", "or", "exists", "forall",
        ):
            raise Err("TypeMismatch", "TYPE_TERM")
    raise syntax()


def t_prop(node):
    if node[0] == "atom":
        if node[1] == "true":
            return ("true",)
        if node[1] == "false":
            return ("false",)
        raise syntax()
    items = node[1]
    if not items or items[0][0] != "atom":
        raise syntax()
    head = items[0][1]
    if head in RESERVED:
        raise Err("UnsupportedInstruction", head)
    if head in ("ref", "value"):
        raise Err("TypeMismatch", "TYPE_TERM")
    args = items[1:]
    if head == "not":
        if len(args) != 1:
            raise syntax()
        return ("not", t_prop(args[0]))
    if head in ("and", "or"):
        if len(args) < 2:
            raise Err("InvalidExpression", "ARITY")
        return (head, [t_prop(a) for a in args])
    if head in ("exists", "forall"):
        if len(args) != 3:
            raise syntax()
        var = t_var(args[0])
        dom = t_ident(args[1])
        body = t_prop(args[2])
        return (head, var, dom, body)
    if head == "rel":
        if not args:
            raise syntax()
        pred, ver = t_pred(args[0])
        pairs = args[1:]
        if len(pairs) > MAX_ARITY:
            raise Err("ResourceLimit", "ARITY")
        bindings = []
        for p in pairs:
            if p[0] != "list" or len(p[1]) != 2:
                raise syntax()
            role = t_ident(p[1][0])
            bindings.append((role, t_term(p[1][1])))
        return ("rel", pred, ver, bindings)
    if head == "type":
        if len(args) != 2:
            raise syntax()
        term = t_term(args[0])
        concept = t_ident(args[1])
        return ("type", term, concept)
    if head == "equal":
        if len(args) != 2:
            raise syntax()
        return ("equal", t_term(args[0]), t_term(args[1]))
    raise syntax()


def parse_prop(src):
    return t_prop(read_all(src))


def parse_find(src):
    node = read_all(src)
    if node[0] != "list":
        raise syntax()
    items = node[1]
    if len(items) != 4 or items[0] != ("atom", "find"):
        raise syntax()
    var = t_var(items[1])
    dom = t_ident(items[2])
    body = t_prop(items[3])
    return var, dom, body


# ---------- registry generations ----------

class Snapshot:
    def __init__(self, generation):
        self.generation = generation
        self.ents = set()
        self.concs = set()
        self.preds = {}
        self.doms = {}

    def domain(self, ctx, dom_id):
        return self.doms.get(ctx, {}).get(dom_id)


def copy_snapshot(s):
    n = Snapshot(s.generation)
    n.ents = set(s.ents)
    n.concs = set(s.concs)
    n.preds = dict(s.preds)
    n.doms = {c: dict(d) for c, d in s.doms.items()}
    return n


class Registry:
    def __init__(self):
        self.hist = [Snapshot(0)]
        self.pending_ents = set()
        self.pending_concs = set()
        self.pending_preds = {}
        self.pending_doms = {}
        self.rejected = None

    def declare_rejected(self, err):
        if self.rejected is None:
            self.rejected = err

    def latest(self):
        return len(self.hist) - 1

    def snapshot(self, g):
        if g >= len(self.hist):
            raise Err("GenerationMismatch", "")
        return self.hist[g]

    def declare_entity(self, ident):
        e = registry_ident(ident)
        if e:
            raise e
        self.pending_ents.add(ident)

    def declare_concept(self, ident):
        e = registry_ident(ident)
        if e:
            raise e
        self.pending_concs.add(ident)

    def declare_predicate(self, sig):
        key = "%s@%d" % (sig["pred"], sig["ver"])
        cur = self.hist[-1].preds.get(key, self.pending_preds.get(key))
        if cur is not None:
            if cur != sig:
                self.declare_rejected(Err("RegistryRejected", "CONFLICTING_DEFINITION"))
            return
        self.pending_preds[key] = sig

    def declare_domain(self, ctx, dom_id, mtype, complete, members):
        for ident in (ctx, dom_id):
            e = registry_ident(ident)
            if e:
                raise e
        if len(members) > MAX_DOMAIN:
            raise Err("ResourceLimit", "DOMAIN")
        if any(member_type_of(m) != mtype for m in members):
            self.declare_rejected(Err("RegistryRejected", "MEMBER_TYPE"))
            return
        if mtype == "entity":
            ordered = sorted(members, key=lambda m: m[1].encode("utf-8"))
        else:
            ordered = sorted(members, key=lambda m: lit_sort_key(m[1]))
        for a, b in zip(ordered, ordered[1:]):
            if a == b:
                self.declare_rejected(Err("RegistryRejected", "DUPLICATE_MEMBER"))
                return
        decl = {"mtype": mtype, "complete": complete, "members": ordered}
        cur = self.hist[-1].doms.get(ctx, {}).get(dom_id)
        if cur is None:
            cur = self.pending_doms.get(ctx, {}).get(dom_id)
        if cur is not None:
            if cur != decl:
                self.declare_rejected(Err("RegistryRejected", "CONFLICTING_DEFINITION"))
            return
        self.pending_doms.setdefault(ctx, {})[dom_id] = decl

    def publish(self):
        if self.rejected is not None:
            raise self.rejected
        base = self.hist[-1]
        nxt = copy_snapshot(base)
        nxt.generation = base.generation + 1
        nxt.ents |= self.pending_ents
        nxt.concs |= self.pending_concs
        nxt.preds.update(self.pending_preds)
        for ctx, doms in self.pending_doms.items():
            for dom_id, d in doms.items():
                for m in d["members"]:
                    if m[0] == "entity" and m[1] not in nxt.ents:
                        raise Err("RegistryRejected", "UNKNOWN_ENTITY")
        for ctx, doms in self.pending_doms.items():
            for dom_id, d in doms.items():
                nxt.doms.setdefault(ctx, {})[dom_id] = d
        self.hist.append(nxt)
        self.pending_ents = set()
        self.pending_concs = set()
        self.pending_preds = {}
        self.pending_doms = {}
        return nxt.generation


# ---------- validation (phase 2) ----------

def sig_canon(sig):
    s = "(predicate %s %d" % (sig["pred"], sig["ver"])
    for role, ty in sig["roles"]:
        s += " (role %s %s)" % (role, ty)
    return s + ")"


class Checker:
    def __init__(self, snap, ctx):
        self.snap = snap
        self.ctx = ctx

    def term(self, raw, scope):
        if raw[0] == "var":
            for i in range(len(scope) - 1, -1, -1):
                if scope[i][0] == raw[1]:
                    return ("var", len(scope) - 1 - i, scope[i][1])
            raise Err("ScopeViolation", "UNBOUND_VARIABLE")
        if raw[0] == "ref":
            if raw[1] not in self.snap.ents:
                raise Err("InvalidExpression", "UNKNOWN_ENTITY")
            return ("ref", raw[1])
        return ("lit", raw[1])

    def term_ty(self, t):
        if t[0] == "var":
            return t[2]
        if t[0] == "ref":
            return "entity"
        return lit_ty(t[1])

    def check(self, raw, scope):
        k = raw[0]
        if k in ("true", "false"):
            return raw
        if k == "not":
            return ("not", self.check(raw[1], scope))
        if k in ("and", "or"):
            return (k, [self.check(o, scope) for o in raw[1]])
        if k in ("exists", "forall"):
            _, var, dom_id, body = raw
            dom = self.snap.domain(self.ctx, dom_id)
            if dom is None:
                raise Err("InvalidExpression", "UNKNOWN_DOMAIN")
            if len(scope) + 1 > MAX_BINDER:
                raise Err("ResourceLimit", "BINDER_DEPTH")
            scope.append((var, dom["mtype"]))
            try:
                b = self.check(body, scope)
            finally:
                scope.pop()
            return (k, dom_id, b)
        if k == "rel":
            _, pred, ver, bindings = raw
            key = "%s@%d" % (pred, ver)
            sig = self.snap.preds.get(key)
            if sig is None:
                raise Err("InvalidExpression", "UNKNOWN_PREDICATE")
            seen = set()
            out = []
            roles = dict(sig["roles"])
            for role, rt in bindings:
                if role in seen:
                    raise Err("InvalidExpression", "DUPLICATE_ROLE")
                seen.add(role)
                if role not in roles:
                    raise Err("InvalidExpression", "UNDECLARED_ROLE")
                t = self.term(rt, scope)
                if self.term_ty(t) != roles[role]:
                    raise Err("TypeMismatch", "ROLE_TYPE")
                out.append((role, t))
            for role, _ in sig["roles"]:
                if role not in seen:
                    raise Err("InvalidExpression", "MISSING_ROLE")
            out.sort(key=lambda p: p[0].encode("utf-8"))
            return ("rel", pred, ver, out)
        if k == "type":
            t = self.term(raw[1], scope)
            if self.term_ty(t) != "entity":
                raise Err("TypeMismatch", "TYPE_TERM")
            if raw[2] not in self.snap.concs:
                raise Err("InvalidExpression", "UNKNOWN_CONCEPT")
            return ("type", t, raw[2])
        if k == "equal":
            a = self.term(raw[1], scope)
            b = self.term(raw[2], scope)
            if self.term_ty(a) != self.term_ty(b):
                raise Err("TypeMismatch", "EQUAL_TYPES")
            return ("equal", a, b)
        raise Err("InvalidExpression", "SYNTAX")


def check_ctx(ctx):
    check_ident_expr(ctx)


def strip_ascii(s):
    return s.strip(" \t\n\r\f\v")


def validate_closed(src, snap, ctx):
    check_ctx(ctx)
    raw = parse_prop(src)
    prop = Checker(snap, ctx).check(raw, [])
    canon = canonical(prop)
    return {"prop": prop, "gen": snap.generation, "ctx": ctx, "src": strip_ascii(src), "canon": canon}


def validate_find(src, snap, ctx):
    check_ctx(ctx)
    var, dom_id, raw = parse_find(src)
    dom = snap.domain(ctx, dom_id)
    if dom is None:
        raise Err("InvalidExpression", "UNKNOWN_DOMAIN")
    body = Checker(snap, ctx).check(raw, [(var, dom["mtype"])])
    # Closed query canonical form (amendment 02, section 3.1): normalized body, $x as index 0.
    canon_q = "(find %s %s)" % (dom_id, encode(normalize(body)))
    if len(canon_q.encode("utf-8")) > MAX_CANON:
        raise Err("ResourceLimit", "CANONICAL")
    return {"dom": dom_id, "mtype": dom["mtype"], "body": body, "var": var, "canon": canon_q}


# ---------- canonicalization and identities ----------

def normalize(p):
    k = p[0]
    if k in ("true", "false", "type", "equal"):
        return p
    if k == "rel":
        return ("rel", p[1], p[2], sorted(p[3], key=lambda b: b[0].encode("utf-8")))
    if k == "not":
        return ("not", normalize(p[1]))
    if k in ("and", "or"):
        conj = k == "and"
        flat = []
        for op in p[1]:
            n = normalize(op)
            if n[0] == k:
                for x in n[1]:
                    flat.append((encode(x), x))
            else:
                flat.append((encode(n), n))
        flat.sort(key=lambda t: t[0].encode("utf-8"))
        dedup = []
        for s, x in flat:
            if not dedup or dedup[-1][0] != s:
                dedup.append((s, x))
        if len(dedup) == 1:
            return dedup[0][1]
        return (k, [x for _, x in dedup])
    if k in ("exists", "forall"):
        return (k, p[1], normalize(p[2]))
    raise Err("InvalidExpression", "SYNTAX")


def enc_term(t):
    if t[0] == "var":
        return "(var %d)" % t[1]
    if t[0] == "ref":
        return "(ref %s)" % t[1]
    return lit_canon(t[1])


def encode(p):
    k = p[0]
    if k == "true":
        return "true"
    if k == "false":
        return "false"
    if k == "not":
        return "(not %s)" % encode(p[1])
    if k in ("and", "or"):
        return "(%s %s)" % (k, " ".join(encode(x) for x in p[1]))
    if k in ("exists", "forall"):
        return "(%s %s %s)" % (k, p[1], encode(p[2]))
    if k == "rel":
        s = "(rel %s@%d" % (p[1], p[2])
        for role, t in p[3]:
            s += " (%s %s)" % (role, enc_term(t))
        return s + ")"
    if k == "type":
        return "(type %s %s)" % (enc_term(p[1]), p[2])
    if k == "equal":
        return "(equal %s %s)" % (enc_term(p[1]), enc_term(p[2]))
    raise Err("InvalidExpression", "SYNTAX")


def canonical(p):
    s = encode(normalize(p))
    if len(s.encode("utf-8")) > MAX_CANON:
        raise Err("ResourceLimit", "CANONICAL")
    return s


def tagged(tag, body):
    return hashlib.sha256((tag + "\n" + body).encode("utf-8")).hexdigest()


def referenced(p, out):
    k = p[0]
    if k == "rel":
        out.add("%s@%d" % (p[1], p[2]))
    elif k == "not":
        referenced(p[1], out)
    elif k in ("and", "or"):
        for x in p[1]:
            referenced(x, out)
    elif k in ("exists", "forall"):
        referenced(p[2], out)
    return out


def identities(cp, snap, provenance, evidence_gen):
    keys = sorted(referenced(cp["prop"], set()), key=lambda s: s.encode("utf-8"))
    lines = []
    for key in keys:
        sig = snap.preds[key]
        lines.append("sig %s %s" % (key, tagged("grimoire.signature.v2", sig_canon(sig))))
    semantic = tagged("grimoire.semantic.v2", cp["canon"] + "\n" + "\n".join(lines))
    instance = tagged(
        "grimoire.instance.v2",
        "%s\ncontext %s\nregistry %d\nevidence %d\ndomain %d\nprovenance %s"
        % (semantic, cp["ctx"], cp["gen"], evidence_gen, cp["gen"], provenance),
    )
    return tagged("grimoire.source.v2", cp["src"]), semantic, instance


# ---------- store ----------

class Store:
    def __init__(self):
        self.ctx = {}

    def state(self, ctx):
        return self.ctx.setdefault(ctx, {"asserts": [], "admitted": [], "receipts": {}, "ev": 0})

    def existing(self, ctx):
        return self.ctx.get(ctx)

    def evidence_gen(self, ctx):
        s = self.existing(ctx)
        return 0 if s is None else s["ev"]

    def status(self, ctx, key, at):
        s = self.existing(ctx)
        pos = neg = False
        if s is not None:
            for rec in s["admitted"]:
                if rec["seq"] > at:
                    break
                if rec["key"] == key:
                    if rec["positive"]:
                        pos = True
                    else:
                        neg = True
        return (pos, neg)


def prepare_assertion(reg, ctx, src):
    return validate_closed(src, reg.snapshot(reg.latest()), ctx)


def record_assertion(store, cp, provenance):
    st = store.state(cp["ctx"])
    aid = "A%d" % (len(st["asserts"]) + 1)
    st["asserts"].append({"id": aid, "canon": cp["canon"], "gen": cp["gen"], "prov": provenance})
    return aid


def admit(store, reg, ctx, receipt, positive, atom_src, generation, source_text):
    if ident_problem(receipt) is not None:
        raise Err("AdmissionRejected", "BAD_RECEIPT")
    snap = reg.snapshot(generation)
    atom = validate_closed(atom_src, snap, ctx)
    if atom["prop"][0] not in ("rel", "type"):
        raise Err("AdmissionRejected", "NOT_GROUND_ATOMIC")
    if source_text.startswith("owner:"):
        label = source_text[len("owner:"):]
        if ident_problem(label) is not None:
            raise Err("AdmissionRejected", "BAD_SOURCE")
    elif source_text.startswith("assertion:"):
        aid = source_text[len("assertion:"):]
        if ident_problem(aid) is not None:
            raise Err("AdmissionRejected", "BAD_SOURCE")
        st = store.existing(ctx)
        found = None
        if st is not None:
            for a in st["asserts"]:
                if a["id"] == aid:
                    found = a
        if found is None or found["gen"] != atom["gen"] or found["canon"] != atom["canon"]:
            raise Err("AdmissionRejected", "SOURCE_MISMATCH")
    else:
        raise Err("AdmissionRejected", "BAD_SOURCE")
    pol = "positive" if positive else "negative"
    digest = tagged(
        "grimoire.receipt.v2",
        "%s\n%s\n%s\n%s\n%s\n%d" % (ctx, receipt, pol, atom["canon"], source_text, atom["gen"]),
    )
    st = store.state(ctx)
    if receipt in st["receipts"]:
        d, seq = st["receipts"][receipt]
        if d == digest:
            return ("REPLAYED", seq)
        raise Err("AdmissionRejected", "RECEIPT_CONFLICT")
    seq = st["ev"] + 1
    st["admitted"].append({"seq": seq, "key": atom["canon"], "positive": positive})
    st["receipts"][receipt] = (digest, seq)
    st["ev"] = seq
    return ("ACCEPTED", seq)


# ---------- evaluation ----------

def and_(a, b):
    return (a[0] and b[0], a[1] or b[1])


def or_(a, b):
    return (a[0] or b[0], a[1] and b[1])


def not_(a):
    return (a[1], a[0])


def label(s):
    return {(False, False): "UNKNOWN", (True, False): "SUPPORTED", (False, True): "REFUTED", (True, True): "BOTH"}[s]


class Meter:
    def __init__(self, budget):
        self.used = 0
        self.budget = budget

    def spend(self, n):
        if self.used + n > self.budget:
            raise Exhausted()
        self.used += n


def resolve(t, env):
    if t[0] == "var":
        return env[len(env) - 1 - t[1]]
    return t


def member_type_of(m):
    """Member tuples: ("entity", name) or ("lit", (kind, value))."""
    return "entity" if m[0] == "entity" else m[1][0]


def member_term(m):
    """The term a bound member denotes: a reference or a literal."""
    return ("ref", m[1]) if m[0] == "entity" else ("lit", m[1])


class Evaluator:
    def __init__(self, snap, ctx, store, at):
        self.snap = snap
        self.ctx = ctx
        self.store = store
        self.at = at

    def eval(self, p, env, m):
        m.spend(1)
        k = p[0]
        if k == "true":
            return (True, False)
        if k == "false":
            return (False, True)
        if k == "rel":
            ground = [(role, resolve(t, env)) for role, t in p[3]]
            key = encode(("rel", p[1], p[2], ground))
            return self.store.status(self.ctx, key, self.at)
        if k == "type":
            key = encode(("type", resolve(p[1], env), p[2]))
            return self.store.status(self.ctx, key, self.at)
        if k == "equal":
            return (True, False) if resolve(p[1], env) == resolve(p[2], env) else (False, True)
        if k == "not":
            return not_(self.eval(p[1], env, m))
        if k == "and":
            acc = (True, False)
            for op in p[1]:
                acc = and_(acc, self.eval(op, env, m))
            return acc
        if k == "or":
            acc = (False, True)
            for op in p[1]:
                acc = or_(acc, self.eval(op, env, m))
            return acc
        return self.quantify(p[1], p[2], env, m, k == "exists")

    def quantify(self, dom_id, body, env, m, exists):
        dom = self.snap.domain(self.ctx, dom_id)
        if dom["complete"]:
            acc = (False, True) if exists else (True, False)
            for mem in dom["members"]:
                m.spend(1)
                env.append(member_term(mem))
                try:
                    r = self.eval(body, env, m)
                finally:
                    env.pop()
                acc = or_(acc, r) if exists else and_(acc, r)
            return acc
        if not dom["members"]:
            return (False, False)
        pos = neg = False
        for mem in dom["members"]:
            m.spend(1)
            env.append(member_term(mem))
            try:
                r = self.eval(body, env, m)
            finally:
                env.pop()
            if exists:
                pos = pos or r[0]
            else:
                neg = neg or r[1]
        return (pos, False) if exists else (False, neg)


def check_budget(b):
    if b > DEFAULT_BUDGET:
        raise Err("ResourceLimit", "STEPS")


def ctx_snapshot_text(ctx, g, e):
    return "snapshot=ctx:%s;registry:%d;evidence:%d;domain:%d" % (ctx, g, e, g)


def member_token(m):
    return m[1] if m[0] == "entity" else lit_token(m[1])


def query_identities(open_, snap, ctx, provenance, evidence_gen, text):
    """Closed FIND query identities (amendment 02, section 3.2): grimoire.query.*.v3 tags."""
    keys = sorted(referenced(open_["body"], set()), key=lambda s: s.encode("utf-8"))
    lines = []
    for key in keys:
        lines.append("sig %s %s" % (key, tagged("grimoire.signature.v2", sig_canon(snap.preds[key]))))
    semantic = tagged("grimoire.query.semantic.v3", open_["canon"] + "\n" + "\n".join(lines))
    instance = tagged(
        "grimoire.query.instance.v3",
        "%s\ncontext %s\nregistry %d\nevidence %d\ndomain %d\nprovenance %s"
        % (semantic, ctx, snap.generation, evidence_gen, snap.generation, provenance),
    )
    return tagged("grimoire.query.source.v3", strip_ascii(text)), semantic, instance


def snapshot_digest(s):
    """Mirrors registry::snapshot_digest in the Rust kernel (harness inspection only)."""
    body = "generation %d\n" % s.generation
    for e in sorted(s.ents, key=lambda x: x.encode("utf-8")):
        body += "entity %s\n" % e
    for c in sorted(s.concs, key=lambda x: x.encode("utf-8")):
        body += "concept %s\n" % c
    for k in sorted(s.preds, key=lambda x: x.encode("utf-8")):
        body += "predicate %s %s\n" % (k, sig_canon(s.preds[k]))
    for ctx in sorted(s.doms, key=lambda x: x.encode("utf-8")):
        for dom_id in sorted(s.doms[ctx], key=lambda x: x.encode("utf-8")):
            d = s.doms[ctx][dom_id]
            body += "domain %s %s %s %s %s\n" % (
                ctx,
                dom_id,
                d["mtype"],
                "complete" if d["complete"] else "incomplete",
                " ".join(member_token(m) for m in d["members"]),
            )
    return hashlib.sha256(body.encode("utf-8")).hexdigest()


def state_line(ctx, reg, store):
    """STATE statement (amendment 02, section 7): deterministic digest of one context and the registry."""
    latest = reg.latest()
    dig = snapshot_digest(reg.snapshot(latest))
    st = store.existing(ctx)
    if st is None:
        ids, admitted, ev, recs = "", 0, 0, ""
    else:
        ids = ",".join(a["id"] for a in st["asserts"])
        admitted = len(st["admitted"])
        ev = st["ev"]
        recs = ",".join(
            "%s=%s" % (k, st["receipts"][k][0])
            for k in sorted(st["receipts"], key=lambda x: x.encode("utf-8"))
        )
    return "STATE\t%s\tregistry:%d\tregistry_digest=%s\tassertions=%s\tadmitted=%d\tevidence=%d\treceipts=%s" % (
        ctx, latest, dig, ids, admitted, ev, recs)


# ---------- fixture runner ----------

def next_token(s):
    s = s.lstrip()
    i = 0
    while i < len(s) and not s[i].isspace():
        i += 1
    return s[:i], s[i:].lstrip()


def need(s, what):
    tok, rest = next_token(s)
    if tok == "":
        raise FormatErr("missing " + what)
    return tok, rest


def expect_end(rest):
    if rest.strip() != "":
        raise FormatErr("unexpected trailing tokens")


def parse_generation(tok):
    if not tok.startswith("@") or not plain_digits(tok[1:]):
        raise FormatErr("generation must be @<digits>")
    return int(tok[1:])


def parse_budget(tok):
    digits = tok[len("budget="):] if tok.startswith("budget=") else ""
    if not plain_digits(digits):
        raise FormatErr("budget must be budget=<digits>")
    return int(digits)


def optional_budget(rest):
    tok, after = next_token(rest)
    if tok.startswith("budget="):
        return parse_budget(tok), after
    return DEFAULT_BUDGET, rest


def member_of(kind, token):
    # Packet sections 1.2, 2.1 and 6.3: a bad member is an operation error, never a format error.
    if kind == "entity":
        check_ident_expr(token)
        return ("entity", token)
    name, sep, value = token.partition(":")
    if not sep or name != kind:
        raise Err("RegistryRejected", "MEMBER_TYPE")
    return ("lit", lit_parse(name, value))


class OpFail(Exception):
    def __init__(self, op, err):
        super().__init__(op)
        self.op = op
        self.err = err


def normalize_member(m):
    return m


def statement(sess, kw, rest, line, prov):
    lineop = "line:%d" % line
    reg = sess["reg"]
    store = sess["store"]
    try:
        if kw == "ENTITY":
            ident, rest2 = need(rest, "entity identifier")
            expect_end(rest2)
            reg.declare_entity(ident)
            return None
        if kw == "CONCEPT":
            ident, rest2 = need(rest, "concept identifier")
            expect_end(rest2)
            reg.declare_concept(ident)
            return None
        if kw == "PREDICATE":
            ident, r1 = need(rest, "predicate identifier")
            ver, r2 = need(r1, "predicate version")
            if not (ver and all(c in "0123456789" for c in ver)):
                raise FormatErr("version must be a decimal")
            roles = []
            cursor = r2
            while cursor:
                tok, after = next_token(cursor)
                if ":" not in tok or not tok.rsplit(":", 1)[0]:
                    raise FormatErr("role must be <role>:<type>")
                role, ty = tok.rsplit(":", 1)
                if ty not in TYPE_NAMES:
                    raise FormatErr("unknown type")
                roles.append((role, ty))
                cursor = after
            try:
                ident_err = registry_ident(ident)
                if ident_err:
                    raise ident_err
                if not canon_unsigned(ver):
                    raise Err("InvalidExpression", "BAD_IDENTIFIER")
                if len(roles) > MAX_ARITY:
                    raise Err("ResourceLimit", "ARITY")
                for role, _ in roles:
                    e = registry_ident(role)
                    if e:
                        raise e
                ordered = sorted(roles, key=lambda r: r[0].encode("utf-8"))
                for a, b in zip(ordered, ordered[1:]):
                    if a[0] == b[0]:
                        reg.declare_rejected(Err("RegistryRejected", "DUPLICATE_ROLE"))
                        return None
                reg.declare_predicate({"pred": ident, "ver": int(ver), "roles": ordered})
            except Err as e:
                raise OpFail(lineop, e)
            return None
        if kw == "DOMAIN":
            ctx, r1 = need(rest, "context")
            dom_id, r2 = need(r1, "domain identifier")
            ty, r3 = need(r2, "member type")
            if ty not in TYPE_NAMES:
                raise FormatErr("unknown member type")
            comp, r4 = need(r3, "completeness")
            if comp not in ("complete", "incomplete"):
                raise FormatErr("completeness must be complete or incomplete")
            members = []
            cursor = r4
            while True:
                tok, after = next_token(cursor)
                if tok == "":
                    break
                try:
                    members.append(member_of(ty, tok))
                except Err as e:
                    members.append(e)
                cursor = after
            try:
                for ident in (ctx, dom_id):
                    check_ident_expr(ident)
                if len(members) > MAX_DOMAIN:
                    raise Err("ResourceLimit", "DOMAIN")
                bad = next((m for m in members if isinstance(m, Err)), None)
                if bad is not None:
                    reg.declare_rejected(bad)  # decision V05-1: reported at publication
                else:
                    reg.declare_domain(ctx, dom_id, ty, comp == "complete", members)
            except Err as e:
                raise OpFail(lineop, e)
            return None
        if kw == "PUBLISH":
            expect_end(rest)
            try:
                reg.publish()
            except Err as e:
                raise OpFail(lineop, e)
            return None
        if kw == "ASSERT":
            ctx, prop = need(rest, "context")
            prop = prop.strip()
            try:
                cp = prepare_assertion(reg, ctx, prop)
            except Err as e:
                raise OpFail(lineop, e)
            aid = record_assertion(store, cp, prov)
            return "ASSERT\tRECORDED\t" + aid
        if kw == "ADMIT":
            ctx, r1 = need(rest, "context")
            receipt, r2 = need(r1, "receipt identifier")
            pol, r3 = need(r2, "polarity")
            if pol not in ("positive", "negative"):
                raise FormatErr("polarity must be positive or negative")
            body = r3.strip()
            parts = body.rsplit(None, 1)
            if len(parts) != 2:
                raise FormatErr("ADMIT needs a proposition and a source")
            atom, source = parts[0].strip(), parts[1]
            try:
                outcome, seq = admit(store, reg, ctx, receipt, pol == "positive", atom, reg.latest(), source)
            except Err as e:
                raise OpFail(receipt, e)
            return "ADMIT\t%s\t%d" % (outcome, seq)
        if kw in ("ASK", "FIND"):
            qid, r1 = need(rest, "query identifier")
            ctx, r2 = need(r1, "context")
            gtok, r3 = need(r2, "generation")
            gen = parse_generation(gtok)
            budget, text = optional_budget(r3)
            text = text.strip()
            if text == "":
                raise FormatErr("missing expression")
            if ident_problem(qid):
                try:
                    check_ident_expr(qid)
                except Err as e:
                    raise OpFail(qid, e)
            if kw == "ASK":
                try:
                    check_budget(budget)
                    snap = reg.snapshot(gen)
                    cp = validate_closed(text, snap, ctx)
                    at = store.evidence_gen(ctx)
                    src_id, sem, inst = identities(cp, snap, prov, at)
                    m = Meter(budget)
                    try:
                        # Canonical execution (amendment 02, section 2): evaluate the normalized form.
                        st = Evaluator(snap, ctx, store, at).eval(normalize(cp["prop"]), [], m)
                        complete = True
                    except Exhausted:
                        complete = False
                except Err as e:
                    raise OpFail(qid, e)
                if complete:
                    return "ASK\tCOMPLETE\t%s\tsteps=%d\t%s\tsource=%s\tsemantic=%s\tinstance=%s" % (
                        label(st), m.used, ctx_snapshot_text(ctx, gen, at), src_id, sem, inst)
                return "ASK\tINCOMPLETE\tBUDGET_EXHAUSTED\tsteps=%d" % m.used
            try:
                check_budget(budget)
                snap = reg.snapshot(gen)
                open_ = validate_find(text, snap, ctx)
                dom = snap.domain(ctx, open_["dom"])
                if len(dom["members"]) > MAX_RESULTS:
                    raise Err("ResourceLimit", "RESULTS")
                at = store.evidence_gen(ctx)
                ev = Evaluator(snap, ctx, store, at)
                executed = normalize(open_["body"])
                src, sem, inst = query_identities(open_, snap, ctx, prov, at, text)
                m = Meter(budget)
                classes = []
                nxt = None
                for mem in dom["members"]:
                    name = mem[1] if mem[0] == "entity" else lit_token(mem[1])
                    try:
                        m.spend(1)
                        s = ev.eval(executed, [member_term(mem)], m)
                    except Exhausted:
                        nxt = name
                        break
                    classes.append((name, s))
            except Err as e:
                raise OpFail(qid, e)
            domain = "complete" if dom["complete"] else "incomplete"
            cls_text = ",".join("%s=%s" % (n, label(s)) for n, s in classes)
            snapt = ctx_snapshot_text(ctx, gen, at)
            ids = "source=%s\tsemantic=%s\tinstance=%s" % (src, sem, inst)
            if nxt is None:
                return "FIND\tCOMPLETE\tdomain=%s\tsteps=%d\t%s\t%s\tclasses=%s" % (
                    domain, m.used, snapt, ids, cls_text)
            return "FIND\tINCOMPLETE\tBUDGET_EXHAUSTED\tdomain=%s\tsteps=%d\t%s\t%s\tclasses=%s\tnext=%s" % (
                domain, m.used, snapt, ids, cls_text, nxt)
        if kw == "STATE":
            # Harness inspection statement (amendment 02, section 7); not one of the sixteen instructions.
            ctx, r1 = need(rest, "context")
            expect_end(r1)
            try:
                check_ident_expr(ctx)
            except Err as e:
                raise OpFail("line:%d" % line, e)
            return state_line(ctx, reg, store)
        raise FormatErr("unknown statement " + kw)
    except OpFail:
        raise


def op_of(kw, rest, line):
    if kw in ("ASK", "FIND"):
        return next_token(rest)[0]
    if kw == "ADMIT":
        _ctx, after = next_token(rest)
        return next_token(after)[0]
    return "line:%d" % line


def run_text(text):
    out = []
    sess = None
    fixtures = set()
    for idx, raw in enumerate(text.split("\n")):
        line_no = idx + 1
        line = raw.strip(" \t\r\n\f\v")
        if line == "" or line.startswith("#"):
            continue
        kw, rest = next_token(line)
        if kw == "FIXTURE":
            fid, r2 = need(rest, "fixture identifier")
            expect_end(r2)
            if ident_problem(fid):
                raise FormatErr("invalid fixture identifier")
            if fid in fixtures:  # amendment 04: unique within one file
                raise FormatErr("duplicate fixture identifier")
            fixtures.add(fid)
            sess = {"id": fid, "reg": Registry(), "store": Store()}
            continue
        if sess is None:
            raise FormatErr("statement before FIXTURE")
        prov = "fixture:%s:line:%d" % (sess["id"], line_no)
        fid = sess["id"]
        try:
            body = statement(sess, kw, rest, line_no, prov)
            if body is not None:
                out.append("%s\t%s\t%s" % (fid, op_of(kw, rest, line_no), body))
        except OpFail as f:
            op = "line:%d" % line_no if f.op == "line" or f.op.startswith("line:") else f.op
            out.append("%s\t%s\tOP_ERROR\t%s\t%s" % (fid, op, f.err.cls, f.err.code))
        except Err as e:
            out.append("%s\tline:%d\tOP_ERROR\t%s\t%s" % (fid, line_no, e.cls, e.code))
    if sess is None:
        raise FormatErr("no FIXTURE block")
    return out


def main(argv):
    if len(argv) != 2:
        sys.stderr.write("usage: gr00_v02_reference.py <fixture-file>\n")
        return 2
    with open(argv[1], encoding="utf-8", newline="") as fh:
        text = fh.read()
    try:
        lines = run_text(text)
    except FormatErr as e:
        sys.stderr.write("FORMAT_ERROR %s\n" % e)
        return 2
    sys.stdout.buffer.write(("".join(line + "\n" for line in lines)).encode("utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
