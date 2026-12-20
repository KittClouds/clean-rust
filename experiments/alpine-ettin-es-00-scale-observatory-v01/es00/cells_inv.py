"""ES-00H persistent-inventory cells (AE-04R canonical tables, transport, authenticated restoration; unchanged).

Inventory of R real acquisition artifacts: problems from the AE-04R territory generator (seed block 660000, budget 3), each
compiled once. Two retention schemes over the same problems:
  ordinary memo:  key = (budget, rows in the original world and action order); hit only on an identical problem
  canonical memo: key = AE-04R canonical key; hit on any admissible relabelling, verified by exact row comparison
Query stream (Q queries, fixed mix): 30 % exact repeats, 30 % admissible relabelings of inventory problems, 30 % fresh problems,
10 % invalidating variants (changed prior, budget, or a masked action). Misses fall back to cold DP (charged).
Regimes: resident (in-process dict), serialised (HMAC-signed JSON on the D: bank, per-run key in memory only), cold restore of a
sample (read + verify + deserialise). Generation bump: every restored artifact must be refused as stale.
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import random
import time
from fractions import Fraction as F

from es00 import paths
from ae04 import exact as X  # noqa: F401
from ae04r import tabular as T
from ae04r import restore as Rz


def _rows_key(tab):
    return (tab.budget, tuple(tab.rows_for(tab.acts)), tab.acts)


def _variant(tab, kind, rng):
    if kind == "budget":
        return T.TabProblem(tab.prior, tab.tgt, tab.acts, tab.ch, tab.budget - 1)
    if kind == "mask" and len(tab.acts) > 1:
        keep = tab.acts[:-1]
        return T.TabProblem(tab.prior, tab.tgt, keep, {a: tab.ch[a] for a in keep}, tab.budget)
    pr = list(tab.prior)
    i, j = rng.sample(range(len(pr)), 2)
    d = min(pr[i], pr[j]) / 2
    pr[i] += d
    pr[j] -= d
    return T.TabProblem(tuple(pr), tab.tgt, tab.acts, tab.ch, tab.budget)


def inventory(R, Q, restore_sample, serialise, block):
    from r00_adjudication import TERR
    from r01_transport_kill import to_tab, relabel
    rng = random.Random(block + R)
    terrs = list(TERR.items())
    probs = []
    t = time.perf_counter()
    for i in range(R):
        tname, cfg = terrs[i % len(terrs)]
        probs.append(to_tab(block + i, cfg, 3))
    t_gen = time.perf_counter() - t
    ordinary, canon_inv = {}, {}
    t_build_ord = t_build_can = t_canon = 0.0
    canon_hits_at_build = 0
    for tab in probs:
        k = _rows_key(tab)
        if k not in ordinary:
            t0 = time.perf_counter()
            ordinary[k] = T.build_table(tab.to_problem(), tab.budget, {w: w for w in range(len(tab.prior))})
            t_build_ord += time.perf_counter() - t0
        t0 = time.perf_counter()
        key, canon, wmap, nmap = T.canonical(tab)
        t_canon += time.perf_counter() - t0
        if key in canon_inv:
            canon_hits_at_build += 1
            continue
        t0 = time.perf_counter()
        table, root = T.build_table(canon.to_problem(), canon.budget, {w: w for w in range(len(canon.prior))})
        canon_inv[key] = {"canon": canon, "table": table, "root": root}
        t_build_can += time.perf_counter() - t0
    # retained logical bytes (serialised JSON size of each table)
    ser = {k: json.dumps(Rz.serialise_table(v["table"]), sort_keys=True) for k, v in canon_inv.items()}
    bytes_can = sum(len(s) for s in ser.values())
    bytes_ord = sum(len(json.dumps(Rz.serialise_table(v[0]), sort_keys=True)) for v in ordinary.values())
    # query stream
    kinds = ["repeat"] * 3 + ["relabel"] * 3 + ["fresh"] * 3 + ["invalid"]
    stats = {k: {"n": 0, "ord_hit": 0, "can_hit": 0, "ord_s": 0.0, "can_s": 0.0, "cold_ord_s": 0.0, "cold_can_s": 0.0, "can_wrong": 0}
             for k in ("repeat", "relabel", "fresh", "invalid")}
    lookup_ord, lookup_can = [], []
    for q in range(Q):
        kind = kinds[q % len(kinds)]
        base = probs[rng.randrange(R)]
        if kind == "repeat":
            tab = base
        elif kind == "relabel":
            tab = relabel(base, rng)
        elif kind == "fresh":
            tname, cfg = terrs[q % len(terrs)]
            tab = to_tab(block + 10_000_000 + q, cfg, 3)
        else:
            tab = _variant(base, ("budget", "mask", "prior")[q % 3], rng)
        s = stats[kind]
        s["n"] += 1
        t0 = time.perf_counter()
        hit = ordinary.get(_rows_key(tab))
        lo = time.perf_counter() - t0
        lookup_ord.append(lo)
        s["ord_s"] += lo
        if hit is not None:
            s["ord_hit"] += 1
        t0 = time.perf_counter()
        key, canon, wmap, nmap = T.canonical(tab)
        e = canon_inv.get(key)
        can_hit = e is not None and T.same_rows(e["canon"], canon)
        if can_hit:
            v, _, miss = T.transported_walk(tab, e["table"], wmap, nmap)
            s["can_hit"] += 1
            lc = time.perf_counter() - t0
            if q % 7 == 0:  # exactness audit on a sample of hits
                s["can_wrong"] += int(v != X.optimal_value(tab.to_problem())[0])
        else:
            lc = time.perf_counter() - t0
        lookup_can.append(lc)
        s["can_s"] += lc
        if hit is None or not can_hit:   # one cold DP, charged to every scheme that missed
            t0 = time.perf_counter()
            T.build_table(tab.to_problem(), tab.budget, {w: w for w in range(len(tab.prior))})
            dt = time.perf_counter() - t0
            if hit is None:
                s["cold_ord_s"] += dt
            if not can_hit:
                s["cold_can_s"] += dt
    out = {"R": R, "Q": Q, "generate_s": t_gen, "ordinary_entries": len(ordinary), "canonical_entries": len(canon_inv),
           "canonical_duplicates_at_build": canon_hits_at_build, "build_ordinary_s": t_build_ord,
           "build_canonical_s": t_build_can, "canonicalise_at_build_s": t_canon,
           "retained_bytes_canonical": bytes_can, "retained_bytes_ordinary": bytes_ord,
           "query_stats": stats, "lookup_ord_median_us": sorted(lookup_ord)[len(lookup_ord) // 2] * 1e6,
           "lookup_can_median_us": sorted(lookup_can)[len(lookup_can) // 2] * 1e6}
    if serialise:
        key_bytes = os.urandom(32)
        d = paths.BANK / "inventory" / f"R{R}"
        d.mkdir(parents=True, exist_ok=True)
        t0 = time.perf_counter()
        files = []
        for idx, (k, s) in enumerate(ser.items()):
            body = {"schema": "es00.inventory_artifact/1", "generation": 1, "key_hash": Rz.key_hash(k), "table": json.loads(s)}
            signed = Rz.sign(body, key_bytes)
            p = d / f"a{idx:05d}.json"
            p.write_text(json.dumps(signed, sort_keys=True), encoding="utf-8")
            files.append((p, k))
        out["serialise_s"] = time.perf_counter() - t0
        out["disk_bytes"] = sum(p.stat().st_size for p, _ in files)
        sample = random.Random(block).sample(files, min(restore_sample, len(files)))
        t0 = time.perf_counter()
        ok = 0
        for p, k in sample:
            b = json.loads(p.read_text(encoding="utf-8"))
            if Rz.verify(b, key_bytes) and b["generation"] >= 1 and b["key_hash"] == Rz.key_hash(k):
                tb = Rz.deserialise_table(b["table"])
                ok += int(len(tb) == len(canon_inv[k]["table"]))
        out["restore_sample"] = len(sample)
        out["restore_ok"] = ok
        out["restore_s"] = time.perf_counter() - t0
        t0 = time.perf_counter()
        stale = sum(1 for p, _ in sample if json.loads(p.read_text(encoding="utf-8"))["generation"] < 2)
        out["generation_bump_refused"] = stale   # expected generation raised to 2: every generation-1 artifact is stale
        out["revalidate_s"] = time.perf_counter() - t0
        for p, _ in files:   # keep the bank small: inventory files are measurement scaffolding
            p.unlink()
        out["files_removed_after_measurement"] = len(files)
    return out
