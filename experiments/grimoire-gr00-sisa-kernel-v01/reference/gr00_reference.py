#!/usr/bin/env python3
"""Independent stdlib reference evaluator for GR-00 SISA-K0 (development scope).

Written from the contracts in contracts/ (math, canonicalization, conformance), not
translated from the Rust kernel. Standard library only.

Usage: python -I reference/gr00_reference.py <fixture-file> > out.txt
"""
import hashlib
import re
import sys

WS = ' \t\r\n\f'          # ASCII whitespace, per the canonicalization contract
IDENT = re.compile(r'[A-Za-z0-9_][A-Za-z0-9_.:\-]*')
DIGITS = re.compile(r'[0-9]+')
UNKNOWN = (False, False)
SUPPORTED = (True, False)
REFUTED = (False, True)
BOTH = (True, True)


class KernelFault(Exception):
    def __init__(self, code):
        super().__init__(code)
        self.code = code


class FormatFault(Exception):
    def __init__(self, line, reason):
        super().__init__(reason)
        self.line = line
        self.reason = reason


def is_ident(s):
    return IDENT.fullmatch(s) is not None


def words(s):
    return [w for w in re.split(r'[ \t\r\n\f]+', s) if w]


def split_head(line):
    stripped = line.strip(WS)
    i = 0
    while i < len(stripped) and stripped[i] not in WS:
        i += 1
    return stripped[:i], stripped[i:].strip(WS)


def take_words(s, count):
    got = []
    rest = s
    for _ in range(count):
        t = rest.lstrip(WS)
        if not t:
            return None
        i = 0
        while i < len(t) and t[i] not in WS:
            i += 1
        got.append(t[:i])
        rest = t[i:]
    return got, rest.strip(WS)


# --- four-valued algebra (contract section 2) ---

def e_not(a):
    return (a[1], a[0])


def e_and(a, b):
    return (a[0] and b[0], a[1] or b[1])


def e_or(a, b):
    return (a[0] or b[0], a[1] and b[1])


LABELS = {UNKNOWN: 'UNKNOWN', SUPPORTED: 'SUPPORTED', REFUTED: 'REFUTED', BOTH: 'BOTH'}


# --- model: registry, ledger, domains (contract sections 5-6) ---

class Model:
    def __init__(self):
        self.arities = {}
        self.domains = {}
        self.view = {}
        self.history = []

    def register(self, name, arity):
        if not is_ident(name):
            raise KernelFault('BAD_IDENTIFIER')
        if name in self.arities:
            if self.arities[name] != arity:
                raise KernelFault('ARITY_CONFLICT')
            return
        self.arities[name] = arity

    def declare_domain(self, name, complete, members):
        if not is_ident(name):
            raise KernelFault('BAD_IDENTIFIER')
        if name in self.domains:
            raise KernelFault('DUPLICATE_DOMAIN')
        seen = []
        for m in members:
            if not is_ident(m):
                raise KernelFault('BAD_IDENTIFIER')
            if m in seen:
                raise KernelFault('DUPLICATE_MEMBER')
            seen.append(m)
        self.domains[name] = (complete, sorted(seen))

    def assert_fact(self, ctx, positive, pred, args):
        if not is_ident(ctx):
            raise KernelFault('BAD_IDENTIFIER')
        if pred not in self.arities:
            raise KernelFault('UNKNOWN_PREDICATE')
        if self.arities[pred] != len(args):
            raise KernelFault('ARITY_MISMATCH')
        for a in args:
            if not is_ident(a):
                raise KernelFault('BAD_IDENTIFIER')
        self.history.append((len(self.history) + 1, ctx, positive, pred, tuple(args)))
        key = (ctx, pred, tuple(args))
        pos, neg = self.view.get(key, UNKNOWN)
        if positive:
            pos = True
        else:
            neg = True
        self.view[key] = (pos, neg)

    def evidence(self, ctx, pred, args):
        return self.view.get((ctx, pred, tuple(args)), UNKNOWN)


# --- parser (contract section 2 of canonicalization) ---

def tokenize(src):
    tokens = []
    cur = ''
    for ch in src:
        if ch in '()':
            if cur:
                tokens.append(cur)
                cur = ''
            tokens.append(ch)
        elif ch in WS:
            if cur:
                tokens.append(cur)
                cur = ''
        else:
            cur += ch
    if cur:
        tokens.append(cur)
    return tokens


