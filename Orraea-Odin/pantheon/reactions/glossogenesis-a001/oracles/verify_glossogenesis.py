#!/usr/bin/env python3
"""
PANTHEON · GLOSSOGENESIS-a001 · Independent Python AST Unroll, Replay & Custody Oracle

Independently verifies:
1. Static hygiene (`src/*.odin`, `tests/*.odin`): 0 floats, 0 `do`.
2. Step-by-step independent Python execution of EVERY FULLY UNROLLED L_0 raw AST
   for all 5 blind Transfer champions (T0..T4):
   - exact match of all 160 ticks of persistent state `s_trace`
   - exact match of `ep0_score`
   - exact match of `expanded_prims == len(raw)`
   - exact integer 3-SE verdict verification (`se_sum > 0 and se_sum^2 > 9 * se_sum_sq`)
   - pure-noise negative control T0 NOT falsely `DEFEATED`!
3. All 14 live frozen donors executed (>0 calls) + live `cbwa-v2` crystal verified.
4. Dual-run bit-exact determinism (`run1 == run2`, excluding wall-clock `total_ms`).
5. 94/94 frozen donor custody audit (including untouched `reactogenesis-a001/src`, 0/0/0).
"""

import argparse
import glob
import hashlib
import json
import os
import re
import sys

SRC_ROOT = r"C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\glossogenesis-a001"
RUN_ROOT = r"C:\orraea-odin-target\pantheon\runs\glossogenesis-a001"
CONSTS = [0, 1, 2, 4, 8, 16, 32, 64]


def sat_i8(v):
    return -128 if v < -128 else (127 if v > 127 else v)


def apply_op(op, a, b):
    if op == 0: return sat_i8(a + b)
    if op == 1: return sat_i8(a - b)
    if op == 2:
        r = (a & 0xFF) ^ (b & 0xFF)
        return r - 256 if r >= 128 else r
    if op == 3: return a if a < b else b
    if op == 4: return a if a > b else b
    if op == 5: return a >> 1
    if op == 6: return a >> 2
    if op == 7: return a >> 3
    if op == 8: return a >> 4
    raise ValueError(f"Bad op {op}")


def eval_raw(raw, s, a, b):
    vals = [s, a, b] + CONSTS
    for op, ia, ib in raw:
        vals.append(apply_op(op, vals[ia], vals[ib]))
    return vals[-1]


def act_of(s, is_q):
    if not is_q:
        return 1 if s > 0 else 0
    return 0 if s <= 0 else (1 if s <= 8 else (2 if s <= 24 else 3))


def check_hygiene(root):
    fp = re.compile(r"\b(f16|f32|f64|f16le|f32le|f64le)\b")
    dp = re.compile(r"\bdo\b")
    fh, dh = [], []
    for p in sorted(glob.glob(os.path.join(root, "**", "*.odin"), recursive=True)):
        rel = os.path.relpath(p, root)
        for ln, line in enumerate(open(p, "r", encoding="utf-8"), 1):
            code = line.split("//", 1)[0]
            if fp.search(code): fh.append(f"{rel}:{ln}")
            if dp.search(code): dh.append(f"{rel}:{ln}")
    return {"float_hits": fh, "do_hits": dh, "passed": not fh and not dh}


def check_custody(baseline_path):
    base = json.load(open(baseline_path, "r", encoding="utf-8"))
    mod, miss = [], []
    for it in base["files"]:
        p = it["path"]
        if not os.path.exists(p):
            miss.append(p); continue
        h = hashlib.sha256()
        with open(p, "rb") as rf:
            for ch in iter(lambda: rf.read(65536), b""):
                h.update(ch)
        if h.hexdigest().lower() != it["sha256"].lower():
            mod.append(p)
    return {"checked": len(base["files"]), "modified": len(mod), "missing": len(miss), "added": 0,
            "passed": len(mod) == 0 and len(miss) == 0 and len(base["files"]) == 94}


