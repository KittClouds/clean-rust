#!/usr/bin/env python3
"""Deterministic generator for the GR-00 DEVELOPMENT population.

This population is engineering data. It is not the sealed terminal population and
must not be used to tune the kernel against a terminal result.

Usage: python -I scripts/gen_population.py <fixtures-dir>
Writes dev-population-v01.gr00 and defect-format-unknown-keyword-v01.gr00.
"""
import hashlib
import os
import sys

MASK = (1 << 64) - 1
SEED = 20261207
FIXTURES = 40
PRED_SIGS = [('p1', 1), ('p2', 2), ('p3', 3), ('flag', 0)]
CTX = ['ctxA', 'ctxB']
VARS = ['x', 'y', 'z']
DOMS = ['dAll', 'dSome', 'dNone', 'dNoneInc']


class Rng:
    """64-bit LCG. Output is fixed by the seed, independent of the Python version."""

    def __init__(self, seed):
        self.state = seed & MASK

    def below(self, n):
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) & MASK
        return (self.state >> 33) % n

    def pick(self, seq):
        return seq[self.below(len(seq))]


def gen_term(rng, scope, ents):
    if rng.below(8) == 0:
        return '$' + rng.pick(VARS)
    if scope and rng.below(2) == 0:
        return '$' + rng.pick(scope)
    return rng.pick(ents)


def gen_formula(rng, depth, scope, ents):
    if depth == 0 or rng.below(3) == 0:
        k = rng.below(8)
        if k == 0:
            return 'true'
        if k == 1:
            return 'false'
        if k == 2:
            return '(apply flag)'
        if k in (3, 4):
            return '(apply p1 %s)' % gen_term(rng, scope, ents)
        if k == 5:
            a = gen_term(rng, scope, ents)
            b = gen_term(rng, scope, ents)
            return '(apply p2 %s %s)' % (a, b)
        if k == 6:
            a = gen_term(rng, scope, ents)
            b = gen_term(rng, scope, ents)
            return '(eq %s %s)' % (a, b)
        a = gen_term(rng, scope, ents)
        b = gen_term(rng, scope, ents)
        c = gen_term(rng, scope, ents)
        return '(apply p3 %s %s %s)' % (a, b, c)
    k = rng.below(6)
    if k == 0:
        return '(not %s)' % gen_formula(rng, depth - 1, scope, ents)
    if k in (1, 2):
        op = 'and' if k == 1 else 'or'
        left = gen_formula(rng, depth - 1, scope, ents)
        right = gen_formula(rng, depth - 1, scope, ents)
        return '(%s %s %s)' % (op, left, right)
    var = rng.pick(VARS)
    dom = rng.pick(DOMS)
    quant = 'exists' if rng.below(2) == 0 else 'forall'
    body = gen_formula(rng, depth - 1, scope + [var], ents)
    return '(%s $%s %s %s)' % (quant, var, dom, body)


def build_population():
    rng = Rng(SEED)
    out = []
    for k in range(FIXTURES):
        fid = 'f%02d' % k
        n_ents = 3 + rng.below(4)
        ents = ['e%d' % i for i in range(n_ents)]
        out.append('FIXTURE ' + fid)
        out += ['PRED p1 1', 'PRED p2 2', 'PRED p3 3', 'PRED flag 0']
        if rng.below(5) == 0:
            out.append('PRED p2 3')
        out.append('DOMAIN dAll complete ' + ' '.join(ents))
        subset = [e for e in ents if rng.below(2) == 0]
        out.append(' '.join(['DOMAIN', 'dSome', 'incomplete'] + subset))
        out.append('DOMAIN dNone complete')
        out.append('DOMAIN dNoneInc incomplete')
        for _ in range(6 + rng.below(12)):
            ctx = rng.pick(CTX)
            pol = rng.pick(['positive', 'negative'])
            name, arity = rng.pick(PRED_SIGS)
            args = [rng.pick(ents) for _ in range(arity)]
            out.append(' '.join(['ASSERT', ctx, pol, name] + args))
        # operation defects
        if rng.below(4) == 0:
            out.append('ASSERT ctxA positive p2 e0')
        if rng.below(6) == 0:
            out.append('ASSERT ctxA negative nope e0')
        if rng.below(6) == 0:
            out.append('DOMAIN dAll complete e0')
        if rng.below(6) == 0:
            out.append('ASSERT bad!ctx positive p1 e0')
        # random queries
        for i in range(12):
            ctx = rng.pick(CTX)
            out.append('QUERY r%02d %s %s' % (i, ctx, gen_formula(rng, 3, [], ents)))
        # metamorphic pairs (labels must agree within each pair)
        e0, e1 = ents[0], ents[1]
        out.append('QUERY mdn1 ctxA (apply p1 %s)' % e0)
        out.append('QUERY mdn2 ctxA (not (not (apply p1 %s)))' % e0)
        out.append('QUERY mdm1 ctxA (not (and (apply p1 %s) (apply p2 %s %s)))' % (e0, e0, e1))
        out.append('QUERY mdm2 ctxA (or (not (apply p1 %s)) (not (apply p2 %s %s)))' % (e0, e0, e1))
        out.append('QUERY mdq1 ctxA (not (exists $x dAll (apply p1 $x)))')
        out.append('QUERY mdq2 ctxA (forall $x dAll (not (apply p1 $x)))')
        # query defects and edge cases
        out += [
            'QUERY qe01 ctxA (apply p1 $x)',
            'QUERY qe02 ctxA (exists $x dNope true)',
            'QUERY qe03 ctxA (and true)',
            'QUERY qe04 ctxA (apply p1 $)',
            'QUERY qe05 ctxA (apply nope e0)',
            'QUERY qe06 ctxA (apply p2 e0)',
            'QUERY qe07 bad!ctx true',
            'QUERY qe08 ctxA (exists $x dNone (apply p1 $y))',
            'QUERY qe09 ctxA (exists $x dNoneInc (apply p1 $x))',
            'QUERY qe10 ctxA (eq e0 e1)',
            'QUERY qe11 ctxA (eq e0 e0)',
            'QUERY qe12 ctxA (apply p1 e0) extra',
            'QUERY qe13 ctxA (exists x dAll true)',
        ]
    return '\n'.join(out) + '\n'


FORMAT_DEFECT = (
    '# Defect injection: unknown keyword. Both implementations must stop with exit 2\n'
    '# and print nothing to stdout. The error is at line 5.\n'
    'FIXTURE fdefect\n'
    'PRED p1 1\n'
    'FROBNICATE p1\n'
)


def sha256_file(path):
    with open(path, 'rb') as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def main(argv):
    if len(argv) != 2:
        sys.stderr.write('usage: gen_population.py <fixtures-dir>\n')
        return 2
    target = argv[1]
    os.makedirs(target, exist_ok=True)
    pop_path = os.path.join(target, 'dev-population-v01.gr00')
    defect_path = os.path.join(target, 'defect-format-unknown-keyword-v01.gr00')
    with open(pop_path, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(build_population())
    with open(defect_path, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(FORMAT_DEFECT)
    print('dev-population-v01.gr00 sha256=' + sha256_file(pop_path))
    print('defect-format-unknown-keyword-v01.gr00 sha256=' + sha256_file(defect_path))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