def read_tree(tokens):
    pos = [0]

    def rd():
        if pos[0] >= len(tokens):
            raise KernelFault('SYNTAX')
        tok = tokens[pos[0]]
        pos[0] += 1
        if tok == '(':
            items = []
            while True:
                if pos[0] >= len(tokens):
                    raise KernelFault('SYNTAX')
                if tokens[pos[0]] == ')':
                    pos[0] += 1
                    return items
                items.append(rd())
        if tok == ')':
            raise KernelFault('SYNTAX')
        return tok

    tree = rd()
    if pos[0] != len(tokens):
        raise KernelFault('SYNTAX')
    return tree


def term(node):
    if not isinstance(node, str):
        raise KernelFault('SYNTAX')
    if node.startswith('$'):
        name = node[1:]
        if not is_ident(name):
            raise KernelFault('BAD_IDENTIFIER')
        return ('var', name)
    if not is_ident(node):
        raise KernelFault('BAD_IDENTIFIER')
    return ('ent', node)


def to_formula(node, model):
    if isinstance(node, str):
        if node == 'true':
            return ('true',)
        if node == 'false':
            return ('false',)
        raise KernelFault('SYNTAX')
    if not node or not isinstance(node[0], str):
        raise KernelFault('SYNTAX')
    head = node[0]
    args = node[1:]
    n = len(args)
    if head == 'not' and n == 1:
        return ('not', to_formula(args[0], model))
    if head in ('and', 'or') and n == 2:
        left = to_formula(args[0], model)
        right = to_formula(args[1], model)
        return (head, left, right)
    if head == 'eq' and n == 2:
        left = term(args[0])
        right = term(args[1])
        return ('eq', left, right)
    if head in ('exists', 'forall') and n == 3:
        v = args[0]
        if not isinstance(v, str):
            raise KernelFault('SYNTAX')
        if not v.startswith('$'):
            raise KernelFault('SYNTAX')
        vn = v[1:]
        if not is_ident(vn):
            raise KernelFault('BAD_IDENTIFIER')
        dom = args[1]
        if not isinstance(dom, str):
            raise KernelFault('SYNTAX')
        if not is_ident(dom):
            raise KernelFault('BAD_IDENTIFIER')
        body = to_formula(args[2], model)
        return (head, vn, dom, body)
    if head == 'apply' and n >= 1:
        pred = args[0]
        if not isinstance(pred, str):
            raise KernelFault('SYNTAX')
        terms = [term(a) for a in args[1:]]
        if pred not in model.arities:
            raise KernelFault('UNKNOWN_PREDICATE')
        if model.arities[pred] != len(terms):
            raise KernelFault('ARITY_MISMATCH')
        return ('apply', pred, terms)
    raise KernelFault('SYNTAX')


def parse(src, model):
    return to_formula(read_tree(tokenize(src)), model)


def term_text(t):
    return t[1] if t[0] == 'ent' else '$' + t[1]


def canon(f):
    k = f[0]
    if k == 'true':
        return 'true'
    if k == 'false':
        return 'false'
    if k == 'apply':
        return '(' + ' '.join(['apply', f[1]] + [term_text(t) for t in f[2]]) + ')'
    if k == 'eq':
        return '(eq %s %s)' % (term_text(f[1]), term_text(f[2]))
    if k == 'not':
        return '(not %s)' % canon(f[1])
    if k in ('and', 'or'):
        return '(%s %s %s)' % (k, canon(f[1]), canon(f[2]))
    return '(%s $%s %s %s)' % (k, f[1], f[2], canon(f[3]))


def digest(canonical):
    return hashlib.sha256(('grimoire.formula.v1\n' + canonical).encode('utf-8')).hexdigest()


# --- evaluation (contract sections 3-7) ---

def resolve(t, env):
    if t[0] == 'ent':
        return t[1]
    if t[1] not in env:
        raise KernelFault('UNBOUND_VARIABLE')
    return env[t[1]]


