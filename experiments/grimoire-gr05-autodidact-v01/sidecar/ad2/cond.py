"""AD-DF-02 conditional acquisition for generalisations that fail universal verification.

For a candidate (L, R) over k <= 4 dense parameters, the hidden equality domain E (worlds where L and R agree) is
reached only through the counterexample-only verifier of ad/guards.py (G1 single rectangle, G2 disjunction of
rectangles). G3 is a declared CONTROL with full-domain exposure: the pairwise-projection closure of E, certified
only if it lies inside E. Its exposure differs (it reads E), so it is never credited as a counterexample-only result.

Every guard is certified independently by scalar evaluation over each of its worlds. A guard is admissible when it
is nonempty, strictly smaller than the whole space, and covers a meaningful part of E (>= COVERAGE_MIN).

A guarded law has no universal authority. It is applied to a concrete instance only after the bound subterms are
checked, on every world of the four-atom task universe, to lie inside the guard; that check proves the instance
equality on that universe and is charged.
"""
from guards import Verifier, learn_g1, learn_g2, rectangles
from terms import STATES, size, substitute, truth, worlds

from pattern import dense, matches2, variables
from au import universe

COVERAGE_MIN = 0.5
KGUARD = 4
_RECT = {}


def rects(k):
    if k not in _RECT:
        _RECT[k] = rectangles(k)
    return _RECT[k]


def _certify(dl, dr, bits, ws, cost):
    """Independent scalar certification: every guard world satisfies the equality."""
    i = 0
    b = bits
    while b:
        low = (b & -b).bit_length() - 1
        b &= b - 1
        cost.checks += 2
        if truth(dl, ws[low]) != truth(dr, ws[low]):
            return False
        i += 1
    return True


def g3_closure(eq, k, ws):
    """Pairwise-projection closure of the equality domain (control; reads eq)."""
    sid = {s: i for i, s in enumerate(STATES)}
    proj = {}
    for idx, w in enumerate(ws):
        if (eq >> idx) & 1:
            st = [sid[s] for s in w]
            for i in range(k):
                for j in range(i + 1, k):
                    proj.setdefault((i, j), set()).add((st[i], st[j]))
    bits = 0
    for idx, w in enumerate(ws):
        st = [sid[s] for s in w]
        if all((st[i], st[j]) in proj.get((i, j), ()) for i in range(k) for j in range(i + 1, k)):
            bits |= 1 << idx
    return bits


def learn_conditions(L, R, eq, cost, budget=10_000):
    """Returns a dict per guard grammar (G1, G2, G3) plus the domain facts; None entries mean no admissible guard."""
    dl, dr, k = dense(L, R)
    if k > KGUARD:
        return {"status": "censored", "reason": f"{k} parameters exceed KGUARD {KGUARD}"}
    ws, cands = rects(k)
    full = (1 << len(ws)) - 1
    E = eq
    out = {"status": "ok", "k": k, "domain_worlds": E.bit_count(), "worlds": len(ws)}
    if E == 0:
        out["status"] = "empty-domain"
        return out
    v1 = Verifier(E)
    g1, cex1 = learn_g1(cands, v1, budget)
    v2 = Verifier(E)
    g2, cex2 = learn_g2(cands, v2, budget)
    guards = {"G1": (g1[0] if g1 else 0, v1.calls, len(cex1)),
              "G2": (sum_union(g2), v2.calls, len(cex2)),
              "G3": (g3_closure(E, k, ws), 0, 0)}
    for name, (bits, calls, ncex) in guards.items():
        rec = {"guard_worlds": bits.bit_count(), "verifier_calls": calls, "counterexamples_used": ncex}
        if bits == 0:
            rec["admissible"] = False
            rec["reason"] = "empty"
        else:
            cert = _certify(dl, dr, bits, ws, cost)
            cov = (bits & E).bit_count() / E.bit_count()
            rec.update({"certified": cert, "coverage": cov, "exact": bits == E,
                        "admissible": cert and bits != full and cov >= COVERAGE_MIN,
                        "exposure": "domain" if name == "G3" else "counterexample-only"})
        rec["bits"] = bits if rec.get("admissible") else 0
        out[name] = rec
    return out


def sum_union(bit_list):
    u = 0
    for b in bit_list:
        u |= b
    return u


class GuardedLaw:
    def __init__(self, L, R, grammar, bits, vs, k):
        self.L, self.R, self.grammar, self.bits, self.vs, self.k = L, R, grammar, bits, vs, k

    def key(self):
        return (self.L, self.R, self.grammar)


def make_guarded(L, R, grammar, bits):
    vs = variables(L)
    return GuardedLaw(L, R, grammar, bits, vs, len(vs))


def try_apply(t, glaws, cost):
    """Applies the first guarded law whose guard covers the binding on every world of the task universe."""
    uws, usig = universe()
    for g in glaws:
        if size(g.L) > size(t):
            continue
        cost.matches += 1
        for env in matches2(g.L, t, {}):
            cost.checks += len(uws)
            sigs = [usig(env[v]) for v in g.vs]
            ok = True
            for w in range(len(uws)):
                idx = 0
                for p, n in sigs:
                    idx = idx * 4 + 2 * ((p >> w) & 1) + ((n >> w) & 1)
                if not (g.bits >> idx) & 1:
                    ok = False
                    break
            if ok:
                return substitute(g.R, env), g
    return None, None


def normalize_cond(t, idx, glaws, cost, applied):
    """Unconditional normal form first; guarded laws only where no unconditional rule applies."""
    from terms import ATOM, NOT, binop, neg
    from pattern import rewrite_root
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        t = neg(normalize_cond(t[1], idx, glaws, cost, applied))
    else:
        t = binop(t[0], normalize_cond(t[1], idx, glaws, cost, applied), normalize_cond(t[2], idx, glaws, cost, applied))
    out = rewrite_root(t, idx, cost)
    if out is None and glaws:
        out, law = try_apply(t, glaws, cost)
        if out is not None:
            applied.append(law)
    if out is None:
        return t
    return normalize_cond(out, idx, glaws, cost, applied)
