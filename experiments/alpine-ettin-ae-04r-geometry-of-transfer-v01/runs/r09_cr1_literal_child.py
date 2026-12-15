"""Fresh-process restorer for the literal CR1 arm (reconciliation 03) and its CR3 control.

CR1 (brief section 15): execution state only. The restorer authenticates the bundle, then keeps only the execution
state from the checkpoint (posterior joint, available actions, budget). The declared developmental state (the
compiled canonical table) and the pending queue are discarded. The table is reconstructed by cold DP and timed.
CR3: complete authenticated bundle (table, checkpoint, pending outcome delivered).

argv[1] = JSON {"bundle", "territory", "seed", "expected_generation", "w_star", "arm"}; env AE04R_R09L_KEY.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import os  # noqa: E402
import time  # noqa: E402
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
    key = bytes.fromhex(os.environ["AE04R_R09L_KEY"])
    bundle = json.loads(Path(args["bundle"]).read_text(encoding="utf-8"))
    if not R.verify(bundle, key):
        return out({"status": "REFUSED", "reason": "tamper"})
    if bundle["generation"] < args["expected_generation"]:
        return out({"status": "REFUSED", "reason": "stale"})
    tab = to_tab(args["seed"], TERR[args["territory"]], bundle["budget"])
    key_c, canon, wmap, nmap = T.canonical(tab)
    if R.key_hash(key_c) != bundle["canon_key_hash"]:
        return out({"status": "REFUSED", "reason": "key_mismatch"})
    cp = bundle["checkpoint"]
    joint_pre = R.joint_from_json(cp["joint"])
    avail_pre = frozenset(cp["avail"])
    b_pre = cp["b"]
    prob = tab.to_problem()
    arm = args["arm"]
    if arm == "CR3":
        table = R.deserialise_table(bundle["table"])
        log, guess, correct, miss = R.continue_episode(prob, table, wmap, nmap, args["w_star"], joint_pre, avail_pre,
                                                       b_pre, [], cp["pending"])
        issued_new = sum(1 for n, _ in log if n != "TABLE_MISS") - 1  # pending query was executed before the checkpoint
        return out({"status": "OK", "log": log, "guess": str(guess), "correct": bool(correct), "table_misses": miss,
                    "issued_new": issued_new, "reconstruction_s": 0.0})
    if arm == "CR1L":
        t0 = time.perf_counter()
        table, _ = T.build_table(canon.to_problem(), canon.budget, {i: i for i in range(len(canon.prior))})
        t_rec = time.perf_counter() - t0
        same_table = R.serialise_table(table) == bundle["table"]  # read only for the comparison, after reconstruction
        log, guess, correct, miss = R.continue_episode(prob, table, wmap, nmap, args["w_star"], joint_pre, avail_pre,
                                                       b_pre, [], None)
        issued_new = sum(1 for n, _ in log if n != "TABLE_MISS")  # pending lost: every query is re-issued and charged
        return out({"status": "OK", "log": log, "guess": str(guess), "correct": bool(correct), "table_misses": miss,
                    "issued_new": issued_new, "reconstruction_s": t_rec, "reconstructed_table_equals_bundle": same_table,
                    "table_rows": len(table)})
    return out({"status": "REFUSED", "reason": f"unknown arm {arm}"})


if __name__ == "__main__":
    main()
