"""Shared loaders for THIST GF-01 analysis scripts (numpy only)."""
import json
import os
from pathlib import Path

for _v in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "MKL_NUM_THREADS"):
    os.environ.setdefault(_v, "4")  # resource lock: at most 4 BLAS threads

import numpy as np  # noqa: E402

DATA = Path(os.environ.get("THIST_DATA", "D:/thist-living-atlas-gf-01-v01-data"))
EXPORT = DATA / "export"
CAMPAIGN = Path(__file__).resolve().parents[1]
RESULTS = CAMPAIGN / "results"
SEED = 20261213
POPS = {"FOX": ("foxglove", [f"foxglove-{b}" for b in "ABCDEFGH"]),
        "LIB": ("library", ["library"]), "NB": ("notebook", ["notebook"])}


def load_population(pid):
    name, parts = POPS[pid]
    xs, ids, book = [], [], []
    for p in parts:
        v = np.load(DATA / f"{p}.vectors.npy")
        xs.append(v)
        ident = json.load(open(DATA / f"{p}.identity.json"))
        ids += ident
        book += [p] * len(ident)
    x = np.concatenate(xs).astype(np.float32)
    part = json.load(open(DATA / "partitions.json"))[name]
    split = np.array(part["row_split"])
    return x, ids, np.array(book), split


def load_queries(pid):
    name = POPS[pid][0]
    allq = json.load(open(DATA / "queries.json", encoding="utf-8"))
    qr = np.fromfile(DATA / "queries.query-role.f32", dtype="<f4").reshape(-1, 768)
    dr = np.fromfile(DATA / "queries.document-role.f32", dtype="<f4").reshape(-1, 768)
    sel = [i for i, q in enumerate(allq) if q["population"] == name]
    meta = [allq[i] for i in sel]
    return meta, qr[sel], dr[sel]


def dq_rows(pid, split):
    """Distribution-shift control: held-out document rows used as queries (frozen rule)."""
    import hashlib
    rows = np.nonzero(split == "heldout")[0]
    if pid == "FOX":
        rows = sorted(rows, key=lambda r: hashlib.sha256(f"thist-gf01|dq|{r}".encode()).hexdigest())[:300]
    return np.array(sorted(rows))


def up(v):
    """Round a non-negative f64 quantity up to cover f64 evaluation error."""
    return np.asarray(v, dtype=np.float64) * (1.0 + 1e-12) + 1e-15


def exact_topk(x64, q64, k):
    s = q64 @ x64.T
    order = np.lexsort((np.broadcast_to(np.arange(s.shape[1]), s.shape), -s), axis=1)[:, :k]
    return order, np.take_along_axis(s, order, 1), s