def evaluate(m, ctx, f, env):
    k = f[0]
    if k == 'true':
        return SUPPORTED
    if k == 'false':
        return REFUTED
    if k == 'apply':
        args = [resolve(t, env) for t in f[2]]
        return m.evidence(ctx, f[1], args)
    if k == 'eq':
        x = resolve(f[1], env)
        y = resolve(f[2], env)
        return SUPPORTED if x == y else UNKNOWN
    if k == 'not':
        return e_not(evaluate(m, ctx, f[1], env))
    if k == 'and':
        a = evaluate(m, ctx, f[1], env)
        b = evaluate(m, ctx, f[2], env)
        return e_and(a, b)
    if k == 'or':
        a = evaluate(m, ctx, f[1], env)
        b = evaluate(m, ctx, f[2], env)
        return e_or(a, b)
    # exists / forall
    var, dom, body = f[1], f[2], f[3]
    if dom not in m.domains:
        raise KernelFault('UNKNOWN_DOMAIN')
    complete, members = m.domains[dom]
    exists = (k == 'exists')
    acc = REFUTED if exists else SUPPORTED
    for member in members:
        inner = dict(env)
        inner[var] = member
        value = evaluate(m, ctx, body, inner)
        acc = e_or(acc, value) if exists else e_and(acc, value)
    if complete:
        return acc
    if not members:
        return UNKNOWN
    return (acc[0], False) if exists else (False, acc[1])


# --- fixture runner (contract section 6) ---

def run_text(text):
    out = []
    current = None  # (fixture id, Model)
    for lineno, raw in enumerate(text.split('\n'), start=1):
        line = raw.strip(WS)
        if not line or line.startswith('#'):
            continue
        keyword, rest = split_head(line)
        if keyword == 'FIXTURE':
            if not is_ident(rest):
                raise FormatFault(lineno, 'FIXTURE needs an identifier')
            current = (rest, Model())
            continue
        if current is None:
            raise FormatFault(lineno, 'statement before FIXTURE')
        fid, m = current
        if keyword == 'PRED':
            parts = words(rest)
            if len(parts) != 2 or not DIGITS.fullmatch(parts[1]):
                raise FormatFault(lineno, 'PRED needs a name and an arity')
            try:
                m.register(parts[0], int(parts[1]))
            except KernelFault as e:
                out.append('%s\tline%d\tOP_ERROR\t%s' % (fid, lineno, e.code))
        elif keyword == 'DOMAIN':
            parts = words(rest)
            if len(parts) < 2:
                raise FormatFault(lineno, 'DOMAIN needs a name and completeness')
            if parts[1] not in ('complete', 'incomplete'):
                raise FormatFault(lineno, 'completeness must be complete or incomplete')
            try:
                m.declare_domain(parts[0], parts[1] == 'complete', parts[2:])
            except KernelFault as e:
                out.append('%s\tline%d\tOP_ERROR\t%s' % (fid, lineno, e.code))
        elif keyword == 'ASSERT':
            parts = words(rest)
            if len(parts) < 3:
                raise FormatFault(lineno, 'ASSERT needs a context, polarity and predicate')
            if parts[1] not in ('positive', 'negative'):
                raise FormatFault(lineno, 'polarity must be positive or negative')
            try:
                m.assert_fact(parts[0], parts[1] == 'positive', parts[2], parts[3:])
            except KernelFault as e:
                out.append('%s\tline%d\tOP_ERROR\t%s' % (fid, lineno, e.code))
        elif keyword == 'QUERY':
            got = take_words(rest, 2)
            if got is None:
                raise FormatFault(lineno, 'QUERY needs an id and a context')
            (qid, ctx), ftext = got[0], got[1]
            if not is_ident(ctx):
                out.append('%s\t%s\tERROR\tBAD_IDENTIFIER' % (fid, qid))
                continue
            try:
                formula = parse(ftext, m)
                evidence = evaluate(m, ctx, formula, {})
                canonical = canon(formula)
                out.append('%s\t%s\tRESULT\t%s\t%d\t%d\t%s' % (
                    fid, qid, LABELS[evidence], int(evidence[0]), int(evidence[1]),
                    digest(canonical)))
            except KernelFault as e:
                out.append('%s\t%s\tERROR\t%s' % (fid, qid, e.code))
        else:
            raise FormatFault(lineno, 'unknown keyword')
    return out


def main(argv):
    if len(argv) != 2:
        sys.stderr.write('usage: gr00_reference.py <fixture-file>\n')
        return 2
    with open(argv[1], encoding='utf-8', newline='') as fh:
        text = fh.read()
    try:
        lines = run_text(text)
    except FormatFault as e:
        sys.stderr.write('FORMAT_ERROR line %d: %s\n' % (e.line, e.reason))
        return 2
    # Write LF bytes explicitly. Text-mode stdout on Windows would emit CRLF.
    sys.stdout.buffer.write(''.join(line + '\n' for line in lines).encode('utf-8'))
    sys.stdout.buffer.flush()
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
