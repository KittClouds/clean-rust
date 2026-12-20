#!/usr/bin/env python3
"""GR-00 SISA-K0 clean-room fixture runner.

Written from the packet files 01-06 only. Standard library only.
Usage: python3 gr00_cleanroom_reference.py <fixture-file>
Exit: 0 success (including per-statement OP_ERROR lines); 2 format error (no stdout);
      1 fixture file unreadable. Silent or unclear points are listed in AMBIGUITIES.md.
"""

import hashlib
import re
import sys

LIMIT_NODES = 4096
LIMIT_DEPTH = 128
LIMIT_ARITY = 32
LIMIT_IDENT = 64
LIMIT_LITERAL = 256
LIMIT_DOMAIN = 4096
LIMIT_BINDER = 32
LIMIT_STEPS = 1000000
LIMIT_CANON = 65536

WS = ' \t\n\r\f\v'
TYPES = ('entity', 'bool', 'i64', 'u64', 'str')
LITERAL_KINDS = ('bool', 'i64', 'u64', 'str')
RESERVED_HEADS = frozenset((
    'event', 'at', 'during', 'before', 'after', 'believes', 'knows', 'knows_answer',
    'reports', 'possible', 'necessary', 'hypothesize', 'add', 'remove', 'replace',
    'sequence', 'let', 'if', 'request', 'implies', 'count', 'causes', 'permitted',
    'resolve', 'property'))
STATUS_NAME = {(True, False): 'SUPPORTED', (False, True): 'REFUTED',
               (False, False): 'UNKNOWN', (True, True): 'BOTH'}

IDENT_RE = re.compile(r'[A-Za-z_][A-Za-z0-9_\-]*')
DEC_RE = re.compile(r'0|[1-9][0-9]*')
INT_RE = re.compile(r'0|-?[1-9][0-9]*')
HEX_RE = re.compile(r'[0-9a-f]+')
TOKEN_RE = re.compile(r'[^ \t\n\r\f\v]+')


class FormatError(Exception):
    pass


class OpError(Exception):
    def __init__(self, cls, code=''):
        Exception.__init__(self, cls, code)
        self.cls = cls
        self.code = code


class LitError(Exception):
    def __init__(self, code):
        Exception.__init__(self, code)
        self.code = code


class BudgetExhausted(Exception):
    pass


def sha(text):
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


def blen(tok):
    return len(tok.encode('utf-8'))


def ident_ok(tok):
    return IDENT_RE.fullmatch(tok) is not None


def expr_ident(tok):
    """Identifier inside an expression or statement operand (file 01 section 10, file 06)."""
    if blen(tok) > LIMIT_IDENT:
        raise OpError('ResourceLimit', 'IDENTIFIER')
    if not ident_ok(tok):
        raise OpError('InvalidExpression', 'BAD_IDENTIFIER')
    return tok


def str_tok(node):
    if not isinstance(node, str):
        raise OpError('InvalidExpression', 'SYNTAX')
    return node


def binder_name(node):
    if not isinstance(node, str) or not node.startswith('$'):
        raise OpError('InvalidExpression', 'SYNTAX')
    return expr_ident(node[1:])


def parse_literal(kind, payload):
    """Literal rules of amendment 02 section 1 and file 01 section 6. Raises LitError."""
    if kind == 'bool':
        if payload == 'true':
            return True
        if payload == 'false':
            return False
        raise LitError('BAD_LITERAL')
    if kind in ('i64', 'u64'):
        if INT_RE.fullmatch(payload) is None:
            raise LitError('BAD_LITERAL')
        v = int(payload)
        if kind == 'i64' and not (-2 ** 63 <= v <= 2 ** 63 - 1):
            raise LitError('BAD_LITERAL')
        if kind == 'u64' and not (0 <= v <= 2 ** 64 - 1):
            raise LitError('BAD_LITERAL')
        return v
    if kind == 'str':
        if payload == 'empty':
            return b''
        if HEX_RE.fullmatch(payload) is None or len(payload) % 2 != 0:
            raise LitError('BAD_LITERAL')
        if len(payload) // 2 > LIMIT_LITERAL:
            raise LitError('LITERAL')
        raw = bytes.fromhex(payload)
        try:
            raw.decode('utf-8')
        except UnicodeDecodeError:
            raise LitError('BAD_UTF8')
        return raw
    raise LitError('BAD_LITERAL')


def check_nodes(n):
    if n > LIMIT_NODES:
        raise OpError('ResourceLimit', 'NODES')


def check_canon(text):
    if len(text) > LIMIT_CANON:
        raise OpError('ResourceLimit', 'CANONICAL')


# ---------------------------------------------------------------- S-expressions

