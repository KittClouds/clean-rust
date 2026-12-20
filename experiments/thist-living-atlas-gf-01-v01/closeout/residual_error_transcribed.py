"""TRANSCRIBED at closeout from an inline command run on 2026-12-13. NOT RE-RUN, not verified.

Produced results/T01-RESIDUAL-ERROR-HELDOUT-V01.json (errata E-15). It reads held-out queries:
do not execute it under a lock that forbids further held-out access.
Run from the campaign directory: python -I -B closeout/residual_error_transcribed.py
"""
import json
import sys

sys.path.insert(0, "scripts")
import t01_evaluate as E  # noqa: E402
from common import *  # noqa: E402,F401,F403

out = {}
for pid, cfgs in {
    "FOX": ["B2-m01-r032", "B2-m01-r096", "B2-m01-r192", "B4-m08-r096", "B4-m08-r192", "B6-m01-r096", "B2q8-m01-r096", "B8-m08-r096"],
    "LIB": ["B2-m01-r032", "B2-m01-r096", "B2-m01-r128", "B6-m01-r096"],
    "NB": ["B2-m01-r032", "B2-m01-r096", "B6-m01-r096"],
}.items():
    root = EXPORT / pid
    x64 = np.fromfile(root / "vectors.f32", "<f4").reshape(-1, 768).astype(np.float64)
    qm = json.loads((root / "qmeta.json").read_text())
    qv = np.fromfile(root / "TQ.f32", "<f4").reshape(-1, 768)
    q64 = qv[E.qsplit(qm, "TQ", ["heldout"])].astype(np.float64)
    out[pid] = {}
    for c in cfgs:
        m, charts = E.load_atlas_np(root / "atlas" / c)
        errs, bnds, rnr = [], [], []
        for ch in charts:
            p = q64 @ ch["u"].T
            pn = np.linalg.norm(p, axis=1)
            qp = np.sqrt(np.maximum(np.sum(q64 * q64, 1) - (1 - ch["eta"]) * pn ** 2, 0))
            z = ch.get("zhat", ch["z"])
            sh = (q64 @ ch["mu"])[:, None] + p @ z.T
            e = qp[:, None] * ch["rn"][None] + pn[:, None] * ch["urn"][None] + 1e-9
            if "qerr" in ch:
                e = e + pn[:, None] * ch["qerr"][None]
            s = q64 @ x64[ch["rows"]].T
            errs.append(np.abs(s - sh).ravel())
            bnds.append(e.ravel())
            rnr.append(ch["rn"])
        er, bd, rn = np.concatenate(errs), np.concatenate(bnds), np.concatenate(rnr)
        out[pid][c] = {
            "true_abs_err_p50": float(np.median(er)), "true_abs_err_p99": float(np.quantile(er, .99)),
            "true_abs_err_rms": float(np.sqrt(np.mean(er ** 2))), "bound_p50": float(np.median(bd)),
            "bound_p01": float(np.quantile(bd, .01)), "residual_norm_p50": float(np.median(rn)),
            "residual_norm_max": float(rn.max()),
        }
(RESULTS / "T01-RESIDUAL-ERROR-HELDOUT-V01.json").write_text(json.dumps(out, indent=1))
