"""ROB-04R diagnostics (offline, read-only): delivered-set displacement, depth-cap binding, lost-key stability."""
import collections, json, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import importlib.util
spec = importlib.util.spec_from_file_location("ra", os.path.join(os.path.dirname(__file__), "rescue_analysis.py"))
ra = importlib.util.module_from_spec(spec)
sys.argv_backup = sys.argv
spec.loader.exec_module(ra)
ARMS, EVAL, EVAL_KEYS, STATE, GW, EVK = ra.ARMS, ra.EVAL, ra.EVAL_KEYS, ra.STATE, ra.GW, ra.EVK

def displacement(a, b):
    added = removed = changed_q = 0
    tok_added = tok_removed = 0
    per_root = collections.Counter()
    for (nid, form), sa in STATE[a].items():
        sb = STATE[b][(nid, form)]
        ga, gb = ARMS[a]["geom"], ARMS[b]["geom"]
        # compare on window identity within the same geometry only
        if ga != gb:
            continue
        rt = GW[ga]["win"]
        A, B = sa["D"], sb["D"]
        rem = A - B; add = B - A
        if rem or add:
            changed_q += 1
        removed += len(rem); added += len(add)
        tok_removed += sum(rt[(sa["root"], i)]["token_count"] for i in rem)
        tok_added += sum(rt[(sb["root"], i)]["token_count"] for i in add)
        per_root[sa["root"]] += len(rem) + len(add)
    return {"pair": f"{a}->{b}", "queries_with_changed_delivered_set": changed_q,
            "windows_removed": removed, "windows_added": added,
            "tokens_removed": tok_removed, "tokens_added": tok_added}

def depth_cap(a):
    hits = sum(1 for s in STATE[a].values() if s["n_selected"] >= 24)
    return {"arm": a, "queries_at_structural_depth_cap_24": hits, "queries": 96,
            "mean_eligible_inventory": sum(s["n_inventory"] for s in STATE[a].values()) / 96}

def stage_keys(a, stage):
    return sorted(k for k in EVAL_KEYS if EVAL[a][k]["first_missing_stage"] == stage)

out = {
    "displacement_same_geometry": [displacement("G00", "G01"), displacement("G10", "G11")],
    "depth_cap": [depth_cap(a) for a in ARMS],
    "eligibility_loss_keys_stable_across_geometry": stage_keys("G00", "inventory") == stage_keys("G10", "inventory") == stage_keys("G11", "inventory"),
    "eligibility_loss_keys_G00": [list(k) for k in stage_keys("G00", "inventory")],
    "eligibility_loss_keys_G10": [list(k) for k in stage_keys("G10", "inventory")],
    "structural_loss_keys": {a: [list(k) for k in stage_keys(a, "scored")] for a in ARMS},
    "G10_regressions_vs_G00": [{"key": list(k), "G00_outcome": EVAL["G00"][k]["outcome"], "G10_outcome": EVAL["G10"][k]["outcome"], "G10_first_missing": EVAL["G10"][k]["first_missing_stage"], "root": EVK["w256"][k]["root"]} for k in EVAL_KEYS if EVAL["G00"][k]["fully"] and not EVAL["G10"][k]["fully"]],
    "G11_regressions_vs_G00": [{"key": list(k), "G11_first_missing": EVAL["G11"][k]["first_missing_stage"], "root": EVK["w256"][k]["root"]} for k in EVAL_KEYS if EVAL["G00"][k]["fully"] and not EVAL["G11"][k]["fully"]],
    "G01_regressions_vs_G00": [{"key": list(k), "G01_first_missing": EVAL["G01"][k]["first_missing_stage"]} for k in EVAL_KEYS if EVAL["G00"][k]["fully"] and not EVAL["G01"][k]["fully"]],
}
with open(os.path.join(ra.OUT, "diagnostics.json"), "w", encoding="utf-8") as f:
    json.dump(out, f, indent=1)
print(json.dumps({k: out[k] for k in ["displacement_same_geometry", "depth_cap", "eligibility_loss_keys_stable_across_geometry", "G10_regressions_vs_G00", "G11_regressions_vs_G00", "G01_regressions_vs_G00"]}, indent=1))
print("structural loss keys", out["structural_loss_keys"])