def parse_expr(text):
    """Tokenise and read one S-expression. Returns (tree, node_count).

    Atoms are str; lists are Python lists. Depth is the list-nesting depth,
    checked on entry to each list (top-level list = depth 1)."""
    toks = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c in WS:
            i += 1
        elif c == '(' or c == ')':
            toks.append(c)
            i += 1
        else:
            j = i
            while j < n and text[j] not in WS and text[j] not in '()':
                j += 1
            toks.append(text[i:j])
            i = j
    pos = [0]
    count = [0]

    def item(depth):
        if pos[0] >= len(toks):
            raise OpError('InvalidExpression', 'SYNTAX')
        t = toks[pos[0]]
        if t == '(':
            if depth + 1 > LIMIT_DEPTH:
                raise OpError('ResourceLimit', 'DEPTH')
            pos[0] += 1
            count[0] += 1
            items = []
            while True:
                if pos[0] >= len(toks):
                    raise OpError('InvalidExpression', 'SYNTAX')
                if toks[pos[0]] == ')':
                    pos[0] += 1
                    return items
                items.append(item(depth + 1))
        if t == ')':
            raise OpError('InvalidExpression', 'SYNTAX')
        pos[0] += 1
        count[0] += 1
        return t

    tree = item(0)
    if pos[0] != len(toks):
        raise OpError('InvalidExpression', 'SYNTAX')
    return tree, count[0]


def scan_reserved(node):
    """Pre-order scan of list heads for reserved instruction names (file 01 section 8)."""
    if isinstance(node, list):
        if node and isinstance(node[0], str) and node[0] in RESERVED_HEADS:
            raise OpError('UnsupportedInstruction', node[0])
        for c in node:
            scan_reserved(c)


# ---------------------------------------------------------------- registry

class Domain(object):
    def __init__(self, ctx, did, mtype, complete, members):
        self.ctx = ctx
        self.did = did
        self.mtype = mtype
        self.complete = complete
        self.members = members  # list of (token, term-value), sorted by token bytes

    def tokens(self):
        return [tok for tok, _ in self.members]


class Snapshot(object):
    def __init__(self, gen, entities, concepts, predicates, domains):
        self.gen = gen
        self.entities = entities      # frozenset of str
        self.concepts = concepts      # frozenset of str
        self.predicates = predicates  # 'PRED@V' -> (pred, version int, roles tuple of (role, type))
        self.domains = domains        # (ctx, id) -> Domain


def lookup_domain(snap, ctx, dom_id):
    d = snap.domains.get((ctx, dom_id))
    if d is None:
        raise OpError('InvalidExpression', 'UNKNOWN_DOMAIN')
    return d


def same_domain(a, b):
    return a.mtype == b.mtype and a.complete == b.complete and a.tokens() == b.tokens()


class Registry(object):
    def __init__(self):
        self.snaps = [Snapshot(0, frozenset(), frozenset(), {}, {})]
        self.pending = []

    @property
    def latest(self):
        return len(self.snaps) - 1

    def publish(self):
        """Atomic: builds the new snapshot locally; nothing is installed on failure."""
        prev = self.snaps[-1]
        entities = set(prev.entities)
        concepts = set(prev.concepts)
        preds = dict(prev.predicates)
        domains = dict(prev.domains)
        for d in self.pending:
            if d['kind'] == 'ENTITY' and ident_ok(d['id']):
                entities.add(d['id'])
        for d in self.pending:
            k = d['kind']
            if k == 'ENTITY':
                if not ident_ok(d['id']):
                    raise OpError('RegistryRejected', 'BAD_IDENTIFIER')
            elif k == 'CONCEPT':
                if not ident_ok(d['id']):
                    raise OpError('RegistryRejected', 'BAD_IDENTIFIER')
                concepts.add(d['id'])
            elif k == 'PREDICATE':
                if not ident_ok(d['id']):
                    raise OpError('RegistryRejected', 'BAD_IDENTIFIER')
                seen = set()
                for role, _ in d['roles']:
                    if not ident_ok(role):
                        raise OpError('RegistryRejected', 'BAD_IDENTIFIER')
                    if role in seen:
                        raise OpError('RegistryRejected', 'DUPLICATE_ROLE')
                    seen.add(role)
                sig = (d['id'], d['ver'], tuple(sorted(d['roles'])))
                key = '%s@%d' % (d['id'], d['ver'])
                old = preds.get(key)
                if old is None:
                    preds[key] = sig
                elif old != sig:
                    raise OpError('RegistryRejected', 'CONFLICTING_DEFINITION')
            elif k == 'DOMAIN':
                if not ident_ok(d['ctx']) or not ident_ok(d['id']):
                    raise OpError('RegistryRejected', 'BAD_IDENTIFIER')
                mem = []
                for m in d['members']:
                    if m[0] == 'raw':
                        tok = m[1]
                        if ':' in tok:
                            raise OpError('RegistryRejected', 'MEMBER_TYPE')
                        if not ident_ok(tok):
                            raise OpError('RegistryRejected', 'BAD_IDENTIFIER')
                        if tok not in entities:
                            raise OpError('RegistryRejected', 'UNKNOWN_ENTITY')
                        mem.append((tok, ('ref', tok)))
                    else:
                        _, kind, val, tok = m
                        if kind != d['mtype']:
                            raise OpError('RegistryRejected', 'MEMBER_TYPE')
                        mem.append((tok, ('value', kind, val)))
                mem.sort(key=lambda x: x[0])
                for i in range(1, len(mem)):
                    if mem[i][0] == mem[i - 1][0]:
                        raise OpError('RegistryRejected', 'DUPLICATE_MEMBER')
                dom = Domain(d['ctx'], d['id'], d['mtype'], d['complete'], mem)
                old = domains.get((d['ctx'], d['id']))
                if old is None:
                    domains[(d['ctx'], d['id'])] = dom
                elif not same_domain(old, dom):
                    raise OpError('RegistryRejected', 'CONFLICTING_DEFINITION')
        self.snaps.append(Snapshot(len(self.snaps), frozenset(entities), frozenset(concepts),
                                   preds, domains))
        self.pending = []


