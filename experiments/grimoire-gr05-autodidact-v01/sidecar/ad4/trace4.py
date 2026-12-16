"""AD-DF-04 law-application trace. Same rewriting as AD-DF-02 pattern.normalize2 (children first, first matching rule in
library order, repeat to a fixpoint), with every application recorded: where it fired, which library law (by index in
the learner's law list), the term before and after, and the sizes. The output term is identical to normalize2's.
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

from pattern import matches2  # noqa: E402
from terms import ATOM, NOT, binop, neg, size, substitute  # noqa: E402


def _show(t):
    if t[0] == ATOM:
        return f"v{t[1]}"
    if t[0] == NOT:
        return "!" + _show(t[1])
    return "(" + _show(t[1]) + (" & " if t[0] == 2 else " | ") + _show(t[2]) + ")"


def normalize_logged(t, idx, cost, log, law_ids=None):
    """Returns the normal form; appends one record per rule application to `log`."""
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        t = neg(normalize_logged(t[1], idx, cost, log, law_ids))
    else:
        t = binop(t[0], normalize_logged(t[1], idx, cost, log, law_ids), normalize_logged(t[2], idx, cost, log, law_ids))
    for l, r in idx.get(t[0], ()):
        if size(l) > size(t):
            continue
        cost.matches += 1
        for env in matches2(l, t, {}):
            out = substitute(r, env)
            rec = {"at": _show(t), "size_before": size(t), "size_after": size(out), "out": _show(out),
                   "law": _show(l) + " -> " + _show(r), "law_index": (law_ids or {}).get((l, r))}
            log.append(rec)
            return normalize_logged(out, idx, cost, log, law_ids)
    return t