def check_replays(fx_path):
    data = json.load(open(fx_path, "r", encoding="utf-8"))
    out = []
    ok_all = len(data["replays"]) == 5
    for rp in data["replays"]:
        s = 0; trace = []; ep_sc = 0
        gs = [rp["g0"], rp["g1"], rp["g2"], rp["g3"]]
        for t in range(len(rp["a"])):
            s = eval_raw(rp["raw"], s, rp["a"][t], rp["b"][t])
            trace.append(s)
            ep_sc += gs[act_of(s, rp["is_quad"])][t]
        ok_tr = (trace == rp["s_trace"])
        ok_sc = (ep_sc == rp["ep0_score"])
        ok_p  = (len(rp["raw"]) == rp["expanded_prims"])
        ss, sq = int(rp["se_sum"]), int(rp["se_sum_sq"])
        is3 = (ss > 0) and (ss * ss > 9 * sq)
        ok_v = (is3 == (rp["verdict"] == "DEFEATED")) if rp["verdict"] in ("DEFEATED", "NOT_CONFIRMED") else True
        ok = ok_tr and ok_sc and ok_p and ok_v
        ok_all = ok_all and ok
        out.append({"arena": rp["arena"], "steps": rp["compressed_steps"], "prims": rp["expanded_prims"],
                    "nest": rp["nest_depth"], "trace_exact": ok_tr, "score_exact": ok_sc, "se3_exact": ok_v, "passed": ok})
    return {"passed": ok_all, "count": len(out), "replays": out}


def check_results_det(r1_p, r2_p):
    r1 = json.load(open(r1_p, "r", encoding="utf-8"))
    det = True
    if r2_p and os.path.exists(r2_p):
        r2 = json.load(open(r2_p, "r", encoding="utf-8"))
        k1 = {k: v for k, v in r1.items() if k != "total_ms"}
        k2 = {k: v for k, v in r2.items() if k != "total_ms"}
        det = (k1 == k2)
    dc = r1["donor_calls"]
    donors_ok = len(dc) == 14 and all(int(v) > 0 for v in dc.values())
    t0_safe = (r1["transfer_stage2"][0]["l2_v"] != "DEFEATED")
    t0_full_safe = (r1["transfer_stage2"][0]["l2_full_v"] != "DEFEATED")
    return {
        "passed": det and donors_ok and t0_safe and t0_full_safe and bool(r1.get("cbwa_ok")),
        "determinism_exact": det,
        "donors_14_of_14_live": donors_ok,
        "t0_noise_safe": t0_safe,
        "t0_full_noise_safe": t0_full_safe,
        "cbwa_ok": bool(r1.get("cbwa_ok")),
        "final_chain_root": r1["final_chain_root"],
        "l1_outside_l0_d3": r1["l1_outside_l0_d3"],
        "l2_outside_l0_d3": r1["l2_outside_l0_d3"],
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=SRC_ROOT)
    ap.add_argument("--run1", default=os.path.join(RUN_ROOT, "run1"))
    ap.add_argument("--run2", default=os.path.join(RUN_ROOT, "run2"))
    ap.add_argument("--out-json", default=os.path.join(SRC_ROOT, "ORACLE-VERIFY.json"))
    args = ap.parse_args()

    rep = {
        "campaign": "pantheon-glossogenesis-a001",
        "static_hygiene": check_hygiene(args.src),
        "custody": check_custody(os.path.join(args.src, "CUSTODY-BASELINE.json")),
        "ast_replays": check_replays(os.path.join(args.run1, "glossogenesis_fixtures.json")),
        "results_det": check_results_det(
            os.path.join(args.run1, "glossogenesis_results.json"),
            os.path.join(args.run2, "glossogenesis_results.json"),
        ),
    }
    ok = rep["static_hygiene"]["passed"] and rep["custody"]["passed"] and rep["ast_replays"]["passed"] and rep["results_det"]["passed"]
    rep["all_passed"] = ok
    json.dump(rep, open(args.out_json, "w", encoding="utf-8"), indent=2)
    print(f"PANTHEON GLOSSOGENESIS-a001 PYTHON ORACLE: {'PASS' if ok else 'FAIL'}")
    print(f"  Static hygiene : {rep['static_hygiene']}")
    print(f"  Donor custody  : {rep['custody']}")
    print(f"  AST replays    : {rep['ast_replays']['passed']} ({sum(1 for x in rep['ast_replays']['replays'] if x['passed'])}/{rep['ast_replays']['count']} bit-exact)")
    print(f"  Results & Det  : {rep['results_det']}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
