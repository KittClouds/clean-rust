"""Function families, exact posteriors and epistemic states.

Values are 0 (Empty) and symbols 1..K. A SourceMap is a vector `a` of length n
with a_j in {0 (Empty), 1..n}: output slot j copies input slot a_j - 1.
"""
from __future__ import annotations

import itertools
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
MANIFESTS = ROOT / "manifests"
RAW = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-03\raw")
CKPT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-03\checkpoints")


def save_json(name: str, obj) -> None:
    MANIFESTS.mkdir(exist_ok=True)
    (MANIFESTS / name).write_text(json.dumps(obj, indent=1, default=float), encoding="utf-8")


def save_raw(name: str, rows) -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    with open(RAW / name, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, default=float) + "\n")


# ------------------------------------------------------------------ SourceMap
def apply_map(a, x):
    """a: (..., n) sources; x: (..., n) values. Returns outputs of the same shape."""
    a, x = np.broadcast_arrays(a, x)
    xa = np.concatenate([np.zeros(x.shape[:-1] + (1,), x.dtype), x], axis=-1)
    return np.take_along_axis(xa, a, axis=-1)


def all_maps(n: int) -> np.ndarray:
    return np.array(list(itertools.product(range(n + 1), repeat=n)), dtype=np.int64)


def permutation_maps(n: int) -> np.ndarray:
    return np.array([[i + 1 for i in p] for p in itertools.permutations(range(n))], dtype=np.int64)


def primitive_vectors(n: int) -> list:
    out = []
    ident = list(range(1, n + 1))
    for a in range(n):
        v = ident.copy()
        v[a] = 0
        out.append(("Clear", a, None, tuple(v)))
    for a, b in itertools.permutations(range(n), 2):
        v = ident.copy()
        v[b] = a + 1
        out.append(("Copy", a, b, tuple(v)))
        v = ident.copy()
        v[b], v[a] = a + 1, 0
        out.append(("Move", a, b, tuple(v)))
        if a < b:
            v = ident.copy()
            v[a], v[b] = b + 1, a + 1
            out.append(("Swap", a, b, tuple(v)))
    return out


def compose(first, then):
    return tuple(0 if c == 0 else first[c - 1] for c in then)


def grammar2_maps(n: int):
    """Distinct denotations of primitive programs of length 1..2, with program counts."""
    prims = [p[3] for p in primitive_vectors(n)]
    count: dict = {}
    for p in prims:
        count[p] = count.get(p, 0) + 1
    for p, q in itertools.product(prims, prims):
        r = compose(p, q)
        count[r] = count.get(r, 0) + 1
    keys = sorted(count)
    return np.array(keys, dtype=np.int64), np.array([count[k] for k in keys], dtype=np.float64)


# ------------------------------------------------------------------ behaviour tables
def all_inputs(n: int, K: int) -> np.ndarray:
    return np.array(list(itertools.product(range(K + 1), repeat=n)), dtype=np.int64)


def input_index(x, K: int):
    x = np.asarray(x)
    n = x.shape[-1]
    return (x * (K + 1) ** np.arange(n - 1, -1, -1)).sum(-1)


def table_from_maps(maps: np.ndarray, X: np.ndarray) -> np.ndarray:
    """(m hypotheses, N inputs, n) outputs."""
    return np.stack([apply_map(a[None, :], X) for a in maps]).astype(np.int8)


def guard_table(X: np.ndarray, n: int):
    """if input slot g is Empty apply f else apply h (f != h primitives)."""
    prims = [np.array(p) for p in sorted({p[3] for p in primitive_vectors(n)})]
    outs = [apply_map(p[None, :], X) for p in prims]
    seen: dict = {}
    for g in range(n):
        empty = X[:, g] == 0
        for i, j in itertools.permutations(range(len(prims)), 2):
            t = np.where(empty[:, None], outs[i], outs[j]).astype(np.int8)
            seen.setdefault(t.tobytes(), (t, (g, tuple(prims[i]), tuple(prims[j]))))
    items = list(seen.values())
    return np.stack([t for t, _ in items]), [m for _, m in items]


# ------------------------------------------------------------------ exact posteriors
def log_lik_values(pred: np.ndarray, y: np.ndarray, revealed: np.ndarray, eps: float, K: int) -> np.ndarray:
    """pred (m, n) predicted outputs; returns (m,) log likelihood of observation y."""
    match = pred == y[None, :]
    with np.errstate(divide="ignore"):
        lp = np.where(match, np.log(1.0 - eps), np.log(eps / K) if eps > 0 else -np.inf)
    return np.where(revealed[None, :], lp, 0.0).sum(1)


def joint_posterior(table: np.ndarray, observations, eps: float, K: int, log_prior=None) -> np.ndarray:
    """observations: iterable of (x, y, revealed). Returns probabilities; all zero if unsatisfiable."""
    lp = np.zeros(len(table)) if log_prior is None else log_prior.astype(np.float64).copy()
    for x, y, revealed in observations:
        lp += log_lik_values(table[:, input_index(x, K)], y, revealed, eps, K)
    top = lp.max()
    if not np.isfinite(top):
        return np.zeros(len(table))
    p = np.exp(lp - top)
    return p / p.sum()


def factor_prior(n: int) -> np.ndarray:
    return np.full((n, n + 1), 1.0 / (n + 1))


def factor_update(p: np.ndarray, x, y, revealed, eps: float, K: int) -> np.ndarray:
    """Exact for the unrestricted SourceMap family with a product prior and per-slot noise."""
    src = np.concatenate([[0], x])
    match = src[None, :] == y[:, None]                    # (n outputs, n+1 sources)
    lik = np.where(match, 1.0 - eps, eps / K if eps > 0 else 0.0)
    lik = np.where(revealed[:, None], lik, 1.0)
    q = p * lik
    z = q.sum(1, keepdims=True)
    return np.divide(q, z, out=np.zeros_like(q), where=z > 0)


def predictive(p: np.ndarray, x: np.ndarray, K: int) -> np.ndarray:
    """Noise-free predictive over output values for query x: (n, K+1)."""
    src = np.concatenate([[0], x])
    return p @ np.eye(K + 1)[src]


# ------------------------------------------------------------------ epistemic states
def contradiction(observations) -> bool:
    """Same input, revealed cells disagree."""
    seen: dict = {}
    for x, y, revealed in observations:
        cells = seen.setdefault(tuple(int(v) for v in x), {})
        for j in np.flatnonzero(revealed):
            if cells.setdefault(int(j), int(y[j])) != int(y[j]):
                return True
    return False


def epistemic_state(posterior: np.ndarray, table: np.ndarray, observations, query, K: int, budget_hit=False) -> str:
    if budget_hit:
        return "exhausted"
    support = np.flatnonzero(posterior > 0)
    if len(support) == 0:
        return "contradictory" if contradiction(observations) else "out_of_grammar"
    if len(support) == 1:
        return "identified"
    outs = table[support, input_index(query, K)]
    if (outs == outs[0]).all():
        return "ambiguous_agreed"
    return "insufficient" if not len(observations) else "ambiguous_divergent"