def canon_sig(snap, key):
    pred, ver, roles = snap.predicates[key]
    return '(predicate %s %d%s)' % (pred, ver, ''.join(' (role %s %s)' % (r, t) for r, t in roles))


def registry_digest(snap):
    parts = ['generation %d\n' % snap.gen]
    for e in sorted(snap.entities):
        parts.append('entity %s\n' % e)
    for c in sorted(snap.concepts):
        parts.append('concept %s\n' % c)
    for k in sorted(snap.predicates):
        parts.append('predicate %s %s\n' % (k, canon_sig(snap, k)))
    for key in sorted(snap.domains):
        d = snap.domains[key]
        parts.append('domain %s %s %s %s %s\n' % (d.ctx, d.did, d.mtype,
                                                 'complete' if d.complete else 'incomplete',
                                                 ' '.join(d.tokens())))
    return sha(''.join(parts))


# ---------------------------------------------------------------- validation (file 01 s.4, file 02, amendment 02)

def t_type(t):
    if t[0] == 'var':
        return t[2]
    if t[0] == 'ref':
        return 'entity'
    return t[1]


class Validator(object):
    """Single left-to-right pass. Binder names are resolved to de Bruijn indices here."""

    def __init__(self, snap, ctx):
        self.snap = snap
        self.ctx = ctx

    def prop(self, node, scope):
        if isinstance(node, str):
            if node == 'true':
                return ('true',)
            if node == 'false':
                return ('false',)
            raise OpError('InvalidExpression', 'SYNTAX')
        if not node or not isinstance(node[0], str):
            raise OpError('InvalidExpression', 'SYNTAX')
        head = node[0]
        n = len(node)
        if head == 'not':
            if n != 2:
                raise OpError('InvalidExpression', 'SYNTAX')
            return ('not', self.prop(node[1], scope))
        if head in ('and', 'or'):
            if n - 1 < 2:
                raise OpError('InvalidExpression', 'ARITY')
            return (head, [self.prop(c, scope) for c in node[1:]])
        if head in ('exists', 'forall'):
            if n != 4:
                raise OpError('InvalidExpression', 'SYNTAX')
            name = binder_name(node[1])
            dom_id = expr_ident(str_tok(node[2]))
            dom = lookup_domain(self.snap, self.ctx, dom_id)
            if len(scope) + 1 > LIMIT_BINDER:
                raise OpError('ResourceLimit', 'BINDER_DEPTH')
            body = self.prop(node[3], scope + [(name, dom.mtype)])
            return (head, dom_id, dom.mtype, body)
        if head == 'rel':
            if n < 2:
                raise OpError('InvalidExpression', 'SYNTAX')
            ptok = str_tok(node[1])
            pred_s, sep, ver_s = ptok.partition('@')
            if not sep:
                raise OpError('InvalidExpression', 'SYNTAX')
            pred = expr_ident(pred_s)
            if DEC_RE.fullmatch(ver_s) is None:
                raise OpError('InvalidExpression', 'SYNTAX')
            key = '%s@%s' % (pred, ver_s)
            sig = self.snap.predicates.get(key)
            if sig is None:
                raise OpError('InvalidExpression', 'UNKNOWN_PREDICATE')
            if n - 2 > LIMIT_ARITY:
                raise OpError('ResourceLimit', 'ARITY')
            roles = dict(sig[2])
            seen = set()
            binds = []
            for b in node[2:]:
                if not isinstance(b, list) or len(b) != 2 or not isinstance(b[0], str):
                    raise OpError('InvalidExpression', 'SYNTAX')
                role = expr_ident(b[0])
                if role in seen:
                    raise OpError('InvalidExpression', 'DUPLICATE_ROLE')
                seen.add(role)
                if role not in roles:
                    raise OpError('InvalidExpression', 'UNDECLARED_ROLE')
                t = self.term(b[1], scope)
                if t_type(t) != roles[role]:
                    raise OpError('TypeMismatch', 'ROLE_TYPE')
                binds.append((role, t))
            for role, _ in sig[2]:
                if role not in seen:
                    raise OpError('InvalidExpression', 'MISSING_ROLE')
            return ('rel', key, pred, sig[1], binds)
        if head == 'type':
            if n != 3:
                raise OpError('InvalidExpression', 'SYNTAX')
            t = self.term(node[1], scope)
            if t_type(t) != 'entity':
                raise OpError('TypeMismatch', 'TYPE_TERM')
            concept = expr_ident(str_tok(node[2]))
            if concept not in self.snap.concepts:
                raise OpError('InvalidExpression', 'UNKNOWN_CONCEPT')
            return ('type', t, concept)
        if head == 'equal':
            if n != 3:
                raise OpError('InvalidExpression', 'SYNTAX')
            a = self.term(node[1], scope)
            b = self.term(node[2], scope)
            if t_type(a) != t_type(b):
                raise OpError('TypeMismatch', 'EQUAL_TYPES')
            return ('equal', a, b)
        raise OpError('InvalidExpression', 'SYNTAX')

    def term(self, node, scope):
        if isinstance(node, str):
            if node.startswith('$'):
                name = expr_ident(node[1:])
                for pos in range(len(scope) - 1, -1, -1):
                    if scope[pos][0] == name:
                        return ('var', len(scope) - 1 - pos, scope[pos][1])
                raise OpError('ScopeViolation', 'UNBOUND_VARIABLE')
            raise OpError('InvalidExpression', 'SYNTAX')
        if not node or not isinstance(node[0], str):
            raise OpError('InvalidExpression', 'SYNTAX')
        head = node[0]
        if head == 'ref':
            if len(node) != 2:
                raise OpError('InvalidExpression', 'SYNTAX')
            e = expr_ident(str_tok(node[1]))
            if e not in self.snap.entities:
                raise OpError('InvalidExpression', 'UNKNOWN_ENTITY')
            return ('ref', e)
        if head == 'value':
            if len(node) == 2 and isinstance(node[1], str) and node[1] in LITERAL_KINDS:
                raise OpError('InvalidExpression', 'BAD_LITERAL')
            if len(node) != 3:
                raise OpError('InvalidExpression', 'SYNTAX')
            kind = str_tok(node[1])
            payload = str_tok(node[2])
            try:
                v = parse_literal(kind, payload)
            except LitError as e:
                if e.code == 'LITERAL':
                    raise OpError('ResourceLimit', 'LITERAL')
                raise OpError('InvalidExpression', e.code)
            return ('value', kind, v)
        raise OpError('InvalidExpression', 'SYNTAX')


