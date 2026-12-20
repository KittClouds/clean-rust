"""GF06 obligation 4.1: recompute every GF06 lifecycle ratio from the preserved raw r05d.json, with its
denominator named.  In GF06's e_life, `serve_s` is the total over 40 edits x 8 queries of: field mutation,
journal append, cache maintenance or immunity test, selective repair, and producing all 8 rankings.  `build_s` is
the one-time cache (or initial ranking) construction.  Field mutation is not timed apart from serving there.

usage: python -I -B reconcile_gf06_timing.py <gf06 r05d.json> <out.json>
"""
import json
import sys
from pathlib import Path

d = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
rows = []
for lc in d["lifecycles"]:
    e = {x["engine"]: x for x in lc["engines"]}
    st, im = e["stateless_front"], e["front_immune_control"]
    r = {"n": lc["n"], "load": lc["load"], "wells": lc["wells"], "shape": lc["shape"], "edits": lc["edits"], "queries": lc["queries"],
         "ms": {k: {"build": 1e3 * v["build_s"], "serve_total_40_edits": 1e3 * v["serve_s"], "serve_per_edit": 1e3 * v["serve_s"] / lc["edits"],
                    "cache_bytes": v["cache_bytes"]} for k, v in e.items()}}
    r["ratio_serve_stateless_over_immune"] = st["serve_s"] / im["serve_s"]
    for k in ("lower_bound_front_build", "witness_front_build", "lower_bound_transport", "witness_adaptive"):
        if k in e:
            c = e[k]
            r[f"ratio_serve_immune_over_{k}"] = im["serve_s"] / c["serve_s"]
            r[f"ratio_lifecycle_immune_over_{k}"] = (im["build_s"] + im["serve_s"]) / (c["build_s"] + c["serve_s"])
            # edits after which the cache's extra build is repaid by its per-edit saving against immunity-only
            per_edit_gain = (im["serve_s"] - c["serve_s"]) / lc["edits"]
            r[f"breakeven_edits_vs_immune_{k}"] = (c["build_s"] - im["build_s"]) / per_edit_gain if per_edit_gain > 0 else None
    rows.append(r)


def rng(key, sel=lambda r: True):
    v = [r[key] for r in rows if sel(r) and r.get(key) is not None]
    return [min(v), max(v)] if v else None


big = lambda r: r["n"] == 100000 and r["load"] in ("central", "mixed")
summary = {
    "definition": "serve = mutation + maintenance/immunity + repair + 8 rankings, summed over 40 edits; build = one-time construction",
    "stateless_over_immune_serve_n100k_central_mixed": rng("ratio_serve_stateless_over_immune", big),
    "immune_over_lower_front_serve_n100k_central_mixed": rng("ratio_serve_immune_over_lower_bound_front_build", big),
    "immune_over_lower_front_lifecycle_n100k_central_mixed": rng("ratio_lifecycle_immune_over_lower_bound_front_build", big),
    "immune_over_lower_front_serve_all": rng("ratio_serve_immune_over_lower_bound_front_build"),
    "immune_over_lower_front_lifecycle_all": rng("ratio_lifecycle_immune_over_lower_bound_front_build"),
    "breakeven_edits_lower_front_vs_immune_all": rng("breakeven_edits_vs_immune_lower_bound_front_build"),
    "breakeven_edits_lower_scan_vs_immune_all": rng("breakeven_edits_vs_immune_lower_bound_transport"),
    "workloads": len(rows),
}
Path(sys.argv[2]).write_text(json.dumps({"summary": summary, "rows": rows}, indent=1), encoding="utf-8")
print(json.dumps(summary, indent=1))
