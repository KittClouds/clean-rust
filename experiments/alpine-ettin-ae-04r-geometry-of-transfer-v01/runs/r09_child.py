"""Fresh-process restorer for R09. Reads an authenticated bundle, refuses tampered, stale or mismatched artifacts,
and continues the episode from the checkpoint under one of the ablation arms.

argv[1] = JSON: {"bundle": path, "territory": name, "seed": int, "expected_generation": int, "w_star": int, "arm": str}
env AE04R_R09_KEY = hex per-run test key (never written to disk).
Prints one JSON line.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import os  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"))

from ae04r import tabular as T  # noqa: E402
from ae04r import restore as R  # noqa: E402
from r00_adjudication import TERR  # noqa: E402
from r01_transport_kill import to_tab  # noqa: E402


def out(obj):
    print(json.dumps(obj, sort_keys=True))


def main():
    args = json.loads(sys.argv[1])
    key = bytes.fromhex(os.environ["AE04R_R09_KEY"])
    bundle = json.loads(Path(args["bundle"]).read_text(encoding="utf-8"))
    if not R.verify(bundle, key):
        return out({"status": "REFUSED", "reason": "tamper"})
    if bundle["generation"] < args["expected_generation"]:
        return out({"status": "REFUSED", "reason": "stale"})
    tab = to_tab(args["seed"], TERR[args["territory"]], bundle["budget"])
    key_c, canon, wmap, nmap = T.canonical(tab)
    if R.key_hash(key_c) != bundle["canon_key_hash"]:
        return out({"status": "REFUSED", "reason": "key_mismatch"})
    table = R.deserialise_table(bundle["table"])
    cp = bundle["checkpoint"]
    joint_pre = R.joint_from_json(cp["joint"])
    avail_pre = frozenset(cp["avail"])
    b_pre = cp["b"]
    pending = cp["pending"]
    prob = tab.to_problem()
    full = frozenset(tab.acts)
    arm = args["arm"]
    w_star = args["w_star"]
    if arm == "CR3":      # full restoration: pending outcome delivered, avail and budget updated
        log, guess, correct, miss = R.continue_episode(prob, table, wmap, nmap, w_star, joint_pre, avail_pre, b_pre, [], pending)
    elif arm == "CR1":    # pending record lost: restart decision from the pre-state
        log, guess, correct, miss = R.continue_episode(prob, table, wmap, nmap, w_star, joint_pre, avail_pre, b_pre, [], None)
    elif arm == "CR2":    # used-action set lost: avail reset to the full set after the pending outcome
        log, guess, correct, miss = R.continue_episode(prob, table, wmap, nmap, w_star, joint_pre, full, b_pre, [], pending,
                                                       apply_avail=False)
    elif arm == "CR0":    # budget counter lost: budget not decremented by the pending action
        log, guess, correct, miss = R.continue_episode(prob, table, wmap, nmap, w_star, joint_pre, avail_pre, b_pre, [], pending,
                                                       apply_budget=False)
    else:
        return out({"status": "REFUSED", "reason": f"unknown arm {arm}"})
    # Charged environment queries issued by this process. The pending query was executed by the harness before the
    # checkpoint, so its delivery is free; every other issued query is charged, including any re-issue.
    subtract = 1 if arm != "CR1" else 0
    issued_new = sum(1 for n, _ in log if n != "TABLE_MISS") - subtract
    out({"status": "OK", "log": log, "guess": str(guess), "correct": bool(correct), "table_misses": miss,
         "issued_new": issued_new})


if __name__ == "__main__":
    main()
