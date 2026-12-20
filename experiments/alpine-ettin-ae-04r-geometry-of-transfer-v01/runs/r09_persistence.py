"""R09 provenance and continuation fixture (AE-04R), parent process.

For each held-out episode (seed block 40000, the R01 decision block; this is a fixture, nothing is tuned on it):
  1. build the canonical table, sign a bundle containing the table and a checkpoint taken after the first
     decision has been issued but before its outcome is recorded (pending feedback);
  2. compute the uninterrupted reference trajectory in this process;
  3. spawn fresh child processes that restore the bundle under four arms:
       CR3 full restoration (must equal the reference),
       CR1 pending record lost, CR2 used-action set lost, CR0 budget counter lost (must diverge where the state matters);
  4. refusal tests in fresh children: a tampered table, a tampered signature, a stale generation (validly re-signed),
     and a key mismatch (bundle presented for a different instance). All must be refused.

The per-run test key is generated with os.urandom, passed only through the child environment, never written.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import copy  # noqa: E402
import json  # noqa: E402
import os  # noqa: E402
import subprocess  # noqa: E402
import time  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
RCP = ROOT / "receipts" / "R09"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from ae04r import tabular as T  # noqa: E402
from ae04r import restore as R  # noqa: E402
from r00_adjudication import TERR  # noqa: E402
from r01_transport_kill import to_tab, fill  # noqa: E402

BLOCK = 40000
BUDGET = 3
N_PER_TERR = 3
ARMS = ("CR3", "CR1", "CR2", "CR0")


def spawn(args: dict, key_hex: str) -> dict:
    env = dict(os.environ)
    env["AE04R_R09_KEY"] = key_hex
    p = subprocess.run([sys.executable, "-B", str(ROOT / "runs" / "r09_child.py"), json.dumps(args)],
                       capture_output=True, text=True, env=env, timeout=300)
    lines = [ln for ln in p.stdout.splitlines() if ln.strip()]
    if not lines:
        return {"status": "ERROR", "stderr": p.stderr[-400:]}
    return json.loads(lines[-1])


def main():
    t0 = time.time()
    RCP.mkdir(parents=True, exist_ok=True)
    key = os.urandom(32)
    key_hex = key.hex()
    episodes = []
    n_no_action = 0
    for ti, (tname, cfg) in enumerate(TERR.items()):
        for i in range(N_PER_TERR):
            seed = BLOCK + 1000 * ti + i
            tab = to_tab(seed, cfg, BUDGET)
            prob = tab.to_problem()
            key_c, entry = fill(tab)
            _, canon, wmap, nmap = T.canonical(tab)
            inv = {c: o for o, c in nmap.items()}
            prior_j = X.prior_joint(prob)
            full = frozenset(tab.acts)
            w_star = seed % len(tab.prior)
            name1 = R.decide(entry["table"], wmap, nmap, inv, prior_j, full, BUDGET)
            if name1 is None:
                n_no_action += 1
                continue
            ref_log, ref_guess, ref_correct, _ = R.continue_episode(prob, entry["table"], wmap, nmap, w_star, prior_j, full, BUDGET, [])
            ref_issued = sum(1 for n, _ in ref_log if n != "TABLE_MISS") - 1  # first query was executed before the checkpoint
            bundle = {"schema": "ae04r.r09_bundle/1", "generation": 1, "territory": tname, "seed": seed,
                      "budget": BUDGET, "canon_key_hash": R.key_hash(key_c),
                      "table": R.serialise_table(entry["table"]),
                      "checkpoint": {"joint": R.joint_to_json(prior_j), "avail": sorted(full), "b": BUDGET, "pending": name1}}
            signed = R.sign(bundle, key)
            path = RCP / f"episode_{len(episodes):02d}.json"
            path.write_text(json.dumps(signed, sort_keys=True), encoding="utf-8")
            base_args = {"bundle": str(path), "territory": tname, "seed": seed, "expected_generation": 1, "w_star": w_star}
            ep = {"territory": tname, "seed": seed, "w_star": w_star, "pending_first_action": name1,
                  "reference_log": ref_log, "reference_guess": str(ref_guess), "reference_correct": bool(ref_correct),
                  "bundle": str(path.relative_to(ROOT)).replace("\\", "/"), "arms": {}}
            for arm in ARMS:
                res = spawn({**base_args, "arm": arm}, key_hex)
                ok = res.get("status") == "OK"
                log_identical = ok and res["log"] == ref_log and res["guess"] == str(ref_guess)
                charged_identical = log_identical and res.get("issued_new") == ref_issued
                ep["arms"][arm] = {"status": res.get("status"), "log_identical": log_identical,
                                   "identical_to_reference": charged_identical,
                                   "issued_new": res.get("issued_new"), "reference_issued_new": ref_issued,
                                   "log_len": len(res.get("log", [])), "table_misses": res.get("table_misses"),
                                   "log": res.get("log")}
            # refusal tests in fresh processes
            tam_t = copy.deepcopy(signed)
            tam_t["table"][0]["value"] = "1/3" if tam_t["table"][0]["value"] != "1/3" else "2/3"
            p_tt = RCP / f"episode_{len(episodes):02d}_tamper_table.json"
            p_tt.write_text(json.dumps(tam_t, sort_keys=True), encoding="utf-8")
            tam_h = copy.deepcopy(signed)
            tam_h["hmac"] = ("0" if tam_h["hmac"][0] != "0" else "1") + tam_h["hmac"][1:]
            p_th = RCP / f"episode_{len(episodes):02d}_tamper_sig.json"
            p_th.write_text(json.dumps(tam_h, sort_keys=True), encoding="utf-8")
            stale = copy.deepcopy(bundle)
            stale["generation"] = 0
            stale = R.sign(stale, key)
            p_st = RCP / f"episode_{len(episodes):02d}_stale.json"
            p_st.write_text(json.dumps(stale, sort_keys=True), encoding="utf-8")
            ep["refusals"] = {
                "tamper_table": spawn({**base_args, "bundle": str(p_tt), "arm": "CR3"}, key_hex),
                "tamper_signature": spawn({**base_args, "bundle": str(p_th), "arm": "CR3"}, key_hex),
                "stale_generation": spawn({**base_args, "bundle": str(p_st), "arm": "CR3"}, key_hex),
                "key_mismatch_other_instance": spawn({**base_args, "seed": seed + 1, "arm": "CR3"}, key_hex),
            }
            episodes.append(ep)
            print("episode", len(episodes) - 1, tname, seed, "arms", {a: ep["arms"][a]["identical_to_reference"] for a in ARMS},
                  "refusals", {k: v.get("reason") for k, v in ep["refusals"].items()}, flush=True)

    n = len(episodes)
    arm_summary = {}
    for arm in ARMS:
        ident = sum(1 for e in episodes if e["arms"][arm]["identical_to_reference"])
        log_ident = sum(1 for e in episodes if e["arms"][arm]["log_identical"])
        arm_summary[arm] = {"episodes": n, "identical_to_reference_log_and_charged_queries": ident, "diverged": n - ident,
                            "log_identical": log_ident, "log_diverged": n - log_ident}
    refusal_summary = {}
    for kind in ("tamper_table", "tamper_signature", "stale_generation", "key_mismatch_other_instance"):
        refused = sum(1 for e in episodes if e["refusals"][kind].get("status") == "REFUSED")
        refusal_summary[kind] = {"attempts": n, "refused": refused}
    cr3_ok = arm_summary["CR3"]["diverged"] == 0
    ablation_diverges = all(arm_summary[a]["diverged"] > 0 for a in ("CR1", "CR2", "CR0"))
    refusals_100 = all(v["refused"] == v["attempts"] for v in refusal_summary.values())
    disposition = ("Passed (CR3 identical; CR1, CR2, CR0 diverge where the removed state matters; 100 % refusals)"
                   if cr3_ok and ablation_diverges and refusals_100 else "Not passed")
    out = {"schema": "ae04r.r09_provenance_continuation/1", "authority": "proposed", "qualification": "HOLD",
           "key_note": "Per-run test key from os.urandom; passed by environment; never written; not independent custody.",
           "population": {"block": BLOCK, "note": "R01 held-out decision block re-used as a fixture; nothing tuned on it"},
           "episodes": n, "no_action_skipped": n_no_action, "budget": BUDGET,
           "arms": arm_summary, "refusals": refusal_summary,
           "disposition": disposition, "elapsed_s": round(time.time() - t0, 1),
           "episode_detail": [{k: v for k, v in e.items() if k != "arms"} | {"arms": {a: {kk: vv for kk, vv in e["arms"][a].items() if kk != "log"} for a in ARMS}} for e in episodes]}
    (MAN / "R09-PROVENANCE-CONTINUATION.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    print("ARMS", arm_summary)
    print("REFUSALS", refusal_summary)
    print("DISPOSITION", disposition, "elapsed", out["elapsed_s"])


if __name__ == "__main__":
    main()
