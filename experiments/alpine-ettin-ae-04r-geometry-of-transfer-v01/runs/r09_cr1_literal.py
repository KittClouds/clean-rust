"""Reconciliation 03: literal CR restoration arms (AE-04R brief section 15).

Brief arms: CR0 uninterrupted reference; CR1 execution state; CR2 execution and declared developmental state
without pending queue; CR3 complete required authenticated bundle.

First R09 run (kept unchanged): reference trajectory computed in the parent = literal CR0; its "CR1" (pending
record lost, table kept) = literal CR2; its "CR2" (used-action set lost) and "CR0" (budget counter lost) are
supplementary ablations, not brief arms; CR3 = literal CR3. Literal CR1 was not run. This script runs only that
arm, plus a CR3 control, on the same 15 episodes.

The first run's per-run key was never written, so its bundles cannot be re-verified. This run rebuilds the same
bundle bodies, checks they are byte-identical (excluding the signature) to the stored first-run bundles, signs
them with a new per-run test key (os.urandom, environment only, never written), and stores them separately.
Declared developmental state in this fixture: the compiled canonical belief-state table.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import os  # noqa: E402
import subprocess  # noqa: E402
import time  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
OLD = ROOT / "receipts" / "R09"
RCP = ROOT / "receipts" / "R09-CR1L"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from ae04r import tabular as T  # noqa: E402
from ae04r import restore as R  # noqa: E402
from r00_adjudication import TERR  # noqa: E402
from r01_transport_kill import to_tab, fill  # noqa: E402
from r09_persistence import BLOCK, BUDGET, N_PER_TERR  # noqa: E402


def spawn(args, key_hex):
    env = dict(os.environ)
    env["AE04R_R09L_KEY"] = key_hex
    p = subprocess.run([sys.executable, "-B", str(ROOT / "runs" / "r09_cr1_literal_child.py"), json.dumps(args)],
                       capture_output=True, text=True, env=env, timeout=300)
    lines = [ln for ln in p.stdout.splitlines() if ln.strip()]
    return json.loads(lines[-1]) if lines else {"status": "ERROR", "stderr": p.stderr[-400:]}


def main():
    t0 = time.time()
    RCP.mkdir(parents=True, exist_ok=True)
    key = os.urandom(32)
    key_hex = key.hex()
    first = json.loads((MAN / "R09-PROVENANCE-CONTINUATION.json").read_text(encoding="utf-8"))
    first_eps = {(e["territory"], e["seed"]): e for e in first["episode_detail"]}
    episodes = []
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
                continue
            ref_log, ref_guess, _, _ = R.continue_episode(prob, entry["table"], wmap, nmap, w_star, prior_j, full, BUDGET, [])
            ref_issued_cr3 = sum(1 for n, _ in ref_log if n != "TABLE_MISS") - 1
            bundle = {"schema": "ae04r.r09_bundle/1", "generation": 1, "territory": tname, "seed": seed,
                      "budget": BUDGET, "canon_key_hash": R.key_hash(key_c),
                      "table": R.serialise_table(entry["table"]),
                      "checkpoint": {"joint": R.joint_to_json(prior_j), "avail": sorted(full), "b": BUDGET, "pending": name1}}
            idx = len(episodes)
            old = json.loads((OLD / f"episode_{idx:02d}.json").read_text(encoding="utf-8"))
            body_identical = {k: v for k, v in old.items() if k != "hmac"} == json.loads(json.dumps(bundle))
            path = RCP / f"episode_{idx:02d}.json"
            path.write_text(json.dumps(R.sign(bundle, key), sort_keys=True), encoding="utf-8")
            base = {"bundle": str(path), "territory": tname, "seed": seed, "expected_generation": 1, "w_star": w_star}
            fe = first_eps.get((tname, seed), {})
            ep = {"territory": tname, "seed": seed, "bundle_body_identical_to_first_run": body_identical,
                  "reference_log": ref_log, "reference_guess": str(ref_guess),
                  "first_run_reference_log_identical": fe.get("reference_log") == ref_log, "arms": {}}
            for arm in ("CR3", "CR1L"):
                res = spawn({**base, "arm": arm}, key_hex)
                ok = res.get("status") == "OK"
                log_id = ok and res["log"] == ref_log and res["guess"] == str(ref_guess)
                ep["arms"][arm] = {"status": res.get("status"), "log_identical_to_CR0": log_id,
                                   "issued_new": res.get("issued_new"),
                                   "charged_queries_identical_to_CR3_reference": log_id and res.get("issued_new") == ref_issued_cr3,
                                   "extra_charged_queries": (res.get("issued_new") - ref_issued_cr3) if ok else None,
                                   "reconstruction_s": res.get("reconstruction_s"),
                                   "reconstructed_table_equals_bundle": res.get("reconstructed_table_equals_bundle"),
                                   "table_rows": res.get("table_rows"), "table_misses": res.get("table_misses")}
            episodes.append(ep)
            print(idx, tname, seed, "body_identical", body_identical,
                  {a: (v["log_identical_to_CR0"], v["extra_charged_queries"]) for a, v in ep["arms"].items()}, flush=True)

    n = len(episodes)

    def cnt(arm, field, val=True):
        return sum(1 for e in episodes if e["arms"][arm][field] == val)

    rec = [e["arms"]["CR1L"]["reconstruction_s"] for e in episodes if e["arms"]["CR1L"]["reconstruction_s"] is not None]
    summary = {
        "episodes": n,
        "bundle_bodies_identical_to_first_run": sum(1 for e in episodes if e["bundle_body_identical_to_first_run"]),
        "reference_logs_identical_to_first_run": sum(1 for e in episodes if e["first_run_reference_log_identical"]),
        "CR3_control": {"log_identical_to_CR0": cnt("CR3", "log_identical_to_CR0"),
                        "charged_identical": cnt("CR3", "charged_queries_identical_to_CR3_reference")},
        "CR1_literal": {"log_identical_to_CR0": cnt("CR1L", "log_identical_to_CR0"),
                        "charged_identical": cnt("CR1L", "charged_queries_identical_to_CR3_reference"),
                        "extra_charged_queries_total": sum(e["arms"]["CR1L"]["extra_charged_queries"] or 0 for e in episodes),
                        "reconstructed_table_equals_bundle": cnt("CR1L", "reconstructed_table_equals_bundle"),
                        "reconstruction_s_provisional": {"total": round(sum(rec), 4), "max": round(max(rec), 4) if rec else None}},
    }
    out = {"schema": "ae04r.r09_cr_literal/1", "authority": "proposed", "qualification": "HOLD",
           "key_note": "New per-run test key from os.urandom; environment only; never written; not independent custody.",
           "developmental_state_declared": "compiled canonical belief-state table",
           "cr1_interpretation": "execution state only; developmental state reconstructed by cold DP in the fresh process and charged; pending queue lost, so the first query is re-issued and charged",
           "arm_mapping_first_run": {"reference (parent)": "CR0", "CR1 (pending lost)": "CR2 literal",
                                     "CR2 (used-action set lost)": "supplementary ablation X-AVAIL",
                                     "CR0 (budget counter lost)": "supplementary ablation X-BUDGET", "CR3": "CR3"},
           "summary": summary, "elapsed_s": round(time.time() - t0, 1), "episode_detail": episodes}
    (MAN / "R09-CR-LITERAL.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print(json.dumps(summary, indent=1))


if __name__ == "__main__":
    main()