# ---------------------------------------------------------------- canonical form (file 01 s.5-6, amendment 02 s.1)

def enc_term(t):
    k = t[0]
    if k == 'var':
        return '(var %d)' % t[1]
    if k == 'ref':
        return '(ref %s)' % t[1]
    kind, v = t[1], t[2]
    if kind == 'bool':
        return '(value bool true)' if v else '(value bool false)'
    if kind in ('i64', 'u64'):
        return '(value %s %d)' % (kind, v)
    return '(value str empty)' if v == b'' else '(value str %s)' % v.hex()


def enc_rel(key, binds):
    return '(' + ' '.join(['rel', key] + ['(%s %s)' % (r, enc_term(t)) for r, t in binds]) + ')'


def enc_prop(p):
    k = p[0]
    if k == 'true':
        return 'true'
    if k == 'false':
        return 'false'
    if k == 'not':
        return '(not %s)' % enc_prop(p[1])
    if k in ('and', 'or'):
        return '(%s %s)' % (k, ' '.join(enc_prop(c) for c in p[1]))
    if k in ('exists', 'forall'):
        return '(%s %s %s)' % (k, p[1], enc_prop(p[3]))
    if k == 'rel':
        return enc_rel(p[1], p[4])
    if k == 'type':
        return '(type %s %s)' % (enc_term(p[1]), p[2])
    return '(equal %s %s)' % (enc_term(p[1]), enc_term(p[2]))


def canon(p):
    k = p[0]
    if k in ('true', 'false'):
        return p
    if k == 'not':
        return ('not', canon(p[1]))
    if k in ('and', 'or'):
        flat = []
        for c in p[1]:
            cc = canon(c)
            if cc[0] == k:
                flat.extend(cc[1])
            else:
                flat.append(cc)
        keyed = sorted(((enc_prop(c), c) for c in flat), key=lambda x: x[0])
        uniq = []
        prev = None
        for e, c in keyed:
            if e != prev:
                uniq.append((e, c))
                prev = e
        if len(uniq) == 1:
            return uniq[0][1]
        return (k, [c for _, c in uniq])
    if k in ('exists', 'forall'):
        return (k, p[1], p[2], canon(p[3]))
    if k == 'rel':
        return ('rel', p[1], p[2], p[3], sorted(p[4], key=lambda rb: rb[0]))
    return p


def rel_keys(p, out):
    k = p[0]
    if k == 'rel':
        out.add(p[1])
    elif k == 'not':
        rel_keys(p[1], out)
    elif k in ('and', 'or'):
        for c in p[1]:
            rel_keys(c, out)
    elif k in ('exists', 'forall'):
        rel_keys(p[3], out)
    return out


