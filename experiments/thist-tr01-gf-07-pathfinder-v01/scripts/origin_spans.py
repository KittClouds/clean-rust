"""GF06 obligation 4.2: are the 444 refused GF02 spans invalid semantic anchors, or valid structural
occurrences at Poincare radius zero?  Reads the canonical span anchors (PHXE1 page) and the GF02 hybrid
coordinates, and compares them span by span.  Read-only.

usage: python -I -B origin_spans.py <repo-root> <gf02-r00-dir> <out-json>
"""
import hashlib
import json
import struct
import sys
from pathlib import Path

import numpy as np

REPO, DATA, OUT = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
PAGE = REPO / "experiments/phoenix-hybrid-01/indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1"
CORPUS = REPO / "experiments/phoenix-hybrid-01/corpus/h0_scale_corpus.json"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def read_page(path):
    b = Path(path).read_bytes()
    assert b[:4] == b"PHXE", b[:8]
    dim, = struct.unpack_from("<I", b, 24)
    total, rows_off, rows_len, vec_off, vec_len, rows = struct.unpack_from("<6Q", b, 32)
    rec = rows_len // rows
    ids = [struct.unpack_from("<Q", b, rows_off + i * rec)[0] for i in range(rows)]
    return ids, np.frombuffer(b, dtype="<f4", count=vec_len // 4, offset=vec_off).reshape(rows, dim).astype(np.float64)


ids, V = read_page(PAGE)
meta = json.loads((DATA / "h0scale-meta.json").read_text(encoding="utf-8"))
spans = meta["spans"]  # [numeric_id, span_id, depth, hyperbolic_radius, poincare_radius]
H = np.fromfile(DATA / "h0scale-hybrid-docs.f32", dtype="<f4").reshape(len(spans), V.shape[1]).astype(np.float64)
assert len(spans) == V.shape[0] == len(ids)
assert [s[0] for s in spans] == ids, "row order of the canonical page and the hybrid file differ"

vn = np.linalg.norm(V, axis=1)
hn = np.linalg.norm(H, axis=1)
origin = np.array([s[4] == 0.0 for s in spans])
depth0 = np.array([s[2] == 0.0 for s in spans])
# where the hybrid vector is non-zero, its direction should be the canonical direction
nz = hn > 0
cos = np.einsum("ij,ij->i", V[nz] / vn[nz, None], H[nz] / hn[nz, None])
corpus = json.loads(CORPUS.read_text(encoding="utf-8"))
kinds = {}
by_id = {s["span_id"]: s for s in corpus["spans"]}
for s, o in zip(spans, origin):
    if o:
        sp = by_id.get(s[1], {})
        k = f"{sp.get('category')}|heading_level={sp.get('heading_level')}"
        kinds[k] = kinds.get(k, 0) + 1
out = {
    "inputs": {"canonical_page": {"path": str(PAGE.relative_to(REPO)).replace("\\", "/"), "sha256": sha(PAGE)},
               "hybrid_docs": {"path": "D:/thist-tr01-gf-02-data/r00/h0scale-hybrid-docs.f32", "sha256": sha(DATA / "h0scale-hybrid-docs.f32")},
               "meta": {"path": "D:/thist-tr01-gf-02-data/r00/h0scale-meta.json", "sha256": sha(DATA / "h0scale-meta.json")}},
    "spans": len(spans),
    "hybrid_zero_rows": int((hn == 0).sum()),
    "poincare_radius_zero": int(origin.sum()),
    "depth_zero": int(depth0.sum()),
    "zero_rows_equal_depth_zero": bool(np.array_equal(hn == 0, depth0)),
    "canonical_norm_over_origin_spans": {"min": float(vn[origin].min()), "max": float(vn[origin].max())},
    "canonical_norm_all": {"min": float(vn.min()), "max": float(vn.max())},
    "canonical_zero_rows": int((vn == 0).sum()),
    "hybrid_direction_vs_canonical_cos_min": float(cos.min()),
    "hybrid_norm_minus_tanh_half_h_max_abs": float(np.max(np.abs(hn - np.tanh(np.array([s[3] for s in spans]) / 2.0)))),
    "origin_span_kinds": kinds,
    "corpus_span_fields": sorted(next(iter(corpus["spans"])).keys()),
}
Path(OUT).write_text(json.dumps(out, indent=1), encoding="utf-8")
print(json.dumps(out, indent=1))