def sig_block(snap, ctext, keys):
    lines = []
    for key in sorted(keys):
        lines.append('sig %s %s' % (key, sha('grimoire.signature.v2\n' + canon_sig(snap, key))))
    return ctext + '\n' + '\n'.join(lines)


# ---------------------------------------------------------------- evidence and evaluation (file 01 s.11-14)

class CtxState(object):
    def __init__(self):
        self.assertions = []   # list of (id, canonical text, registry generation)
        self.records = 0       # admitted record count = evidence generation
        self.first_pos = {}    # canonical atom -> lowest positive record sequence
        self.first_neg = {}    # canonical atom -> lowest negative record sequence
        self.receipts = {}     # receipt id -> (digest, sequence)


class Evaluator(object):
    def __init__(self, snap, cs, ctx, budget):
        self.snap = snap
        self.cs = cs
        self.ctx = ctx
        self.budget = budget
        self.steps = 0
        self.E = cs.records

    def charge(self):
        if self.steps >= self.budget:
            raise BudgetExhausted()
        self.steps += 1

    def status(self, key):
        p = self.cs.first_pos.get(key)
        n = self.cs.first_neg.get(key)
        return (p is not None and p <= self.E, n is not None and n <= self.E)

    @staticmethod
    def val(t, env):
        if t[0] == 'var':
            return env[len(env) - 1 - t[1]]
        return t

    def eval(self, p, env):
        self.charge()
        k = p[0]
        if k == 'true':
            return (True, False)
        if k == 'false':
            return (False, True)
        if k == 'rel':
            return self.status(enc_rel(p[1], [(r, self.val(t, env)) for r, t in p[4]]))
        if k == 'type':
            return self.status('(type %s %s)' % (enc_term(self.val(p[1], env)), p[2]))
        if k == 'equal':
            same = self.val(p[1], env) == self.val(p[2], env)
            return (True, False) if same else (False, True)
        if k == 'not':
            s = self.eval(p[1], env)
            return (s[1], s[0])
        if k in ('and', 'or'):
            acc = None
            for c in p[1]:
                s = self.eval(c, env)
                if acc is None:
                    acc = s
                elif k == 'and':
                    acc = (acc[0] and s[0], acc[1] or s[1])
                else:
                    acc = (acc[0] or s[0], acc[1] and s[1])
            return acc
        # exists / forall
        dom = self.snap.domains[(self.ctx, p[1])]
        if dom.complete:
            acc = (False, True) if k == 'exists' else (True, False)
            for _, v in dom.members:
                self.charge()
                s = self.eval(p[3], env + [v])
                if k == 'exists':
                    acc = (acc[0] or s[0], acc[1] and s[1])
                else:
                    acc = (acc[0] and s[0], acc[1] or s[1])
            return acc
        if k == 'exists':
            pos = False
            for _, v in dom.members:
                self.charge()
                pos = pos or self.eval(p[3], env + [v])[0]
            return (bool(pos), False)
        neg = False
        for _, v in dom.members:
            self.charge()
            neg = neg or self.eval(p[3], env + [v])[1]
        return (False, bool(neg))


# ---------------------------------------------------------------- runner (file 05)

def evaluate_budget_arg(budget):
    if budget > LIMIT_STEPS:
        raise OpError('ResourceLimit', 'STEPS')


class Runner(object):
    def __init__(self):
        self.fid = None
        self.out = []
        self.reg = Registry()
        self.ctxs = {}

    def ctx_state(self, ctx):
        cs = self.ctxs.get(ctx)
        if cs is None:
            cs = CtxState()
            self.ctxs[ctx] = cs
        return cs

    def emit(self, op, body):
        self.out.append('%s\t%s\t%s' % (self.fid, op, body))

    def emit_error(self, op, cls, code):
        self.emit(op, 'OP_ERROR\t%s\t%s' % (cls, code))

    # -- dispatch
    def statement(self, lineno, s):
        toks = [(m.start(), m.group(0)) for m in TOKEN_RE.finditer(s)]
        kw = toks[0][1]
        if self.fid is None and kw != 'FIXTURE':
            raise FormatError('statement before FIXTURE at line %d' % lineno)
        if kw == 'FIXTURE':
            if self.fid is not None or len(toks) != 2:
                raise FormatError('bad FIXTURE at line %d' % lineno)
            if not ident_ok(toks[1][1]) or blen(toks[1][1]) > LIMIT_IDENT:
                raise FormatError('bad FIXTURE id at line %d' % lineno)
            self.fid = toks[1][1]
        elif kw in ('ENTITY', 'CONCEPT'):
            self.decl_simple(lineno, toks, kw)
        elif kw == 'PREDICATE':
            self.decl_predicate(lineno, toks)
        elif kw == 'DOMAIN':
            self.decl_domain(lineno, toks)
        elif kw == 'PUBLISH':
            self.publish_stmt(lineno, toks)
        elif kw == 'ASSERT':
            self.assert_stmt(lineno, s, toks)
        elif kw == 'ADMIT':
            self.admit_stmt(lineno, s, toks)
        elif kw in ('ASK', 'FIND'):
            self.query(lineno, s, toks, kw == 'FIND')
        elif kw == 'STATE':
            self.state_stmt(lineno, toks)
        else:
            raise FormatError('unknown statement %s at line %d' % (kw, lineno))

    # -- declarations (print nothing on success; deferred checks happen at PUBLISH)
    def decl_simple(self, lineno, toks, kind):
        if len(toks) != 2:
            raise FormatError('bad %s at line %d' % (kind, lineno))
        ident = toks[1][1]
        if blen(ident) > LIMIT_IDENT:
            self.emit('line:%d' % lineno, 'OP_ERROR\tResourceLimit\tIDENTIFIER')
            return
        self.reg.pending.append({'kind': kind, 'line': lineno, 'id': ident})

    def decl_predicate(self, lineno, toks):
        if len(toks) < 3:
            raise FormatError('bad PREDICATE at line %d' % lineno)
        pid = toks[1][1]
        ver = toks[2][1]
        if DEC_RE.fullmatch(ver) is None:
            raise FormatError('non-canonical version at line %d' % lineno)
        roles = []
        for _, tok in toks[3:]:
            role, sep, rtype = tok.rpartition(':')
            if not sep or role == '' or rtype not in TYPES:
                raise FormatError('bad role token at line %d' % lineno)
            roles.append((role, rtype))
        op = 'line:%d' % lineno
        if blen(pid) > LIMIT_IDENT:
            self.emit_error(op, 'ResourceLimit', 'IDENTIFIER')
            return
        if len(roles) > LIMIT_ARITY:
            self.emit_error(op, 'ResourceLimit', 'ARITY')
            return
        for role, _ in roles:
            if blen(role) > LIMIT_IDENT:
                self.emit_error(op, 'ResourceLimit', 'IDENTIFIER')
                return
        self.reg.pending.append({'kind': 'PREDICATE', 'line': lineno, 'id': pid,
                                 'ver': int(ver), 'roles': roles})

    def decl_domain(self, lineno, toks):
        if len(toks) < 5:
            raise FormatError('bad DOMAIN at line %d' % lineno)
        ctx, did, mtype, comp = toks[1][1], toks[2][1], toks[3][1], toks[4][1]
        if mtype not in TYPES or comp not in ('complete', 'incomplete'):
            raise FormatError('bad DOMAIN header at line %d' % lineno)
        members = []
        for _, tok in toks[5:]:
            if mtype == 'entity':
                members.append(('raw', tok))
                continue
            kind, sep, payload = tok.partition(':')
            if not sep or kind not in LITERAL_KINDS:
                raise FormatError('bad member token at line %d' % lineno)
            try:
                val = parse_literal(kind, payload)
            except LitError as e:
                if e.code == 'LITERAL':
                    members.append(('long', tok))
                    continue
                raise FormatError('malformed member at line %d' % lineno)
            members.append(('lit', kind, val, tok))
        op = 'line:%d' % lineno
        if blen(ctx) > LIMIT_IDENT or blen(did) > LIMIT_IDENT:
            self.emit_error(op, 'ResourceLimit', 'IDENTIFIER')
            return
        if len(members) > LIMIT_DOMAIN:
            self.emit_error(op, 'ResourceLimit', 'DOMAIN')
            return
        for m in members:
            if m[0] == 'raw' and blen(m[1]) > LIMIT_IDENT:
                self.emit_error(op, 'ResourceLimit', 'IDENTIFIER')
                return
            if m[0] == 'long':
                self.emit_error(op, 'ResourceLimit', 'LITERAL')
                return
        self.reg.pending.append({'kind': 'DOMAIN', 'line': lineno, 'ctx': ctx, 'id': did,
                                 'mtype': mtype, 'complete': comp == 'complete',
                                 'members': members})

    def publish_stmt(self, lineno, toks):
        if len(toks) != 1:
            raise FormatError('bad PUBLISH at line %d' % lineno)
        try:
            self.reg.publish()
        except OpError as e:
            self.emit_error('line:%d' % lineno, e.cls, e.code)

    # -- evidence
    def assert_stmt(self, lineno, s, toks):
        if len(toks) < 3:
            raise FormatError('bad ASSERT at line %d' % lineno)
        op = 'line:%d' % lineno
        expr = s[toks[2][0]:]
        try:
            ctx = expr_ident(toks[1][1])
            tree, nodes = parse_expr(expr)
            scan_reserved(tree)
            snap = self.reg.snaps[self.reg.latest]
            prop = Validator(snap, ctx).prop(tree, [])
            check_nodes(nodes)
            ctext = enc_prop(canon(prop))
            check_canon(ctext)
        except OpError as e:
            self.emit_error(op, e.cls, e.code)
            return
        cs = self.ctx_state(ctx)
        aid = 'A%d' % (len(cs.assertions) + 1)
        cs.assertions.append((aid, ctext, self.reg.latest))
        self.emit(op, 'ASSERT\tRECORDED\t%s' % aid)

    def admit_stmt(self, lineno, s, toks):
        if len(toks) < 6:
            raise FormatError('bad ADMIT at line %d' % lineno)
        ctx_tok, rid, pol = toks[1][1], toks[2][1], toks[3][1]
        if pol not in ('positive', 'negative'):
            raise FormatError('bad polarity at line %d' % lineno)
        ground = s[toks[4][0]:toks[-1][0]].strip(WS)
        source = toks[-1][1]
        op = rid
        try:
            ctx = expr_ident(ctx_tok)
            if blen(rid) > LIMIT_IDENT:
                raise OpError('ResourceLimit', 'IDENTIFIER')
            if not ident_ok(rid):
                raise OpError('AdmissionRejected', 'BAD_RECEIPT')
            G = self.reg.latest
            snap = self.reg.snaps[G]
            tree, nodes = parse_expr(ground)
            scan_reserved(tree)
            atom = Validator(snap, ctx).prop(tree, [])
            check_nodes(nodes)
            if atom[0] not in ('rel', 'type'):
                raise OpError('AdmissionRejected', 'NOT_GROUND_ATOMIC')
            ctext = enc_prop(canon(atom))
            check_canon(ctext)
            if source.startswith('owner:'):
                label = source[len('owner:'):]
                if not ident_ok(label) or blen(label) > LIMIT_IDENT:
                    raise OpError('AdmissionRejected', 'BAD_SOURCE')
            elif source.startswith('assertion:'):
                aid = source[len('assertion:'):]
                if not ident_ok(aid) or blen(aid) > LIMIT_IDENT:
                    raise OpError('AdmissionRejected', 'BAD_SOURCE')
                cs0 = self.ctxs.get(ctx)
                found = None
                if cs0 is not None:
                    for i, t, g in cs0.assertions:
                        if i == aid:
                            found = (t, g)
                if found is None or found[1] != G or found[0] != ctext:
                    raise OpError('AdmissionRejected', 'SOURCE_MISMATCH')
            else:
                raise OpError('AdmissionRejected', 'BAD_SOURCE')
        except OpError as e:
            self.emit_error(op, e.cls, e.code)
            return
        cs = self.ctx_state(ctx)
        dg = sha('grimoire.receipt.v2\n' + ctx + '\n' + rid + '\n' + pol + '\n' + ctext + '\n'
                 + source + '\n' + str(G))
        if rid in cs.receipts:
            old_dg, old_seq = cs.receipts[rid]
            if old_dg == dg:
                self.emit(op, 'ADMIT\tREPLAYED\t%d' % old_seq)
            else:
                self.emit_error(op, 'AdmissionRejected', 'RECEIPT_CONFLICT')
            return
        cs.records += 1
        seq = cs.records
        table = cs.first_pos if pol == 'positive' else cs.first_neg
        if ctext not in table:
            table[ctext] = seq
        cs.receipts[rid] = (dg, seq)
        self.emit(op, 'ADMIT\tACCEPTED\t%d' % seq)

    def state_stmt(self, lineno, toks):
        if len(toks) != 2:
            raise FormatError('bad STATE at line %d' % lineno)
        op = 'line:%d' % lineno
        try:
            ctx = expr_ident(toks[1][1])
        except OpError as e:
            self.emit_error(op, e.cls, e.code)
            return
        cs = self.ctx_state(ctx)
        G = self.reg.latest
        ids = ','.join(a[0] for a in cs.assertions)
        receipts = ','.join('%s=%s' % (rid, cs.receipts[rid][0]) for rid in sorted(cs.receipts))
        self.emit(op, 'STATE\t%s\tregistry:%d\tregistry_digest=%s\tassertions=%s\tadmitted=%d'
                  '\tevidence=%d\treceipts=%s'
                  % (ctx, G, registry_digest(self.reg.snaps[G]), ids, cs.records, cs.records,
                     receipts))

    # -- queries
    def query(self, lineno, s, toks, is_find):
        if len(toks) < 5:
            raise FormatError('bad query at line %d' % lineno)
        qid, ctx_tok, gtok = toks[1][1], toks[2][1], toks[3][1]
        if not gtok.startswith('@') or DEC_RE.fullmatch(gtok[1:]) is None:
            raise FormatError('bad generation token at line %d' % lineno)
        gen = int(gtok[1:])
        idx = 4
        budget = LIMIT_STEPS
        if toks[4][1].startswith('budget='):
            bs = toks[4][1][len('budget='):]
            if DEC_RE.fullmatch(bs) is None:
                raise FormatError('bad budget at line %d' % lineno)
            budget = int(bs)
            idx = 5
        if idx >= len(toks):
            raise FormatError('missing expression at line %d' % lineno)
        expr = s[toks[idx][0]:]
        try:
            ctx = expr_ident(ctx_tok)
            if gen > self.reg.latest:
                raise OpError('GenerationMismatch', '')
            evaluate_budget_arg(budget)
            tree, nodes = parse_expr(expr)
            scan_reserved(tree)
            snap = self.reg.snaps[gen]
            if is_find:
                if not isinstance(tree, list) or len(tree) != 4 or tree[0] != 'find':
                    raise OpError('InvalidExpression', 'SYNTAX')
                name = binder_name(tree[1])
                dom_id = expr_ident(str_tok(tree[2]))
                dom = lookup_domain(snap, ctx, dom_id)
                body = Validator(snap, ctx).prop(tree[3], [(name, dom.mtype)])
                check_nodes(nodes)
                cb = canon(body)
                ctext = '(find %s %s)' % (dom_id, enc_prop(cb))
            else:
                prop = Validator(snap, ctx).prop(tree, [])
                check_nodes(nodes)
                cb = canon(prop)
                ctext = enc_prop(cb)
            check_canon(ctext)
        except OpError as e:
            self.emit_error(qid, e.cls, e.code)
            return
        cs = self.ctx_state(ctx)
        E = cs.records
        ev = Evaluator(snap, cs, ctx, budget)
        keys = rel_keys(cb, set())
        block = sig_block(snap, ctext, keys)
        prov = 'fixture:%s:line:%d' % (self.fid, lineno)
        snapstr = 'ctx:%s;registry:%d;evidence:%d;domain:%d' % (ctx, gen, E, gen)
        if not is_find:
            try:
                st = ev.eval(cb, [])
            except BudgetExhausted:
                self.emit(qid, 'ASK\tINCOMPLETE\tBUDGET_EXHAUSTED\tsteps=%d' % ev.steps)
                return
            sem = sha('grimoire.semantic.v2\n' + block)
            src = sha('grimoire.source.v2\n' + expr)
            inst = sha('grimoire.instance.v2\n' + sem + '\ncontext ' + ctx + '\nregistry ' + str(gen)
                       + '\nevidence ' + str(E) + '\ndomain ' + str(gen) + '\nprovenance ' + prov)
            self.emit(qid, 'ASK\tCOMPLETE\t%s\tsteps=%d\tsnapshot=%s\tsource=%s\tsemantic=%s\tinstance=%s'
                      % (STATUS_NAME[st], ev.steps, snapstr, src, sem, inst))
            return
        classified = []
        nxt = None
        for tok, v in dom.members:
            try:
                ev.charge()
                st = ev.eval(cb, [v])
            except BudgetExhausted:
                nxt = tok
                break
            classified.append('%s=%s' % (tok, STATUS_NAME[st]))
        classes = ','.join(classified)
        sem = sha('grimoire.query.semantic.v3\n' + block)
        src = sha('grimoire.query.source.v3\n' + expr)
        inst = sha('grimoire.query.instance.v3\n' + sem + '\ncontext ' + ctx + '\nregistry ' + str(gen)
                   + '\nevidence ' + str(E) + '\ndomain ' + str(gen) + '\nprovenance ' + prov)
        dcomp = 'complete' if dom.complete else 'incomplete'
        if nxt is None:
            self.emit(qid, 'FIND\tCOMPLETE\tdomain=%s\tsteps=%d\tsnapshot=%s\tsource=%s\tsemantic=%s'
                      '\tinstance=%s\tclasses=%s'
                      % (dcomp, ev.steps, snapstr, src, sem, inst, classes))
        else:
            self.emit(qid, 'FIND\tINCOMPLETE\tBUDGET_EXHAUSTED\tdomain=%s\tsteps=%d\tsnapshot=%s'
                      '\tsource=%s\tsemantic=%s\tinstance=%s\tclasses=%s\tnext=%s'
                      % (dcomp, ev.steps, snapstr, src, sem, inst, classes, nxt))


def run_fixture(path):
    with open(path, 'rb') as fh:
        raw = fh.read()
    try:
        text = raw.decode('utf-8')
    except UnicodeDecodeError:
        raise FormatError('fixture is not valid UTF-8')
    runner = Runner()
    for lineno, line in enumerate(text.split('\n'), 1):
        s = line.strip(WS)
        if not s or s.startswith('#'):
            continue
        runner.statement(lineno, s)
    if runner.fid is None:
        raise FormatError('no FIXTURE statement')
    return runner.out


def main(argv):
    if len(argv) != 2:
        sys.stderr.write('usage: gr00_cleanroom_reference.py <fixture-file>\n')
        return 2
    try:
        out = run_fixture(argv[1])
    except FormatError as e:
        sys.stderr.write('format error: %s\n' % e)
        return 2
    except OSError as e:
        sys.stderr.write('cannot read fixture: %s\n' % e)
        return 1
    if out:
        sys.stdout.buffer.write(('\n'.join(out) + '\n').encode('utf-8'))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
